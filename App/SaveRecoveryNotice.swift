import SwiftUI

struct SaveRecoveryNotice: View {
    let notice: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Local save notice", systemImage: "externaldrive.badge.exclamationmark")
                .font(.headline).foregroundStyle(Postal.peach)
            Text(notice).font(.subheadline).foregroundStyle(Postal.cream)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Postal.peach.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Postal.peach.opacity(0.3)))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("Local save notice")
    }
}
