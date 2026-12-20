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
        share()
        scopeFilter()
        Menu(content: destinationMenu) {
            SheetIconLabel(systemImage: "gearshape")
        }.railTraceTap("Menu")
        .accessibilityLabel(Text(localization.text(
            "nav.utilities", fallback: "Data and settings")))
        .accessibilityIdentifier("utilityMenuButton")
    }
}

/// The app-wide destinations at the end of every workspace utility menu.
/// Scope and data-source items remain with the calling destination; these two
/// always appear last in the same order.
struct WorkspaceUtilityMenuItems: View {
    @Environment(AppLocalization.self) private var localization

    let onOpenData: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        Button(action: { [perform = onOpenData] in RailTrace.mark("Button"); perform() }) { label(for: .data) }
            .accessibilityIdentifier("utilityDataButton")
        Button(action: { [perform = onOpenSettings] in RailTrace.mark("Button"); perform() }) { label(for: .settings) }
            .accessibilityIdentifier("utilitySettingsButton")
    }

    private func label(for destination: UtilityDestination) -> some View {
        Label(
            localization.text(
                destination.localizationKey, fallback: destination.fallbackName),
            systemImage: destination.systemImage)
    }
}
