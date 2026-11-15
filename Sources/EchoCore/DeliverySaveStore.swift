import Foundation

/// The single-owner boundary for the local delivery save. Read before writing;
/// unsupported data and conflicting writes remain protected for this session.
/// UserDefaults read-back checks the observed store, not an fsync guarantee.
final class DeliverySaveStore {
    enum Status: Equatable {
        case notLoaded, fresh, restored, recovered, protected
    }

    private enum Protection {
        case original, changedSource, missingBackup, writeNotVerified
    }

    private(set) var status: Status = .notLoaded
    var canSave: Bool { status == .fresh || status == .restored || status == .recovered }

    var notice: String? {
        switch status {
        case .recovered:
            return "Some save details were recovered. The original save is kept in a local backup."
        case .protected:
            switch protection {
            case .changedSource:
                return "The saved data changed while this session was open and has been left as it is. Progress and settings from this session will not be saved."
            case .missingBackup:
                return "The recovery backup is unavailable. Further saving is paused. Progress and settings from this session will not be saved."
            case .writeNotVerified:
                return "Your last save could not be verified. Further saving is paused. Progress and settings from this session will not be saved."
            case .original:
                return "Your existing save has been kept unchanged. You can play, but progress and settings from this session will not be saved."
            }
        case .notLoaded, .fresh, .restored:
            return nil
        }
    }

    private let defaults: UserDefaults
    private let key: String
    private var backupKey: String { key + ".recovery-original" }
    // One immutable backup, with a byte limit comfortably above bounded room snapshots.
    private static let maximumBackupBytes = 4 * 1024 * 1024
    private var expectedData: Data?
    private var originalBackup: Data?
    private var loadedSave: DeliverySave?
    private var protection = Protection.original

    init(defaults: UserDefaults, key: String = "afterglow.save.v1") {
        self.defaults = defaults
        self.key = key
    }

    /// Calling load again cannot clear a protection decision or start a new session.
    func load() -> DeliverySave? {
        guard status == .notLoaded else { return loadedSave }
        guard let stored = defaults.object(forKey: key) else {
            status = .fresh
            return nil
        }
        guard let data = stored as? Data else {
            protect(.original)
            return nil
        }
        expectedData = data
        guard let envelope = try? JSONDecoder().decode(RecoverableEnvelope.self, from: data) else {
            protect(.original)
            return nil
        }
        loadedSave = envelope.save
        guard envelope.requiresRecovery else {
            status = .restored
            return envelope.save
        }

        // Never normalize a damaged source until its exact bytes are retained.
        guard sourceIsUnchanged else {
            protect(.changedSource)
            return envelope.save
        }
        guard retainOriginal(data) else {
            protect(.original)
            return envelope.save
        }
        guard sourceIsUnchanged else {
            protect(.changedSource)
            return envelope.save
        }
        originalBackup = data
        status = .recovered
        return envelope.save
    }

    @discardableResult
    func save(_ value: DeliverySave) -> Bool {
        guard canSave else { return false }
        guard sourceIsUnchanged else {
            protect(.changedSource)
            return false
        }
        if let originalBackup, defaults.object(forKey: backupKey) as? Data != originalBackup {
            protect(.missingBackup)
            return false
        }
        guard value.version == 1, Self.validCampaign(value.completed, stamped: value.stamped),
              value.engine.map({ Self.restorableSnapshot($0, completed: value.completed) }) ?? true,
              let data = try? JSONEncoder().encode(value) else { return false }
        // Encoding a long recorded route may take time; recheck before replacing.
        guard sourceIsUnchanged else {
            protect(.changedSource)
            return false
        }
        defaults.set(data, forKey: key)
        guard defaults.object(forKey: key) as? Data == data else {
            protect(.writeNotVerified)
            return false
        }
        expectedData = data
        loadedSave = value
        return true
    }

    private var sourceIsUnchanged: Bool {
        let current = defaults.object(forKey: key)
        if let expectedData { return current as? Data == expectedData }
        return current == nil
    }

    private func protect(_ reason: Protection) {
        protection = reason
        status = .protected
    }

