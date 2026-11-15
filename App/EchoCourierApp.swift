import SwiftUI
import Combine
import UIKit

@main
struct EchoCourierApp: App {
    @State private var model = GameModel()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            CourierRoot(model: model)
                .preferredColorScheme(.dark)
                .tint(Postal.mint)
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active { model.suspend() }
                    else {
                        model.updateVoiceOver(UIAccessibility.isVoiceOverRunning)
                        model.resetClock()
                    }
                }
        }
    }
}

enum Postal {
    static let ink = Color(red: 0.045, green: 0.105, blue: 0.15)
    static let panel = Color(red: 0.075, green: 0.17, blue: 0.215)
    static let mint = Color(red: 0.52, green: 0.88, blue: 0.81)
    static let peach = Color(red: 1, green: 0.73, blue: 0.48)
    static let cream = Color(red: 0.98, green: 0.94, blue: 0.84)
    static let lilac = Color(red: 0.72, green: 0.70, blue: 0.93)
    static let secondary = Color(red: 0.63, green: 0.75, blue: 0.77)
}

struct CourierRoot: View {
    @Bindable var model: GameModel
    private let ticker = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Postal.ink.ignoresSafeArea()
            if model.playing { DeliveryView(model: model) }
            else { DepotView(model: model) }
        }
        .foregroundStyle(Postal.cream)
        .sheet(item: $model.sheet, onDismiss: { model.stopInput(); model.cancelRewardPreview(); model.save() }) { sheet in
            switch sheet {
            case .routes: RouteMap(model: model)
            case .settings: CourierSettingsView(model: model)
            case .onboarding: FirstDelivery(model: model)
            case .help: CourierHelp(model: model)
            case .privacy: CourierPrivacy(model: model)
            #if DEBUG
            case .rewardDemo: OptionalRewardView(model: model)
            #endif
            }
        }
        .onReceive(ticker) { model.advance(now: $0.timeIntervalSinceReferenceDate) }
        .onAppear { model.updateVoiceOver(UIAccessibility.isVoiceOverRunning) }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in
            model.updateVoiceOver(UIAccessibility.isVoiceOverRunning)
        }
        .sensoryFeedback(.success, trigger: model.feedback) { _, _ in model.settings.haptics }
        .onChange(of: model.sheet) { _, _ in model.stopInput(); model.cancelRewardPreview() }
        .onChange(of: model.settings) { model.stopInput(); model.save() }
        .onChange(of: model.saveRecoveryNotice) { _, notice in
            if model.voiceOverRunning, let notice {
                UIAccessibility.post(notification: .announcement, argument: notice)
            }
        }
    }
}

struct CapsuleTag: View {
    let text: String
    var tint: Color = Postal.mint
    var body: some View {
        Text(text.uppercased()).font(.system(.caption2, design: .monospaced).weight(.bold))
            .lineLimit(1).minimumScaleFactor(0.65)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .tracking(1.5).foregroundStyle(tint)
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(tint.opacity(0.09), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.25)))
    }
}

