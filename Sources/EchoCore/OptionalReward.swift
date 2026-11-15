import Foundation

/// Presentation only: Amber changes the courier's satchel trim, never the echo
/// identity, physics, room unlocks or collectible campaign stamps.
public enum CourierCosmetic: String, Codable, CaseIterable, Sendable {
    case original
    case amber
}

/// Persist this value under its own optional-cosmetics key, outside DeliverySave.
/// Preview tokens and outcomes deliberately never become saved entitlements.
public struct CourierCosmetics: Codable, Equatable, Sendable {
    public private(set) var amberUnlocked: Bool
    public private(set) var selected: CourierCosmetic

    public init(amberUnlocked: Bool = false, selected: CourierCosmetic = .original) {
        self.amberUnlocked = amberUnlocked
        self.selected = selected == .amber && !amberUnlocked ? .original : selected
    }

    /// The original appearance is always available, with or without a reward.
    @discardableResult
    public mutating func select(_ cosmetic: CourierCosmetic) -> Bool {
        guard cosmetic != .amber || amberUnlocked else { return false }
        selected = cosmetic
        return true
    }

    fileprivate mutating func unlockAmber() -> Bool {
        guard !amberUnlocked else { return false }
        amberUnlocked = true
        return true
    }

    private enum CodingKeys: String, CodingKey {
        case amberUnlocked, selected
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Unknown/malformed optional presentation fields fail to the original
        // appearance. Only an actual Boolean true can retain an earned unlock.
        let unlocked = (try? values.decode(Bool.self, forKey: .amberUnlocked)) ?? false
        let selection = (try? values.decode(CourierCosmetic.self, forKey: .selected)) ?? .original
        self.init(amberUnlocked: unlocked, selected: selection)
    }
}

/// A synchronous local preview, not an advertising SDK or live ad provider.
/// The app exposes .mock only in its DEBUG UI. The default is disabled.
/// This type intentionally has no Codable conformance: an unfinished preview
/// cannot resume or earn a reward after a relaunch.
public struct OptionalRewardController: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case disabled
        case mock
    }

    public enum Status: Equatable, Sendable {
        case idle
        case presenting
        case earned
        case cancelled
        case unavailable
        case failed
        case interrupted
    }

    public let mode: Mode
    public private(set) var cosmetics: CourierCosmetics
    public private(set) var status: Status = .idle
    public private(set) var activePresentation: UUID?

    public init(mode: Mode = .disabled, cosmetics: CourierCosmetics = CourierCosmetics()) {
        self.mode = mode
        self.cosmetics = cosmetics
    }

    public var canBegin: Bool {
        mode == .mock && activePresentation == nil && !cosmetics.amberUnlocked
    }

    /// The UI must clearly describe the cosmetic and label this as a demo.
    /// A second tap cannot replace the token of the already visible preview.
    @discardableResult
    public mutating func begin() -> UUID? {
        guard mode == .mock else {
            markUnavailable()
            return nil
        }
        guard canBegin else { return nil }
        let id = UUID()
        activePresentation = id
        status = .presenting
        return id
    }

    /// Call only for explicit successful completion of the current demo.
    /// Unlocking does not automatically replace the user's selected appearance.
    @discardableResult
    public mutating func complete(id: UUID) -> Bool {
        guard finish(id: id, with: .earned) else { return false }
        return cosmetics.unlockAmber()
    }

    @discardableResult
    public mutating func cancel(id: UUID) -> Bool {
        finish(id: id, with: .cancelled)
    }

    @discardableResult
    public mutating func fail(id: UUID) -> Bool {
        finish(id: id, with: .failed)
    }

    /// An idle no-fill/error state never revokes a previously earned cosmetic.
    /// A stale availability callback also cannot close an active presentation.
    @discardableResult
    public mutating func markUnavailable() -> Bool {
        guard activePresentation == nil else { return false }
        status = .unavailable
        return true
    }

    /// Invoke on scene inactivity or when dismissing the enclosing preview.
    /// Delayed completion callbacks from the interrupted preview are invalid.
    @discardableResult
    public mutating func interrupt() -> Bool {
        guard let id = activePresentation else { return false }
        return finish(id: id, with: .interrupted)
    }

    @discardableResult
    public mutating func select(_ cosmetic: CourierCosmetic) -> Bool {
        cosmetics.select(cosmetic)
    }

    private mutating func finish(id: UUID, with outcome: Status) -> Bool {
        guard activePresentation == id else { return false }
        activePresentation = nil
        status = outcome
        return true
    }
}
