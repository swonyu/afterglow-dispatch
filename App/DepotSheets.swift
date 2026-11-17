import SwiftUI

struct SheetFrame<Content: View>: View {
    let title: String
    var close: () -> Void
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Postal.ink.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(title).font(.headline).lineLimit(2)
                    Spacer()
                    SmallIconButton(symbol: "xmark", label: "Close sheet", action: close)
                }.padding(22)
                ScrollView { content.padding(.horizontal, 22).padding(.bottom, 30) }
                    .scrollIndicators(.hidden)
            }.foregroundStyle(Postal.cream).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }.presentationDragIndicator(.visible)
    }
}

struct RouteMap: View {
    @Bindable var model: GameModel
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        SheetFrame(title: "Delivery route", close: { model.sheet = nil }) {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 7) {
                    CapsuleTag(text: "One good turn at a time", tint: Postal.peach)
                    Text(model.progressText).font(.title3.bold())
                    Text("Return for the optional night stamps whenever you like. No clocks. No lost lives.")
                        .font(.subheadline).foregroundStyle(Postal.secondary)
                }
                ForEach(0..<3) { district in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(LevelCatalog.levels[district * 4].district.uppercased())
                            .font(.system(.caption, design: .monospaced).bold()).tracking(1.8).foregroundStyle(Postal.mint)
                        ForEach(district * 4..<district * 4 + 4, id: \.self) { index in
                            let room = LevelCatalog.levels[index]
                            let locked = index > model.unlocked
                            Button {
                                model.sheet = nil
                                model.start(index)
                            } label: {
                                HStack(spacing: 14) {
                                    Text(String(format: "%02d", index + 1)).font(.system(.title3, design: .monospaced).bold())
                                        .foregroundStyle(locked ? Postal.secondary : Postal.peach).frame(width: 34)
                                    Text(room.title).font(.headline).multilineTextAlignment(.leading)
                                    Spacer(minLength: 4)
                                    if model.stamped.contains(index) { Image(systemName: "seal.fill").foregroundStyle(Postal.peach) }
                                    Image(systemName: locked ? "lock.fill" : model.completed.contains(index) ? "checkmark.circle.fill" : "arrow.up.right")
                                        .foregroundStyle(locked ? Postal.secondary : Postal.mint)
                                }.padding(17).frame(maxWidth: .infinity)
                                    .background(Postal.panel.opacity(locked ? 0.4 : 1), in: RoundedRectangle(cornerRadius: 18))
                            }.buttonStyle(.plain).disabled(locked).opacity(locked ? 0.55 : 1)
                                .accessibilityIdentifier("Route \(index + 1)")
                                .accessibilityLabel("Room \(index + 1), \(room.title)")
                                .accessibilityValue(locked ? "Locked. Finish earlier deliveries." : model.completed.contains(index) ? "Delivered\(model.stamped.contains(index) ? ", night stamp collected" : "")" : "Ready to deliver")
                        }
                    }
                }
            }
        }
    }
}

