import SwiftUI
import Observation
import AVFoundation

@MainActor @Observable final class GameModel {
    var engine: GameEngine
    var completed: Set<Int> = []
    var stamped: Set<Int> = []
    var settings = CourierSettings()
    var onboarded = false
    var handbookReturnsToSettings = false
    var playing = false
    var paused = false
    var sheet: CourierSheet?
    var feedback = 0
    var lastSaveError = false
    private(set) var saveRecoveryNotice: String?
    #if DEBUG
    private(set) var rewardPreview = OptionalRewardController(mode: .mock)
    private(set) var cosmeticSaveError = false
    #endif
    private(set) var voiceOverRunning = false
    private(set) var inputCancellationGeneration: UInt64 = 0
    @ObservationIgnored private var directionalInput = DirectionalInput()
    @ObservationIgnored private var wantsJump = false
    @ObservationIgnored private var lastTime: TimeInterval?
    @ObservationIgnored private var accumulator = 0.0
    @ObservationIgnored private var saveCounter = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let soundBox = CourierSound()
    @ObservationIgnored private let saveStore: DeliverySaveStore
    #if DEBUG
    @ObservationIgnored private let cosmeticStorageKey = "afterglow.demo-cosmetics.v1"
    #endif

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let testing = arguments.contains("--uitesting")
        let selectedDefaults = testing ? UserDefaults(suiteName: "dev.local.EchoCourier.ui-tests")! : .standard
        defaults = selectedDefaults
        if testing && arguments.contains("--fresh") {
            selectedDefaults.removePersistentDomain(forName: "dev.local.EchoCourier.ui-tests")
        }
        saveStore = DeliverySaveStore(defaults: selectedDefaults)
        engine = GameEngine(roomIndex: 0)
        if let save = saveStore.load() {
            if let savedEngine = save.engine,
               let encodedEngine = try? JSONEncoder().encode(savedEngine),
               let restored = GameEngine.restore(from: encodedEngine) { engine = restored }
            completed = save.completed.filter { LevelCatalog.levels.indices.contains($0) }
            stamped = save.stamped.filter { LevelCatalog.levels.indices.contains($0) }
            settings = save.settings
            onboarded = save.onboarded
        }
        saveRecoveryNotice = saveStore.notice
        #if DEBUG
        if let data = selectedDefaults.data(forKey: cosmeticStorageKey),
           let cosmetics = try? JSONDecoder().decode(CourierCosmetics.self, from: data) {
            rewardPreview = OptionalRewardController(mode: .mock, cosmetics: cosmetics)
        }
        #endif
        if testing && arguments.contains("--skip-onboarding") { onboarded = true }
        voiceOverRunning = UIAccessibility.isVoiceOverRunning
    }

    var usesAmberSatchel: Bool {
        #if DEBUG
        rewardPreview.cosmetics.selected == .amber
        #else
        false
        #endif
    }

    var usesStepControls: Bool { settings.stepControls || voiceOverRunning }
    var acceptsGameplayInput: Bool { playing && !paused && sheet == nil && !engine.completed }

    var unlocked: Int { min((completed.max() ?? -1) + 1, LevelCatalog.levels.count - 1) }
    var roomIndex: Int { LevelCatalog.levels.firstIndex(where: { $0.id == engine.room.id }) ?? 0 }
    var hasEcho: Bool { !engine.echoFrames.isEmpty }
    var progressText: String { "\(completed.count) of \(LevelCatalog.levels.count) delivered" }
    var statusDescription: String {
        let p = engine.player
        var description = "Courier at \(Int(p.x)) across, \(Int(p.y)) high. \(p.grounded ? "On a platform." : "In the air.") \(engine.gateOpen ? "Delivery portal open." : "Relays are not all held.") \(hasEcho ? "Echo active." : "No echo recorded.") \(engine.activePlateIDs.count) of \(engine.room.plates.count) relays held."
        if let echo = engine.echoFrame {
            description += " Echo at \(Int(echo.x)) across, \(Int(echo.y)) high, \(engine.echoProgress >= 1 ? "waiting" : "replaying")."
        }
        let held = engine.room.plates.enumerated().compactMap { index, plate -> String? in
            engine.activePlateIDs.contains(plate.id) ? String(UnicodeScalar(65 + index)!) : nil
        }
        if !held.isEmpty { description += " Held relays: " + held.joined(separator: ", ") + "." }
        description += engine.stampsCollected ? " Night stamp collected." : " Night stamp not yet collected."
        return description
    }

    func start(_ index: Int? = nil) {
        if let index { engine = GameEngine(roomIndex: index) }
        playing = true
        paused = false
        stopInput()
        if !onboarded { handbookReturnsToSettings = false; sheet = .onboarding }
        save()
    }

    func home() {
        stopInput()
        playing = false
        paused = false
        save()
    }

    func resetClock() { lastTime = nil; accumulator = 0 }
    func stopInput() {
        directionalInput.reset()
        wantsJump = false
        resetClock()
        inputCancellationGeneration &+= 1
    }

    func updateVoiceOver(_ enabled: Bool) {
        guard voiceOverRunning != enabled else { return }
        voiceOverRunning = enabled
        stopInput()
    }

    func beginMove(_ direction: Double) {
        guard acceptsGameplayInput, !usesStepControls else { return }
        directionalInput.press(direction)
    }

    // Releases always run, including cancellation after pause or sheet presentation.
    func endMove(_ direction: Double) { directionalInput.release(direction) }

    func jump() {
        guard acceptsGameplayInput else { return }
        if usesStepControls { stepAction(direction: 0, jump: true) }
        else { wantsJump = true }
    }

    func nudge(_ direction: Double) {
        guard acceptsGameplayInput else { return }
        if usesStepControls { stepAction(direction: direction, jump: false) }
        else { directionalInput.nudge(direction) }
    }

    func stepAction(direction: Double, jump: Bool) {
        guard acceptsGameplayInput, usesStepControls else { return }
        for frame in 0..<12 { simulate(direction: direction, jump: jump && frame == 0) }
        save()
    }

    func advance(now: TimeInterval) {
        guard acceptsGameplayInput, !usesStepControls else { resetClock(); return }
        guard let previous = lastTime else { lastTime = now; return }
        lastTime = now
        accumulator += min(max(now - previous, 0), 0.08) * (settings.gentleSpeed ? 0.65 : 1)
        while accumulator >= 1.0 / 60 {
            accumulator -= 1.0 / 60
            simulate(direction: directionalInput.direction, jump: wantsJump)
            wantsJump = false
            directionalInput.tick()
            if engine.completed { break }
        }
        saveCounter += 1
        if saveCounter >= 120 { saveCounter = 0; save() }
    }

    private func simulate(direction: Double, jump: Bool) {
        let wasComplete = engine.completed
        let oldAttempts = engine.attempts
        let wasStamped = engine.stampsCollected
        let wasGrounded = engine.player.grounded
        engine.step(move: direction, jump: jump)
        if jump && wasGrounded { sound(.hop) }
        if engine.attempts > oldAttempts { sound(.retry); feedback += 1 }
        if engine.stampsCollected && !wasStamped { sound(.stamp); feedback += 1 }
        if engine.completed && !wasComplete {
            completed.insert(roomIndex)
            if engine.stampsCollected { stamped.insert(roomIndex) }
            sound(.delivery)
            feedback += 1
            stopInput()
            save()
        }
    }

    func bank() {
        guard acceptsGameplayInput, engine.canBankEcho else { return }
        engine.bankEcho()
        stopInput()
        sound(.echo)
        feedback += 1
        save()
    }

    func retry() {
        guard acceptsGameplayInput else { return }
        engine.retry(); stopInput(); sound(.retry); save()
    }
    func clear() {
        guard acceptsGameplayInput else { return }
        engine.clearEcho(); stopInput(); save()
    }
    func next() { start(min(roomIndex + 1, LevelCatalog.levels.count - 1)) }

    func suspend() {
        if playing { paused = true }
        stopInput()
        soundBox.stop()
        cancelRewardPreview()
        save()
    }

    func resume() { paused = false; stopInput() }
    func openHandbookFromSettings() {
        handbookReturnsToSettings = true
        sheet = .onboarding
        stopInput()
    }
    func closeHandbook() {
        sheet = handbookReturnsToSettings ? .settings : nil
        handbookReturnsToSettings = false
        stopInput()
    }
    func finishOnboarding() {
        onboarded = true
        closeHandbook()
        save()
    }

    func save() {
        let save = DeliverySave(engine: engine, completed: completed, stamped: stamped, settings: settings, onboarded: onboarded)
        lastSaveError = !saveStore.save(save)
        saveRecoveryNotice = saveStore.notice ?? (lastSaveError
            ? "Your current progress could not be saved. The previous save has been kept. You can continue playing in this session."
            : nil)
    }

    // The optional preview has its own storage and never changes campaign data.
    // Release builds cannot construct or display a provider.
    func cancelRewardPreview() {
        #if DEBUG
        rewardPreview.interrupt()
        #endif
    }

    #if DEBUG
    func beginRewardPreview() { rewardPreview.begin() }

    func completeRewardPreview(id: UUID) {
        if rewardPreview.complete(id: id) { saveCosmetics() }
    }

    func declineRewardPreview(id: UUID) { rewardPreview.cancel(id: id) }

    func selectCosmetic(_ cosmetic: CourierCosmetic) {
        if rewardPreview.select(cosmetic) { saveCosmetics() }
    }

    private func saveCosmetics() {
        guard let data = try? JSONEncoder().encode(rewardPreview.cosmetics) else {
            cosmeticSaveError = true
            return
        }
        defaults.set(data, forKey: cosmeticStorageKey)
        cosmeticSaveError = defaults.data(forKey: cosmeticStorageKey) != data
    }
    #endif

    private func sound(_ cue: CourierSound.Cue) { if settings.sound { soundBox.play(cue) } }
}