struct PostalButton: ButtonStyle {
    var tint: Color = Postal.mint
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(Postal.ink)
            .frame(maxWidth: .infinity).padding(.vertical, 17)
            .background(tint.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct SmallIconButton: View {
    var symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
                .frame(width: 48, height: 48)
                .background(Postal.panel, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(label)
    }
}

struct DepotView: View {
    @Bindable var model: GameModel
    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        CapsuleTag(text: "Night service / 01")
                        Spacer()
                        SmallIconButton(symbol: "slider.horizontal.3", label: "Settings") { model.sheet = .settings }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Afterglow").font(.system(size: 49, weight: .bold, design: .rounded))
                        Text("Dispatch").font(.system(size: 49, weight: .bold, design: .rounded)).foregroundStyle(Postal.peach)
                    }.tracking(-2).minimumScaleFactor(0.65).accessibilityElement(children: .combine)
                    Text("A little help from\nyour past self.")
                        .font(.title3.weight(.medium)).foregroundStyle(Postal.secondary).lineSpacing(3)
                    ZStack(alignment: .bottomLeading) {
                        DepotIllustration()
                        HStack(spacing: 8) {
                            Image(systemName: "sparkle")
                            Text("12 rooms. Two couriers. One you.")
                        }.font(.caption.weight(.medium)).padding(16)
                            .foregroundStyle(Postal.cream)
                    }.frame(height: min(245, proxy.size.height * 0.32))
                        .background(Postal.panel, in: RoundedRectangle(cornerRadius: 28))
                        .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(Postal.mint.opacity(0.15)))
                        .accessibilityLabel("An apricot courier and a mint echo meeting under the moon")
                    if let notice = model.saveRecoveryNotice { SaveRecoveryNotice(notice: notice) }
                    VStack(spacing: 12) {
                        Button { model.start() } label: {
                            HStack { Text(model.completed.isEmpty && model.engine.tick == 0 ? "Begin the night shift" : "Continue delivery"); Spacer(); Image(systemName: "arrow.right") }
                                .padding(.horizontal, 20)
                        }.buttonStyle(PostalButton()).accessibilityIdentifier("Play")
                        Button { model.sheet = .routes } label: {
                            HStack { Text("Delivery route"); Spacer(); Text("\(model.completed.count)/12").monospacedDigit(); Image(systemName: "square.grid.2x2") }
                                .font(.headline).padding(19).background(Postal.panel, in: RoundedRectangle(cornerRadius: 18))
                        }.buttonStyle(.plain).accessibilityIdentifier("Routes")
                    }
                    HStack {
                        Text("OFFLINE • NO RUSH • JUST YOU")
                            .font(.system(.caption2, design: .monospaced)).tracking(1.1)
                        Spacer()
                        Image(systemName: "moon.stars")
                    }.foregroundStyle(Postal.secondary)
                }.padding(24).frame(maxWidth: 520).frame(maxWidth: .infinity)
            }.scrollIndicators(.hidden)
        }
    }
}