struct CourierSettingsView: View {
    @Bindable var model: GameModel
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    var body: some View {
        SheetFrame(title: "Settings", close: { model.sheet = nil }) {
            VStack(alignment: .leading, spacing: 24) {
                if let notice = model.saveRecoveryNotice { SaveRecoveryNotice(notice: notice) }
                VStack(spacing: 0) {
                    settingToggle("Sound", detail: "Soft, original courier tones. Respects Silent Mode.", value: $model.settings.sound)
                    Divider().overlay(Postal.secondary.opacity(0.2))
                    settingToggle("Haptics", detail: "A little tap for echoes and deliveries.", value: $model.settings.haptics)
                }.padding(.horizontal, 18).background(Postal.panel, in: RoundedRectangle(cornerRadius: 22))
                VStack(alignment: .leading, spacing: 12) {
                    Text("YOUR PACE").font(.system(.caption, design: .monospaced).bold()).tracking(1.7).foregroundStyle(Postal.mint)
                    VStack(spacing: 0) {
                        settingToggle("Gentle pace", detail: "65% speed. The same puzzles, more time to react.", value: $model.settings.gentleSpeed)
                        Divider().overlay(Postal.secondary.opacity(0.2))
                        settingToggle("Reduce motion", detail: "Removes decorative movement and courier particles.", value: $model.settings.reducedMotion)
                        Divider().overlay(Postal.secondary.opacity(0.2))
                        settingToggle("Step controls", detail: "Time waits between taps. Swipe up on an arrow to hop that way. VoiceOver uses Step controls automatically.", value: $model.settings.stepControls)
                    }.padding(.horizontal, 18).background(Postal.panel, in: RoundedRectangle(cornerRadius: 22))
                }
                if systemReduceMotion {
                    Label("Your device's Reduce Motion preference is also active.", systemImage: "accessibility")
                        .font(.footnote).foregroundStyle(Postal.secondary)
                }
                if model.usesStepControls && !model.settings.stepControls {
                    Label("Step controls are active while VoiceOver is on. Your own preference is kept for later.", systemImage: "hand.tap")
                        .font(.footnote).foregroundStyle(Postal.secondary)
                }
                Text("Assist settings never reduce your rewards. Every delivery counts.")
                    .font(.subheadline).foregroundStyle(Postal.secondary)
                Button { model.openHandbookFromSettings() } label: {
                    Label("Courier handbook", systemImage: "book.closed").font(.headline).frame(maxWidth: .infinity).padding(18)
                        .background(Postal.panel, in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain)
                Button { model.sheet = .privacy } label: {
                    Label("Privacy", systemImage: "hand.raised").font(.headline).frame(maxWidth: .infinity).padding(18)
                        .background(Postal.panel, in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain).accessibilityIdentifier("Privacy")
                #if DEBUG
                Button { model.sheet = .rewardDemo } label: {
                    Label("Reward demo", systemImage: "sparkles")
                        .font(.headline).frame(maxWidth: .infinity).padding(18)
                        .background(Postal.panel, in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain).accessibilityIdentifier("Reward demo")
                #endif
                VStack(alignment: .leading, spacing: 8) {
                    Text("Afterglow Dispatch").font(.headline)
                    Text("Version 1.0 • An offline night shift\nThis build has no ad network, accounts, tracking or purchases. Your route and preferences stay on this device.")
                        .font(.footnote).foregroundStyle(Postal.secondary).lineSpacing(3)
                }.padding(.top, 4)
            }
        }
    }

    private func settingToggle(_ title: String, detail: String, value: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: value) {
                Text(title).font(.headline)
            }.tint(Postal.mint).accessibilityIdentifier(title).accessibilityHint(detail)
            Text(detail).font(.caption).foregroundStyle(Postal.secondary)
                .fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
        }.padding(.vertical, 17)
    }
}

struct FirstDelivery: View {
    @Bindable var model: GameModel
    @State private var page = 0
    @AccessibilityFocusState private var focusedPage: Int?
    private let titles = ["Hello, night courier.", "Meet your echo.", "A brighter way through."]
    private var details: [String] { [
        model.voiceOverRunning
            ? "Time waits between actions. Activate Move left or Move right to step. On either direction, use the Actions menu to choose Hop left or Hop right. Activate Hop to jump straight up, or Wait to advance your jump or echo without steering."
            : model.usesStepControls
            ? "Time waits between actions. Tap either arrow to step. Swipe up on an arrow to hop that way, or tap HOP to jump straight up. Tap Wait to let a jump or your echo move without steering."
            : "Hold either arrow to move. Slide your thumb upward while holding to hop. Release to stop. You can also tap HOP. With Step controls, tap to move or swipe up on an arrow to hop that way.",
        "Walk a route, then tap Send echo. You return to the start. Your friendly echo repeats that route once, then waits exactly where you left it—even in the air.",
        "An echo can hold a lettered relay or become a little platform. Open the POST portal and deliver your parcel. Golden night stamps are optional. Retry is always free."
    ] }
    var body: some View {
        ZStack {
            Postal.ink.ignoresSafeArea()
            ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        CapsuleTag(text: "Courier handbook / \(page + 1) of 3")
                        Spacer()
                        if model.onboarded || model.handbookReturnsToSettings {
                            SmallIconButton(symbol: "xmark", label: "Close handbook") { model.closeHandbook() }
                        }
                    }
                    DepotIllustration().frame(height: 215).background(Postal.panel, in: RoundedRectangle(cornerRadius: 28))
                    Text(titles[page]).font(.largeTitle.bold()).foregroundStyle(Postal.cream)
                        .id("handbook-heading").accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focusedPage, equals: page)
                    Text(details[page]).font(.title3).foregroundStyle(Postal.secondary).lineSpacing(5)
                    HStack(spacing: 8) {
                        ForEach(0..<3) { index in Capsule().fill(index == page ? Postal.mint : Postal.panel).frame(width: index == page ? 28 : 8, height: 8) }
                    }.accessibilityLabel("Page \(page + 1) of 3")
                    if page == 2 {
                        Text("Need a quieter pace? Turn on Gentle pace or Step controls in Settings. The first rooms teach one idea at a time.")
                            .font(.subheadline).foregroundStyle(Postal.secondary)
                    }
                    Button(page < 2 ? "Next →" : model.handbookReturnsToSettings ? "Back to Settings" : "Let's make a delivery") {
                        if page < 2 { page += 1 } else { model.finishOnboarding() }
                    }.buttonStyle(PostalButton()).accessibilityIdentifier(page < 2 ? "Onboarding next" : "Onboarding finish")
                    if page > 0 {
                        Button { page -= 1 } label: {
                            Text("Back").font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }
                    }
                }.padding(26).frame(maxWidth: 520).frame(maxWidth: .infinity)
            }.scrollIndicators(.hidden)
                .onChange(of: page) { _, newPage in
                    scroll.scrollTo("handbook-heading", anchor: .top)
                    focusedPage = newPage
                }
            }
        }.interactiveDismissDisabled(!model.onboarded && !model.handbookReturnsToSettings)
    }
}

