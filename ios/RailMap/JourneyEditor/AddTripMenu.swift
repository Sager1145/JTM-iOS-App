import RailCore
import SwiftUI

/// A page in the existing map panel. No second presentation host is needed.
struct AddTripMenu: View {
    enum Choice { case new, guide, file, paste }

    @Environment(AppLocalization.self) private var localization
    @Binding var destination: JourneyGroupDestination
    let groups: [JourneyGroup]
    let cancel: () -> Void
    let choose: (Choice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(localization.text("ios.tab.addTrip"))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                SheetCloseButton(accessibilityLabel: Text(localization.text("ios.cancel")), action: cancel)
                    .accessibilityIdentifier("addTripCancel")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: RailSpacing.s12) {
                    JourneyGroupDestinationFields(destination: $destination, groups: groups)
                    choices.disabled(!destination.isValid(in: groups))
                }
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, RailSpacing.screenInset)
        .padding(.vertical, RailSpacing.s16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        #if os(iOS) && !targetEnvironment(macCatalyst)
        .accessibilityElement(children: .contain)
        #endif
        .accessibilityIdentifier("addTripPage")
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { RailTrace.mark("Button"); choose(.new) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "tram.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: RailSize.touch, height: RailSize.touch)
                        .background(RailPalette.accent, in: RoundedRectangle(cornerRadius: RailRadius.control, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(localization.text("ios.addTrip.new")).font(.headline)
                        Text(localization.text("ios.newTrip.entryHint"))
                            .font(.subheadline).foregroundStyle(RailPalette.detail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right").font(.body.bold()).foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
                .padding(RailSpacing.cardPadding)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: RailRadius.card, style: .continuous))
                .contentShape(.rect)
            }
            .buttonStyle(RailRowPressStyle())
            .accessibilityLabel(localization.text("ios.addTrip.new"))
            .accessibilityHint(localization.text("ios.newTrip.entryHint"))
            .accessibilityIdentifier("addTripNew")
            Text(localization.text("ios.newTrip.importHeading"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RailPalette.detail)
                .padding(.top, RailSpacing.s20)
                .padding(.bottom, RailSpacing.s8)
                .accessibilityAddTraits(.isHeader)
            action(.guide, "ios.guide.entry", "photo.on.rectangle", "addTripGuide")
            Divider().padding(.leading, WorkspaceMenuMetrics.journeyLogoSide + RailSpacing.s12)
            action(.file, "ios.addTrip.file", "folder", "addTripFile")
            Divider().padding(.leading, WorkspaceMenuMetrics.journeyLogoSide + RailSpacing.s12)
            action(.paste, "ios.addTrip.paste", "doc.on.clipboard", "addTripPaste")
        }
    }

    private func action(_ choice: Choice, _ key: String, _ symbol: String, _ identifier: String) -> some View {
        Button { RailTrace.mark("Button"); choose(choice) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(.tint).frame(width: WorkspaceMenuMetrics.journeyLogoSide)
                    .accessibilityHidden(true)
                Text(localization.text(key)).font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(RailPalette.detail)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, RailSpacing.rowVertical)
            .frame(minHeight: RailSize.touch)
            .contentShape(.rect)
        }
        .buttonStyle(RailRowPressStyle())
        .accessibilityIdentifier(identifier)
    }
}
