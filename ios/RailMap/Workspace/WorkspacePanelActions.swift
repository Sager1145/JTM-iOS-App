import RailPresentation
import SwiftUI

/// Header controls render resolved actions and caller-supplied scope menus.
/// This view neither owns a store nor decides which journey action is primary.
struct WorkspacePanelActions<ScopeFilter: View, Share: View,
                             DestinationMenu: View>: View {
    let tab: PrimaryTab
    /// Trips expose groups separately from the date and region filter.
    @ViewBuilder var scopeFilter: () -> ScopeFilter
    /// The tab's one Share entry; both open the same composer.
    @ViewBuilder var share: () -> Share
    @ViewBuilder var destinationMenu: () -> DestinationMenu
    @Environment(AppLocalization.self) private var localization

    var body: some View {
        // Every destination has the same shape — its own action,
        // then Share, then the one scope filter, then the gear. Adding a trip
        // is the tab bar's Add trip button, not a header action.
        // Upcoming and Stats: share filter ⚙︎.
        share()
        scopeFilter()
        Menu(content: destinationMenu) {
            SheetIconLabel(systemImage: "gearshape")
        }
        .accessibilityLabel(Text(localization.text(
            "nav.utilities", fallback: "Data and settings")))
        .accessibilityIdentifier("utilityMenuButton")
    }
}