struct CourierPrivacy: View {
    @Bindable var model: GameModel
    var body: some View {
        SheetFrame(title: "Privacy", close: { model.sheet = nil }) {
            VStack(alignment: .leading, spacing: 22) {
                CapsuleTag(text: "An offline night shift")
                Text("Your night shift stays private.")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                privacySection("No accounts or tracking",
                    "This build has no sign-in, ad network, analytics, purchases or third-party tracking. The app sends no gameplay or usage data to a server.")
                privacySection("Your progress is saved locally",
                    "The app stores your deliveries, night stamps, current courier and echo route, handbook progress and settings on this device to continue your game. If it recovers a damaged save, it also retains one local copy of the original data.")
                #if DEBUG
                privacySection("Optional local reward demo",
                    "The development demo stores your cosmetic unlock and selected satchel separately on this device. It does not load ads, contact an ad network or request tracking permission.")
                #endif
                privacySection("No personal permissions",
                    "The game does not request your location, contacts, camera, microphone, or photos. It does not create an account or profile about you.")
                privacySection("You control your save",
                    "Retry and Clear echo affect the current room. They keep your completed deliveries. Deleting the app removes its local saved progress and preferences.")
                Button { model.sheet = .settings } label: {
                    Label("Back to Settings", systemImage: "chevron.backward")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(PostalButton()).accessibilityIdentifier("Privacy back to Settings")
                Text("Applies to version 1.0 • 15 November 2026")
                    .font(.footnote).foregroundStyle(Postal.secondary)
            }
        }
    }

    private func privacySection(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(detail).font(.subheadline).foregroundStyle(Postal.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CourierHelp: View {
    @Bindable var model: GameModel
    var body: some View {
        SheetFrame(title: "A little guidance", close: { model.sheet = nil }) {
            VStack(alignment: .leading, spacing: 23) {
                CapsuleTag(text: model.engine.room.title, tint: Postal.peach)
                Text(model.voiceOverRunning && model.roomIndex == 0
                     ? "Activate Move left or Move right to step. Use the direction’s Actions menu for Hop left or Hop right. Activate Wait to advance time. Carry your parcel to the POST portal."
                     : model.usesStepControls && model.roomIndex == 0
                     ? "Tap an arrow to step. Swipe up on an arrow to hop that way. Carry your parcel to the glowing POST portal. Time waits between your actions."
                     : model.engine.room.hint).font(.title3.weight(.medium)).lineSpacing(4)
                Divider().overlay(Postal.secondary.opacity(0.3))
                helpRow("person.2.wave.2", title: "Send an echo", body: "Your current route becomes your helper. It replays once, then holds its final position. Sending a new echo replaces the old one.")
                helpRow("arrow.up.to.line", title: "A helping hand", body: "Land on top of your echo. It is a small solid platform. Leave it in the air to reach higher.")
                helpRow("point.3.connected.trianglepath.dotted", title: "Lettered relays", body: "Your courier or your echo can hold a relay. Keep every relay held at once to open the POST portal.")
                helpRow("arrow.counterclockwise", title: "Nothing is lost", body: "Retry restarts both couriers but keeps your echo route. Clear echo starts fresh. Falling retries instantly.")
                helpRow("seal", title: "An optional detour", body: "Golden night stamps are a bonus. Deliveries unlock the next room even if you leave a stamp behind.")
                Divider().overlay(Postal.secondary.opacity(0.3))
                Text("Room layout").font(.headline)
                Text("Coordinates run from 0 to 360 across, and from 0 upward. Your courier is 20 wide and 26 tall. A hop rises about 58. In Step controls, each action advances a little time. Swipe up on an arrow to hop that way, or use its Hop left or Hop right accessibility action. Wait advances your echo or jump without steering.")
                    .font(.subheadline).foregroundStyle(Postal.secondary)
                ForEach(model.engine.room.platforms) { platform in
                    Text("Platform from \(Int(platform.rect.x)) to \(Int(platform.rect.maxX)) across, top at \(Int(platform.rect.maxY)) high.")
                        .font(.subheadline).foregroundStyle(Postal.secondary)
                }
                ForEach(Array(model.engine.room.plates.enumerated()), id: \.element.id) { index, plate in
                    Text("Relay \(String(UnicodeScalar(65 + index)!)): \(Int(plate.rect.x)) to \(Int(plate.rect.maxX)) across, at \(Int(plate.rect.y)) high.")
                        .font(.subheadline).foregroundStyle(Postal.lilac)
                }
                Text("Delivery portal: \(Int(model.engine.room.goal.x)) across, \(Int(model.engine.room.goal.y)) high.")
                    .font(.subheadline).foregroundStyle(Postal.peach)
                if let stamp = model.engine.room.stamp {
                    Text("Optional night stamp: \(Int(stamp.x)) across, \(Int(stamp.y)) high.")
                        .font(.subheadline).foregroundStyle(Postal.peach)
                }
            }
        }
    }
    private func helpRow(_ icon: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 15) {
            Image(systemName: icon).font(.title3).foregroundStyle(Postal.mint).frame(width: 28)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(body).font(.subheadline).foregroundStyle(Postal.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

