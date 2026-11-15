import Foundation

struct DeliverySave: Codable {
    var version = 1
    var engine: GameEngine?
    var completed: Set<Int> = []
    var stamped: Set<Int> = []
    var settings = CourierSettings()
    var onboarded = false

    init(engine: GameEngine?, completed: Set<Int> = [], stamped: Set<Int> = [],
         settings: CourierSettings = CourierSettings(), onboarded: Bool = false) {
        self.engine = engine
        self.completed = completed
        self.stamped = stamped
        self.settings = settings
        self.onboarded = onboarded
    }

    private enum CodingKeys: String, CodingKey {
        case version, engine, completed, stamped, settings, onboarded
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // A missing or unknown envelope version is not an implicit v1 save.
        version = try values.decode(Int.self, forKey: .version)
        guard version == 1 else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: values,
                                                   debugDescription: "Unsupported delivery save version")
        }
        // A damaged room snapshot must not discard valid campaign progress.
        engine = try? values.decode(GameEngine.self, forKey: .engine)
        completed = try values.decodeIfPresent(Set<Int>.self, forKey: .completed) ?? []
        stamped = try values.decodeIfPresent(Set<Int>.self, forKey: .stamped) ?? []
        settings = try values.decodeIfPresent(CourierSettings.self, forKey: .settings) ?? CourierSettings()
        onboarded = try values.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
    }
}
