import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// The fastest way in, first on the form: scan a ticket, which fills every
/// field it can at once, or find the train in a timetable. Everything they
/// fill stays editable below and is tagged with where it came from.
struct EditorQuickFillSection: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel

    /// Timetable autofill reads Japan's published timetables only; every
    /// other region says so instead of silently offering nothing.
    static func showsJapanOnlyTimetableNote(region: Region) -> Bool { region != .jp }

    var body: some View {
        Section {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: RailSpacing.s8) { actions }
                VStack(spacing: RailSpacing.s8) { actions }
            }
            .labelStyle(.titleAndIcon)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
            .id(EditorAnchor.fill.rawValue)
            if Self.showsJapanOnlyTimetableNote(region: model.region) {
                Text(text("timetableJapanOnly",
                          fallback: "Timetable autofill is available for Japan only for now."))
                    .railText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("newTripTimetableJapanOnly")
            }
            if let count = model.ticketFillCount {
                Group {
                    if count == 0 {
                        RailStatusLabel(
                            kind: .warning,
                            text: text("ticketFilledNone", fallback: "Nothing on the ticket could be used."))
                    } else {
                        Label(text("ticketFilled", fallback: "Filled {count} fields from the ticket. Check them below.",
                                   ["count": .string(String(count))]),
                              systemImage: "checkmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("newTripTicketFilled")
            }
        } footer: {
            Text(text("autofillHint", fallback: "Your edits take priority over autofill."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .listRowSeparator(.hidden)
    }

    // Give each Form button its own hit region. An intrinsic width lets the
    // secondary layout take over before either translation gets truncated.
    @ViewBuilder private var actions: some View {
        if model.ticketRegion != nil {
            Button { RailTrace.mark("Button"); model.showsTicketScan = true } label: {
                Label(text("scanTicket", fallback: "Scan ticket"), systemImage: "viewfinder")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.railSecondary(fillsWidth: true))
            .disabled(model.catalog == nil)
            .accessibilityIdentifier("newTripScanTicket")
        }
        Button { RailTrace.mark("Button"); model.showsFillDetails = true } label: {
            Label(text("findTrain", fallback: "Find train"), systemImage: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.railPrimary(fillsWidth: true))
        .accessibilityIdentifier("newTripFillDetails")
    }
}