struct DeliveryView: View {
    @Bindable var model: GameModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AccessibilityFocusState private var overlayAction: OverlayAction?
    private enum OverlayAction: Hashable { case resume, nextDelivery, depot }
    private var showsDeliveryOverlay: Bool { model.paused || model.engine.completed }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 710
            VStack(spacing: compact ? 8 : 13) {
                HStack {
                    SmallIconButton(symbol: "square.grid.2x2", label: "Delivery route") { model.stopInput(); model.sheet = .routes }
                    Spacer()
                    CapsuleTag(text: "Delivery \(String(format: "%02d", model.roomIndex + 1)) / 12", tint: Postal.peach)
                    Spacer()
                    SmallIconButton(symbol: "pause.fill", label: "Pause") { model.suspend() }
                }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.engine.room.district.uppercased()).font(.system(.caption2, design: .monospaced)).tracking(1.5).foregroundStyle(Postal.secondary)
                        Text(model.engine.room.title).font(compact ? .title3.bold() : .title2.bold()).lineLimit(1).minimumScaleFactor(0.65)
                    }
                    Spacer()
                    Image(systemName: model.engine.stampsCollected ? "seal.fill" : "seal")
                        .font(.title2).foregroundStyle(model.engine.stampsCollected ? Postal.peach : Postal.secondary)
                        .accessibilityLabel(model.engine.stampsCollected ? "Night stamp collected" : "Optional night stamp")
                    SmallIconButton(symbol: "questionmark", label: "Room hint") { model.stopInput(); model.sheet = .help }
                }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                ZStack {
                    RoomCanvas(engine: model.engine, reducedMotion: systemReduceMotion || model.settings.reducedMotion, amberSatchel: model.usesAmberSatchel)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Delivery room")
                        .accessibilityValue(model.statusDescription)
                        .accessibilityIdentifier("Room")
                        .accessibilityAction(named: "Describe room layout") { model.sheet = .help }
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Postal.mint.opacity(0.2)))
                }
                .aspectRatio(0.9, contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity)
                routeStatus
                HStack(spacing: 10) {
                    Button { model.retry() } label: {
                        Image(systemName: "arrow.counterclockwise").frame(width: 52, height: 49).background(Postal.panel, in: RoundedRectangle(cornerRadius: 15))
                    }.accessibilityLabel("Retry room").accessibilityHint("Restart your courier and replay the current echo").accessibilityIdentifier("Retry")
                    Button { model.bank() } label: {
                        Label(model.hasEcho ? "Replace echo" : "Send echo", systemImage: "person.2.wave.2")
                            .font(.headline).frame(maxWidth: .infinity).frame(height: 49)
                            .foregroundStyle(Postal.ink).background(Postal.mint, in: RoundedRectangle(cornerRadius: 15))
                    }.accessibilityIdentifier("Bank echo").accessibilityHint("Record this route, return to start, and let your echo replay it")
                        .disabled(!model.engine.canBankEcho)
                    Button { model.clear() } label: {
                        Image(systemName: "xmark").frame(width: 48, height: 49).background(Postal.panel, in: RoundedRectangle(cornerRadius: 15))
                    }.accessibilityLabel("Clear echo").accessibilityIdentifier("Clear echo").disabled(!model.hasEcho)
                }.buttonStyle(.plain).disabled(!model.acceptsGameplayInput)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                ThumbPad(model: model, compact: compact)
                if !compact {
                    Text(model.usesStepControls ? "Tap to step · swipe up on an arrow to hop that way" : "Hold to move · swipe up while holding to hop")
                        .font(.caption2).foregroundStyle(Postal.secondary)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
            }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 10)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
                .disabled(model.sheet != nil || showsDeliveryOverlay)
                .accessibilityHidden(showsDeliveryOverlay)
                .overlay {
                    if showsDeliveryOverlay {
                        ZStack {
                            Postal.ink.opacity(0.72).ignoresSafeArea()
                            ViewThatFits(in: .vertical) {
                                deliveryOverlay.fixedSize(horizontal: false, vertical: true)
                                ScrollView { deliveryOverlay }
                            }.padding(.vertical, 10)
                        }
                        .onAppear { focusOverlayAction() }
                        .onDisappear { overlayAction = nil }
                        .onChange(of: model.sheet) { _, _ in focusOverlayAction() }
                        .onChange(of: model.voiceOverRunning) { _, enabled in
                            if enabled { focusOverlayAction() }
                        }
                    }
                }
        }
    }

    private func focusOverlayAction() {
        guard model.sheet == nil else { overlayAction = nil; return }
        if model.engine.completed {
            overlayAction = model.roomIndex < 11 ? .nextDelivery : .depot
        } else if model.paused {
            overlayAction = .resume
        } else {
            overlayAction = nil
        }
    }

    @ViewBuilder private var deliveryOverlay: some View {
        if model.engine.completed { deliveryComplete }
        else { pauseCard }
    }

    private var routeStatus: some View {
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: model.hasEcho ? (model.engine.echoProgress >= 1 ? "pause.circle.fill" : "play.circle.fill") : "record.circle")
                    .foregroundStyle(model.hasEcho ? Postal.mint : Postal.peach)
                Text(model.engine.recordingFull ? "Route full · send it or retry" : !model.hasEcho ? "Recording your route" : model.engine.echoProgress >= 1 ? "Echo waiting for you" : "Echo replaying your route")
                    .font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                    .accessibilityIdentifier("Echo status")
                Spacer(minLength: 2)
                if let notice = model.saveRecoveryNotice {
                    Button { model.suspend(); model.sheet = .settings } label: {
                        Image(systemName: "exclamationmark.circle")
                            .font(.title3).foregroundStyle(Postal.peach)
                            .frame(minWidth: 44, minHeight: 44)
                    }.buttonStyle(.plain)
                        .accessibilityLabel("Local save notice")
                        .accessibilityHint(notice)
                        .accessibilityIdentifier("Show local save notice")
                } else {
                    Text(String(format: "%.1fs", model.engine.recordingSeconds))
                        .font(.system(.caption2, design: .monospaced)).monospacedDigit()
                        .accessibilityLabel(String(format: "Recorded route, %.1f seconds", model.engine.recordingSeconds))
                }
            }
            if model.hasEcho {
                ProgressView(value: model.engine.echoProgress).tint(Postal.mint)
                    .accessibilityLabel("Echo replay progress")
                    .accessibilityIdentifier("Echo replay progress")
                    .accessibilityValue("\(Int(model.engine.echoProgress * 100)) percent")
            }
            if model.usesStepControls {
                HStack {
                    Text("STEP · TIME WAITS FOR YOU")
                        .font(.system(.caption2, design: .monospaced).weight(.medium))
                    Spacer()
                    Button("Wait") { model.stepAction(direction: 0, jump: false) }
                        .font(.caption.bold()).frame(minWidth: 54, minHeight: 44)
                        .background(Postal.panel, in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityLabel("Wait one step").accessibilityIdentifier("Wait one step")
                        .disabled(!model.acceptsGameplayInput)
                }.foregroundStyle(Postal.mint)
            } else if model.settings.gentleSpeed {
                Text("GENTLE PACE · 0.65×").font(.system(.caption2, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .trailing).foregroundStyle(Postal.mint)
            }
        }.foregroundStyle(Postal.secondary).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var pauseCard: some View {
        VStack(spacing: 16) {
            CapsuleTag(text: "Take your time")
            Text("Route paused").font(.title2.bold())
            Text("Your courier and echo are safe here.").font(.subheadline).foregroundStyle(Postal.secondary).multilineTextAlignment(.center)
            if let notice = model.saveRecoveryNotice { SaveRecoveryNotice(notice: notice) }
            Button("Resume delivery") { model.resume() }.buttonStyle(PostalButton()).accessibilityIdentifier("Resume")
                .accessibilityFocused($overlayAction, equals: .resume)
            HStack(spacing: 12) {
                Button { model.sheet = .settings } label: {
                    Text("Settings").frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                Button { model.home() } label: {
                    Text("Back to depot").frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }.font(.subheadline.bold()).padding(.top, 2)
        }.padding(23).background(Postal.ink.opacity(0.98), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Postal.mint.opacity(0.3)))
            .padding(18)
    }

    private var deliveryComplete: some View {
        VStack(spacing: 14) {
            Image(systemName: "envelope.badge.shield.half.filled").font(.system(size: 36)).foregroundStyle(Postal.peach)
            Text(model.completed.count == 12 ? "Night shift complete" : "Special delivery!").font(.title2.bold())
            Text(model.completed.count == 12 ? "Every light in the city is a little warmer. Thanks to you, and you." : "A small parcel. A brighter night.")
                .font(.subheadline).foregroundStyle(Postal.secondary).multilineTextAlignment(.center)
            if model.engine.stampsCollected { CapsuleTag(text: "Night stamp collected", tint: Postal.peach) }
            if let notice = model.saveRecoveryNotice { SaveRecoveryNotice(notice: notice) }
            if model.roomIndex < 11 {
                Button("Next delivery →") { model.next() }.buttonStyle(PostalButton()).accessibilityIdentifier("Next delivery")
                    .accessibilityFocused($overlayAction, equals: .nextDelivery)
            } else {
                Button("Back to the depot") { model.home() }.buttonStyle(PostalButton())
                    .accessibilityFocused($overlayAction, equals: .depot)
            }
            Button { model.start(model.roomIndex) } label: {
                Text("Replay this room").font(.subheadline.bold())
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
        }.padding(23).background(Postal.ink.opacity(0.98), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Postal.peach.opacity(0.4))).padding(18)
    }
}

struct ThumbPad: View {
    @Bindable var model: GameModel
    var compact: Bool
    var body: some View {
        HStack(spacing: 8) {
            directionControl(-1, symbol: "arrow.left", label: "Move left")
            Button { model.jump() } label: {
                VStack(spacing: 3) { Image(systemName: "arrow.up").font(.title3.bold()); Text("HOP").font(.system(.caption2, design: .monospaced).bold()) }
                    .frame(maxWidth: .infinity).frame(height: compact ? 62 : 76)
                    .background(Postal.peach.opacity(0.15), in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Postal.peach.opacity(0.3)))
            }.buttonStyle(.plain).foregroundStyle(Postal.peach).accessibilityLabel("Hop").accessibilityIdentifier("Hop")
            directionControl(1, symbol: "arrow.right", label: "Move right")
        }.disabled(!model.acceptsGameplayInput).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func directionControl(_ direction: Double, symbol: String, label: String) -> some View {
        ZStack {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.title3.bold())
                Text(direction < 0 ? "LEFT" : "RIGHT").font(.system(.caption2, design: .monospaced).bold())
            }.accessibilityHidden(true)
            DirectionTouchSurface(
                label: label,
                hopLabel: direction < 0 ? "Hop left" : "Hop right",
                stepMode: model.usesStepControls,
                enabled: model.acceptsGameplayInput,
                inputCancellationGeneration: model.inputCancellationGeneration,
                press: { model.beginMove(direction) },
                release: { model.endMove(direction) },
                tap: { model.nudge(direction) },
                swipeHop: {
                    if model.usesStepControls { model.stepAction(direction: direction, jump: true) }
                    else { model.jump() }
                },
                accessibleHop: {
                    if model.usesStepControls { model.stepAction(direction: direction, jump: true) }
                    else { model.nudge(direction); model.jump() }
                }
            )
        }.frame(maxWidth: .infinity).frame(height: compact ? 62 : 76)
            .background(Postal.panel, in: RoundedRectangle(cornerRadius: 18))
    }
}