enum CourierSheet: String, Identifiable {
    case routes, settings, onboarding, help, privacy
    #if DEBUG
    case rewardDemo
    #endif
    var id: String { rawValue }
}

/// Tiny synthesized tones, generated locally. Ambient audio respects Silent Mode.
@MainActor final class CourierSound {
    enum Cue { case hop, echo, stamp, delivery, retry }
    private var player: AVAudioPlayer?
    init() { try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers]) }
    func stop() { player?.stop() }
    func play(_ cue: Cue) {
        let notes: [Double]
        switch cue {
        case .hop: notes = [420, 580]
        case .echo: notes = [330, 494, 660]
        case .stamp: notes = [740, 988]
        case .delivery: notes = [392, 494, 587, 784]
        case .retry: notes = [220, 165]
        }
        let rate = 22050
        let noteFrames = 1600
        var pcm = [Int16]()
        for frequency in notes {
            for frame in 0..<noteFrames {
                let t = Double(frame) / Double(rate)
                let envelope = sin(.pi * Double(frame) / Double(noteFrames))
                pcm.append(Int16(sin(2 * .pi * frequency * t) * envelope * 2400))
            }
        }
        var data = Data()
        func word(_ value: UInt32, bytes: Int) { for shift in 0..<bytes { data.append(UInt8((value >> (shift * 8)) & 255)) } }
        data.append(contentsOf: Array("RIFF".utf8)); word(UInt32(pcm.count * 2 + 36), bytes: 4)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); word(16, bytes: 4); word(1, bytes: 2); word(1, bytes: 2)
        word(UInt32(rate), bytes: 4); word(UInt32(rate * 2), bytes: 4); word(2, bytes: 2); word(16, bytes: 2)
        data.append(contentsOf: Array("data".utf8)); word(UInt32(pcm.count * 2), bytes: 4)
        for sample in pcm { word(UInt32(UInt16(bitPattern: sample)), bytes: 2) }
        player = try? AVAudioPlayer(data: data)
        player?.volume = 0.5
        player?.play()
    }
}