    private func retainOriginal(_ data: Data) -> Bool {
        guard data.count <= Self.maximumBackupBytes else { return false }
        if let existing = defaults.object(forKey: backupKey) {
            return existing as? Data == data
        }
        defaults.set(data, forKey: backupKey)
        return defaults.object(forKey: backupKey) as? Data == data
    }

    private static func validCampaign(_ completed: Set<Int>, stamped: Set<Int>) -> Bool {
        completed.count <= LevelCatalog.levels.count &&
        completed == Set(0..<completed.count) &&
        stamped.isSubset(of: completed)
    }

    private static func allowedSnapshot(_ engine: GameEngine, completed: Set<Int>) -> Bool {
        let unlocked = min(completed.count, LevelCatalog.levels.count - 1)
        return LevelCatalog.levels.indices.contains(engine.roomIndex) &&
            engine.roomIndex <= unlocked &&
            (!engine.completed || completed.contains(engine.roomIndex))
    }

    /// Never replace a good save with a snapshot that the next load would discard.
    private static func restorableSnapshot(_ engine: GameEngine, completed: Set<Int>) -> Bool {
        guard allowedSnapshot(engine, completed: completed),
              let data = try? JSONEncoder().encode(engine) else { return false }
        return GameEngine.restore(from: data) != nil
    }

    /// Only a recognized v1 envelope with trustworthy campaign fields is salvageable.
    /// Invalid optional fields do not discard independently valid progress or choices.
    private struct RecoverableEnvelope: Decodable {
        let save: DeliverySave
        let requiresRecovery: Bool

        private enum CodingKeys: String, CodingKey {
            case version, engine, completed, stamped, settings, onboarded
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let version = try values.decode(Int.self, forKey: .version)
            guard version == 1 else {
                throw DecodingError.dataCorruptedError(forKey: .version, in: values,
                                                       debugDescription: "Unsupported delivery save version")
            }
            let completed: Set<Int>
            if values.contains(.completed) { completed = try values.decode(Set<Int>.self, forKey: .completed) }
            else { completed = [] }
            let stamped: Set<Int>
            if values.contains(.stamped) { stamped = try values.decode(Set<Int>.self, forKey: .stamped) }
            else { stamped = [] }
            guard DeliverySaveStore.validCampaign(completed, stamped: stamped) else {
                throw DecodingError.dataCorruptedError(forKey: .completed, in: values,
                                                       debugDescription: "Invalid delivery campaign progress")
            }
            var recovered = false
            let settings: CourierSettings
            do {
                settings = try values.decodeIfPresent(CourierSettings.self, forKey: .settings) ?? CourierSettings()
            } catch {
                settings = (try? values.decode(RecoverableSettings.self, forKey: .settings))?.settings ?? CourierSettings()
                recovered = true
            }
            let onboarded: Bool
            do {
                onboarded = try values.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
            } catch {
                onboarded = false
                recovered = true
            }
            var engine: GameEngine?
            do {
                engine = try values.decodeIfPresent(GameEngine.self, forKey: .engine)
            } catch {
                engine = nil
                recovered = true
            }
            if let candidate = engine {
                if let encoded = try? JSONEncoder().encode(candidate),
                   let restored = GameEngine.restore(from: encoded),
                   DeliverySaveStore.allowedSnapshot(restored, completed: completed) {
                    engine = restored
                } else {
                    engine = nil
                    recovered = true
                }
            }
            save = DeliverySave(engine: engine, completed: completed, stamped: stamped,
                                settings: settings, onboarded: onboarded)
            requiresRecovery = recovered
        }
    }

    private struct RecoverableSettings: Decodable {
        let settings: CourierSettings

        private enum CodingKeys: String, CodingKey {
            case sound, haptics, gentleSpeed, reducedMotion, stepControls
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            settings = CourierSettings(
                sound: (try? values.decode(Bool.self, forKey: .sound)) ?? true,
                haptics: (try? values.decode(Bool.self, forKey: .haptics)) ?? true,
                gentleSpeed: (try? values.decode(Bool.self, forKey: .gentleSpeed)) ?? false,
                reducedMotion: (try? values.decode(Bool.self, forKey: .reducedMotion)) ?? false,
                stepControls: (try? values.decode(Bool.self, forKey: .stepControls)) ?? false
            )
        }
    }
}
