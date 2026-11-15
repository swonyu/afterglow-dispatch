#if DEBUG
import SwiftUI

/// A local, explicit interaction preview. This file contributes no UI in Release.
struct OptionalRewardView: View {
    @Bindable var model: GameModel

    var body: some View {
        SheetFrame(title: "Optional reward demo", close: { model.sheet = .settings }) {
            VStack(alignment: .leading, spacing: 22) {
                CapsuleTag(text: "Local demo • No ad network", tint: Postal.peach)
                Text("A little amber afterglow.")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Try an optional cosmetic reward. This demo shows no advertising and makes no network requests. You can leave at any time.")
                    .font(.body).foregroundStyle(Postal.secondary)
                CourierAppearancePreview(amber: model.usesAmberSatchel)
                    .frame(height: 124).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Amber satchel trim").font(.title3.bold())
                    Text(model.rewardPreview.cosmetics.amberUnlocked ? "Amber satchel unlocked" : "Amber satchel locked")
                        .foregroundStyle(Postal.mint)
                        .accessibilityIdentifier("Reward demo status")
                    Text("Selected: \(model.usesAmberSatchel ? "Amber satchel" : "Original satchel")")
                        .font(.subheadline).foregroundStyle(Postal.secondary)
                        .accessibilityLabel("Selected cosmetic")
                        .accessibilityValue(model.usesAmberSatchel ? "Amber satchel" : "Original satchel")
                        .accessibilityIdentifier("Selected cosmetic")
                    Text("A narrow warm accent on your bag. The courier, mint echo and every puzzle work exactly the same.")
                        .font(.subheadline).foregroundStyle(Postal.secondary)
                }
                if let presentation = model.rewardPreview.activePresentation {
                    VStack(alignment: .leading, spacing: 16) {
                        Label("Demo in progress", systemImage: "play.rectangle")
                            .font(.headline)
                        Text("For this local demo, finish explicitly to unlock the trim. Cancelling grants nothing and never costs a retry or delivery.")
                            .foregroundStyle(Postal.secondary)
                        Button("Finish demo and unlock") {
                            model.completeRewardPreview(id: presentation)
                        }.buttonStyle(PostalButton(tint: Postal.peach))
                            .accessibilityIdentifier("Complete reward demo")
                        Button("Cancel demo") {
                            model.declineRewardPreview(id: presentation)
                        }.font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                            .accessibilityIdentifier("Cancel reward demo")
                    }.padding(18).background(Postal.panel, in: RoundedRectangle(cornerRadius: 22))
                } else if model.rewardPreview.canBegin {
                    if model.rewardPreview.status == .cancelled || model.rewardPreview.status == .interrupted {
                        Text("Demo ended. Your deliveries are unaffected.")
                            .font(.subheadline).foregroundStyle(Postal.secondary)
                    }
                    Button("Try the optional reward demo") { model.beginRewardPreview() }
                        .buttonStyle(PostalButton(tint: Postal.peach))
                        .accessibilityIdentifier("Begin reward demo")
                }
                VStack(spacing: 12) {
                    Button("Use amber satchel") { model.selectCosmetic(.amber) }
                        .buttonStyle(PostalButton(tint: Postal.peach))
                        .disabled(!model.rewardPreview.cosmetics.amberUnlocked)
                        .opacity(model.rewardPreview.cosmetics.amberUnlocked ? 1 : 0.55)
                        .accessibilityIdentifier("Use amber satchel")
                    Button("Use original satchel") { model.selectCosmetic(.original) }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                        .background(Postal.panel, in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityIdentifier("Use original satchel")
                }
                if model.cosmeticSaveError {
                    Label("The appearance could not be saved. You can still play.", systemImage: "exclamationmark.circle")
                        .font(.subheadline).foregroundStyle(Postal.peach)
                }
                Text("Normal progression, stamps, replay and offline play are always available. This preview is included only in development builds.")
                    .font(.footnote).foregroundStyle(Postal.secondary)
                Button("Back to Settings") { model.sheet = .settings }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("Back to Settings")
            }
        }.onDisappear { model.cancelRewardPreview() }
    }
}

private struct CourierAppearancePreview: View {
    let amber: Bool
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - 48, y: center.y - 48, width: 96, height: 96)),
                with: .color(Postal.mint.opacity(0.22)),
                style: StrokeStyle(lineWidth: 1, dash: [3, 6])
            )
            context.translateBy(x: center.x - 27, y: center.y + 37)
            context.scaleBy(x: 3, y: 3)
            context.translateBy(x: 0, y: -400)
            RoomPainter.courier(x: 0, y: 0, color: Postal.peach, facing: 1,
                                echo: false, amberSatchel: amber, context: &context)
        }.background(Postal.panel, in: RoundedRectangle(cornerRadius: 24))
    }
}
#endif
