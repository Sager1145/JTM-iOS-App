import RailCore
import RailPresentation
import SwiftUI

/// The map, the ticket, and the three reports use the same workspace scope.
struct PassportWorkspaceView: View {
    @Environment(AppLocalization.self) private var localization

    @Bindable var itineraries: ItineraryStore
    @Bindable var statistics: MileageStatisticsStore
    /// `nil` is 全部 — see `StatisticsView.region`.
    @Binding var region: Region?
    /// The selected Japanese area, when Passport is narrower than Japan.
    var area: StatisticsArea?
    /// The workspace's shared memoisation cache — see ``WorkspaceDerived`` —
    /// threaded through so ``StatisticsDashboardContent`` can cache its own
    /// region-scoped slice the same way rather than rebuilding a whole
    /// `ItineraryStore.Loaded` on every body evaluation.
    var derived: WorkspaceDerived
    var selectGroup: (String?) -> Void
    var openJourney: (Train, TripRowMeasurements?) -> Void
    /// A12: the unconfirmed-trips note's "Show trips" action. `nil` hides the
    /// button until `RailWorkspaceView` supplies it.
    var showUnconfirmed: (() -> Void)?

    var body: some View {
        let membership = statistics.areaMemberIDs(area)
        ScrollView {
            StatisticsDashboardContent(
                years: availableYears(memberIDs: membership),
                itineraries: itineraries,
                statistics: statistics,
                region: $region,
                memberIDs: membership,
                scopeName: area.map {
                    localization.text($0.localizationKey, fallback: $0.fallbackName)
                },
                derived: derived,
                selectGroup: selectGroup,
                openJourney: openJourney,
                showUnconfirmed: showUnconfirmed)
            .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
            .padding(.top, WorkspaceMenuMetrics.contentTopInset)
            // The shared menu viewport provides the tab bar's safe-area inset.
            .padding(.bottom, RailSpacing.s8)
        }
        .onChange(of: availableJourneyGroups.map(\.id), initial: true) { _, groupIDs in
            guard let selectedID = statistics.selectedJourneyGroupID,
                  !groupIDs.contains(selectedID) else { return }
            selectGroup(nil)
        }
        // No navigation title and no toolbar: §9.5.6 put both in the bottom
        // chrome's own header, which is the same row on every destination.
        // A NavigationStack in here would have added a second one.
    }

    private var availableJourneyGroups: [JourneyGroup] {
        itineraries.orderedJourneyGroups
    }

    @Environment(TripHideFilter.self) private var tripHide: TripHideFilter?

    /// The visible trips: the store minus hidden regions and months — the
    /// same array the workspace's statistics scope uses, so the one-slot
    /// memos below are not thrashed by two identities.
    private var visibleTrains: [Train] {
        guard let loaded = itineraries.loaded else { return [] }
        return tripHide?.scoped(loaded).trains ?? loaded.trains
    }

    private func availableYears(memberIDs: Set<String>?) -> [Int] {
        let trains = visibleTrains
        return derived.availableYears(
            trains: trains, regionCode: region?.code,
            groupID: statistics.selectedJourneyGroupID, memberIDs: memberIDs,
            currentYear: RecordDate.todayParts(in: .forRegionCode(region?.code)).year,
            selectedYear: statistics.selectedYear)
    }
}