/// A direction owns only its own touch. UIKit also delivers cancellation and
/// release-outside events, so a dismissed sheet or interrupted hold cannot stick.
private struct DirectionTouchSurface: UIViewRepresentable {
    let label: String
    let hopLabel: String
    let stepMode: Bool
    let enabled: Bool
    let inputCancellationGeneration: UInt64
    let press: () -> Void
    let release: () -> Void
    let tap: () -> Void
    let swipeHop: () -> Void
    let accessibleHop: () -> Void

    func makeUIView(context: Context) -> CourierDirectionControl { CourierDirectionControl() }

    func updateUIView(_ view: CourierDirectionControl, context: Context) {
        if view.stepMode != stepMode || !enabled || view.inputCancellationGeneration != inputCancellationGeneration {
            view.cancelHeldTouch()
        }
        view.inputCancellationGeneration = inputCancellationGeneration
        view.stepMode = stepMode
        view.isEnabled = enabled
        view.onPress = press
        view.onRelease = release
        view.onTap = tap
        view.onSwipeHop = swipeHop
        view.onAccessibleHop = accessibleHop
        view.accessibilityLabel = label
        view.accessibilityIdentifier = label
        let directionName = label == "Move left" ? "left" : "right"
        view.accessibilityUserInputLabels = [label, directionName.capitalized, "Step \(directionName)"]
        view.accessibilityHint = stepMode
            ? "Tap to move one step. Swipe up to hop this way, or choose \(hopLabel) in Actions."
            : "Hold to move. Slide upward to hop. Release to stop."
        view.accessibilityTraits = enabled ? [.button] : [.button, .notEnabled]
        view.accessibilityCustomActions = [UIAccessibilityCustomAction(name: hopLabel, target: view, selector: #selector(CourierDirectionControl.performAccessibleHop))]
    }

    static func dismantleUIView(_ view: CourierDirectionControl, coordinator: ()) { view.cancelHeldTouch() }
}

@MainActor
private final class CourierDirectionControl: UIControl {
    var stepMode = false
    var inputCancellationGeneration: UInt64 = 0
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    var onTap: (() -> Void)?
    var onSwipeHop: (() -> Void)?
    var onAccessibleHop: (() -> Void)?
    private var contactActive = false
    private var startY: CGFloat = 0
    private var hopped = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.cornerRadius = 18
        isAccessibilityElement = true
        isMultipleTouchEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled else { return false }
        contactActive = true
        backgroundColor = UIColor.white.withAlphaComponent(0.08)
        startY = touch.location(in: self).y
        hopped = false
        if !stepMode { onPress?() }
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled, contactActive else { cancelHeldTouch(); return false }
        if touch.location(in: self).y - startY < -18 && !hopped {
            hopped = true
            onSwipeHop?()
        }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        let shouldStep = contactActive && isEnabled && stepMode && !hopped
        cancelHeldTouch()
        if shouldStep { onTap?() }
    }

    override func cancelTracking(with event: UIEvent?) { cancelHeldTouch() }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { cancelHeldTouch() }
    }

    func cancelHeldTouch() {
        if contactActive { onRelease?() }
        contactActive = false
        hopped = false
        backgroundColor = .clear
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        onTap?()
        return true
    }

    @objc func performAccessibleHop() -> Bool {
        guard isEnabled else { return false }
        onAccessibleHop?()
        return true
    }
}

