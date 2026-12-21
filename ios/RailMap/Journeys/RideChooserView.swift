import RailCore
import RailPresentation
import SwiftUI

/// The ambiguous-tap chooser: every ride under one finger, as a sheet.
///
/// A tap that lands on several rides asks instead of choosing — see
/// `RailWorkspaceView.selectFromMap`, and `handleDeckRouteChoices` in the web app
/// before it. What it asked WITH was a `confirmationDialog`, and the format
/// cost the question two things:
///
///   - **A dialog button is one line.** The web app's `uiChoose` gives each
///     candidate a label (date・number・type), a sublabel (origin →
///     destination) and the ride's own colour. A system action sheet renders
///     one line per button and drops the rest, so those were folded into a
///     single string and the type, the operator and the colour fell out of
///     it. The colour is the worst of the three to lose: it is the one field
///     on the list the reader can also see on the map, under the finger they
///     have just put down.
///   - **The dialog covers what it is about.** On iOS 26 it arrives as a
///     bubble anchored over the map — the same fault the station callout had,
///     and the reason `StationCardView` exists: a surface that hides the
///     thing it is asking about, at a size that cannot grow with the reader's
///     text size or scroll when six rides share a corridor.
///
/// So the ambiguous tap on a LINE is now answered the way the ambiguous tap
/// on a STATION already was: a bottom sheet, at the same stops, with the same
/// close button, leaving the map visible above it. Nothing about which rides
/// are offered or in what order has changed — that is `RideTapResolver`, and
/// it is unit-tested there.
///
/// The rows are the journeys list's own ``JourneySummaryRow``, which is what
/// makes the colour, the date, the service metadata and the endpoints come
/// back: the reader is picking between records, and this is what a record
/// looks like everywhere else in the app.
struct RideChooserView: View {
    @Environment(AppLocalization.self) private var localization
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closePanelSurface) private var closePanelSurface

    /// The rides under the tap, in `RideTapResolver`'s order — the nearest
    /// stroke first, and stable where two rides are coincident.
    var trains: [Train]
    /// Whether each row leads with its date.
    ///
    /// The same rule the folded dialog label used: scoped to one day, every
    /// candidate carries the same date and the badge is a prefix that says
    /// nothing about which of them is which.
    var showsDate: Bool
    var covered: Bool
    /// Each candidate supplies its own live geometry for the return flight.
    var onPick: (Train, TripRowMeasurements?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PopupMenuHeader(
                title: localization.text("ios.chooseOverlapTitle", fallback: "Overlapping lines")
            ) {
                #if targetEnvironment(macCatalyst)
                // Catalyst keeps the covered keyboard shortcut reachable.
                // Preserve the glyph's exact footprint without a second Esc target.
                if covered {
                    SheetIconLabel(systemImage: "xmark").accessibilityHidden(true)
                } else {
                    closeButton
                }
                #else
                closeButton
                #endif
            }
            List {
                ForEach(trains, id: \.id) { train in
                    row(train)
                }
            }
            // Rows draw their own cards; avoid a second grouped surface.
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .disabled(covered)
        .allowsHitTesting(!covered)
        .accessibilityHidden(covered)
        .modifier(ChooserPresentation())
    }

    private var closeButton: some View {
        SheetCloseButton(
            accessibilityLabel: Text(localization.text("ios.close", fallback: "Close")),
            action: { if let closePanelSurface { closePanelSurface() } else { dismiss() } })
            .accessibilityIdentifier("rideChooserClose")
    }

    private func row(_ train: Train) -> some View {
        TripSourceButton { source in
            onPick(train, source)
        } label: {
            JourneySummaryRow(
                train: train,
                // Nothing here is the selection yet — that is what the reader
                // is being asked. Marking the currently selected ride would
                // answer the question in the question.
                isSelected: false,
                showsDate: showsDate)
        }
        .accessibilityIdentifier("rideChooserRow-\(train.id)")
        .listRowSeparator(.visible, edges: .bottom)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: RailSpacing.screenInset, bottom: 0, trailing: RailSpacing.screenInset))
    }
}

/// Detents belong only to the standalone sheet. The resident panel owns its own stops.
private struct ChooserPresentation: ViewModifier {
    @Environment(\.popupHost) private var host

    func body(content: Content) -> some View {
        if host == .panel { content }
        else {
            NavigationStack { content.toolbar(.hidden, for: .navigationBar) }
                .railSheet(.half)
                .presentationContentInteraction(.resizes)
        }
    }
}
