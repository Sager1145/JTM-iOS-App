import RailCore
import RailPresentation
import SwiftUI

/// A scrolling row instead of a system-pinned section header, whose opaque
/// backdrop breaks the translucent map panel on Catalyst.
struct JourneyDayDivider: View {
    let date: String
    let count: Int
    @Environment(AppLocalization.self) private var localization

    var body: some View {
        HStack(spacing: RailSpacing.s12) {
            rule
            Text(verbatim: TripDateLabel.label(date, .full, language: localization.language))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                #if os(iOS) && !targetEnvironment(macCatalyst)
                .railNumberChange(date)
                #endif
                .fixedSize(horizontal: true, vertical: false)
            rule
        }
        .foregroundStyle(RailPalette.detail)
        .padding(.top, RailSpacing.s12)
        .padding(.bottom, RailSpacing.s4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(localization.journeyText("ios.journey.daySummary",
            ["journeys": .number(Double(count))], fallback: "{journeys} journeys"))
        .listRowInsets(EdgeInsets(top: 0, leading: RailSpacing.screenInset,
                                  bottom: 0, trailing: RailSpacing.screenInset))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var rule: some View {
        Rectangle().fill(RailPalette.accent.opacity(0.30)).frame(height: 1).accessibilityHidden(true)
    }
}

struct JourneyGroupsPanel: View {
    // The workspace owns this page so the map keeps the correct scope
    // while a trip card temporarily covers the panel.
    enum Page: Hashable {
        case library
        case naming
        case detail(String)
        case adding(String)

        var groupID: String? {
            switch self {
            case .library, .naming: nil
            case .detail(let id), .adding(let id): id
            }
        }
    }

    let itineraries: ItineraryStore
    @Binding var page: Page
    let didAdd: (JourneyGroup, Train) -> Void
    let openTrip: (Train, TripRowMeasurements?) -> Void
    let openStatistics: (JourneyGroup) -> Void
    let onDelete: (String) -> Void

    @Environment(AppLocalization.self) private var localization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var selectedID: String? { page.groupID }
    @State private var expandedGroup: String?
    @State private var expandedTrip: String?
    @State private var moving = false
    @State private var editingFilters = false
    private var adding: Bool {
        if case .adding = page { return true }
        return false
    }
    private var creating: Bool { page == .naming }
    @State private var confirming = false
    @State private var name = ""
    @State private var saving = false
    @State private var failed = false
    @FocusState private var focus: Bool
    @FocusState private var naming: Bool

    private var groups: [JourneyGroup] { itineraries.orderedJourneyGroups }
    private var selected: JourneyGroup? { groups.first { $0.id == selectedID } }
    private var scope: JourneyGroupVisibility { itineraries.groupVisibility }
    private func text(_ key: String) -> String { localization.text("ios.journeyGroup." + key) }

    var body: some View {
        VStack(spacing: 0) {
            if failed {
                RailStatusLabel(kind: .error, text: localization.countryText(
                    "ios.journey.saveFailedTitle", fallback: "Could not save this journey"))
            }
            ZStack(alignment: .top) {
                if let selected {
                    detail(selected)
                        .railLevel(.presentation)
                        .railPageArrival(RailMotion.page(forward: true, reduceMotion: reduceMotion))
                } else {
                    library.railLevel(.content).railPageArrival(RailMotion.disclosure(reduceMotion: reduceMotion))
                }
            }
            .clipped()
            .railViewportHits()
        }
        .disabled(saving)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .railAnimation(RailMotion.navigation, value: selectedID, reduceMotion: reduceMotion)
        .railAnimation(RailMotion.card, value: expandedGroup, reduceMotion: reduceMotion)
        .railAnimation(RailMotion.card, value: expandedTrip, reduceMotion: reduceMotion)
        .railAnimation(RailMotion.enter, value: moving, reduceMotion: reduceMotion)
        .sensoryFeedback(.selection, trigger: scope)
        .railAnimation(RailMotion.spring, value: adding, reduceMotion: reduceMotion)
        .railAnimation(RailMotion.replace, value: scope, reduceMotion: reduceMotion)
        .railAnimation(RailMotion.spring, value: creating, reduceMotion: reduceMotion)
        .railAnimation(RailMotion.replace, value: confirming, reduceMotion: reduceMotion)
    }

    private var libraryInsets: EdgeInsets {
        EdgeInsets(top: RailSpacing.s4, leading: RailSpacing.screenInset,
                   bottom: RailSpacing.s4, trailing: RailSpacing.screenInset)
    }

    private var library: some View {
        List {
            Group {
                if creating {
                    creationRow
                } else {
                    Button {
                        RailTrace.mark("Button")
                        // Let the List finish replacing the button before UIKit
                        // expands the resident sheet for the keyboard.
                        var transaction = Transaction()
                        transaction.addAnimationCompletion(criteria: .removed) {
                            guard page == .naming else { return }
                            naming = true
                        }
                        withTransaction(transaction) {
                            expandedGroup = nil
                            page = .naming
                        }
                    } label: {
                        Label(text("create"), systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.railPrimary(fillsWidth: true))
                    .accessibilityIdentifier("groupCreate")
                }
                if !creating && scope.active {
                    Button { RailTrace.mark("Button"); itineraries.groupVisibility = .init() } label: {
                        Label(text("showAll"), systemImage: "eye")
                    }
                    .accessibilityIdentifier("groupShowAll")
                }
            }
            .listRowInsets(libraryInsets)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if groups.isEmpty {
                Text(text("empty")).foregroundStyle(RailPalette.detail)
                    .listRowInsets(libraryInsets)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            ForEach(creating ? [] : groups) { group in
                VStack(spacing: 0) {
                    HStack(spacing: RailSpacing.s8) {
                        Button { RailTrace.mark("Button"); select(group.id) } label: {
                            HStack(spacing: RailSpacing.s12) {
                                Image(systemName: scope.solo == group.id ? "folder.fill" : "folder")
                                    .foregroundStyle(RailPalette.accent)
                                Text(group.name).font(.headline)
                                Spacer(minLength: 0)
                                Text((itineraries.groupCounts[group.id] ?? 0).formatted())
                                    .monospacedDigit().foregroundStyle(RailPalette.detail)
                                    .railNumberChange(itineraries.groupCounts[group.id])
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(RailPalette.detail)
                            }
                            .frame(minHeight: RailSize.touch)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RailRowPressStyle())
                        .accessibilityIdentifier("groupOpen-" + group.id)
                        eye(group)
                        groupMore(group)
                    }
                    if expandedGroup == group.id { options(group, stats: true) }
                }
                .listRowInsets(libraryInsets)
                .listRowBackground(Color.clear)
            }
            if !creating && !groups.isEmpty {
                Text(text("shared")).font(.footnote).foregroundStyle(RailPalette.detail)
                    .listRowInsets(libraryInsets)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder private var creationRow: some View {
        let clean = JourneyGroup.normalizedName(name)
        let duplicate = groups.contains { $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame }
        HStack {
            TextField(text("name"), text: ($name).railTraced("TextField"))
                .textFieldStyle(.plain)
                .focused($naming)
                .padding(.horizontal, RailSpacing.s12)
                .frame(minHeight: RailSize.compactControl)
                .background(RailPalette.control,
                            in: RoundedRectangle(cornerRadius: RailRadius.control, style: .continuous))
                .frame(minHeight: RailSize.touch)
                .onChange(of: name) { _, input in name = String(input.prefix(JourneyGroup.maxNameLength)) }
                .onSubmit {
                    RailTrace.mark("onSubmit")
                    naming = false
                    if !duplicate && !clean.isEmpty { create() }
                }
                .accessibilityIdentifier("groupNewName")
            Button(text("createShort")) { RailTrace.mark("Button"); create() }
                .buttonStyle(.railPrimary)
                .disabled(clean.isEmpty || duplicate)
                .saturation(clean.isEmpty || duplicate ? 0 : 1)
                .accessibilityIdentifier("groupNewSave")
            SheetCloseButton(accessibilityLabel: Text(localization.text("ios.cancel", fallback: "Cancel"))) {
                naming = false
                name = ""
                page = .library
            }
            .accessibilityIdentifier("groupCreateCancel")
        }
        .frame(minHeight: RailSize.touch)
        if duplicate { Text(text("duplicate")).font(.footnote).foregroundStyle(RailPalette.detail) }
    }

    private func create() {
        guard let group = itineraries.createGroup(named: name) else { failed = true; return }
        name = ""
        select(group.id, addingTrips: true)
    }

    private func select(_ id: String?, addingTrips: Bool = false) {
        editingFilters = false
        focus = false
        expandedGroup = nil
        expandedTrip = nil
        moving = false
        if let id { page = addingTrips ? .adding(id) : .detail(id) }
        else { page = .library }
        confirming = false
        failed = false
    }

    private func eye(_ group: JourneyGroup) -> some View {
        let visible = scope.shows(group.id)
        return Button {
            RailTrace.mark("Button")
            itineraries.groupVisibility.toggle(group.id, all: groups)
        } label: {
            Image(systemName: visible ? "eye" : "eye.slash")
                .foregroundStyle(visible ? RailPalette.accent : Color.secondary)
                #if os(iOS) && !targetEnvironment(macCatalyst)
                .symbolEffect(.bounce, value: reduceMotion ? false : visible)
                #endif
                .railSymbolChange()
                .frame(width: RailSize.touch, height: RailSize.touch).contentShape(Rectangle())
        }
        .buttonStyle(RailPressStyle())
        .accessibilityLabel(visibilityText(visible) + " " + group.name)
        .accessibilityIdentifier("groupVisibility-" + group.id)
    }

    private func visibilityText(_ visible: Bool) -> String {
        visible ? localization.journeyText("ios.journey.hideFromMap", fallback: "Hide from map")
            : localization.text("ios.showOnMap", fallback: "Show on map")
    }

    private func groupMore(_ group: JourneyGroup) -> some View {
        Button {
            RailTrace.mark("Button")
            expandedGroup = expandedGroup == group.id ? nil : group.id
            confirming = false
        } label: {
            SheetIconLabel(systemImage: expandedGroup == group.id ? "chevron.up" : "ellipsis")
                .railSymbolChange()
        }
        .buttonStyle(RailPressStyle())
        .accessibilityLabel(text("more") + " " + group.name)
        .accessibilityIdentifier("groupMore-" + group.id)
    }

    private func options(_ group: JourneyGroup, stats: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                RailTrace.mark("Button")
                itineraries.groupVisibility.isolate(group.id)
            } label: {
                Label(text(scope.solo == group.id ? "restore" : "solo"),
                      systemImage: scope.solo == group.id ? "arrow.uturn.backward" : "scope")
                    .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("groupSolo-" + group.id)
            if stats {
                Button { RailTrace.mark("Button"); openStatistics(group) } label: {
                    Label(text("stats"), systemImage: "chart.bar")
                        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .disabled(itineraries.groupCounts[group.id] == nil)
            }
            Button(role: .destructive) {
                RailTrace.mark("Button")
                if selectedID == nil { select(group.id) }
                expandedGroup = nil
                confirming = true
            } label: {
                Label(text("delete"), systemImage: "trash").foregroundStyle(.red)
                    .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("groupDelete-" + group.id)
        }
        .font(.subheadline).foregroundStyle(RailPalette.accent)
        .buttonStyle(RailRowPressStyle())
        .padding(.leading, RailSpacing.s12)
        .transition(RailMotion.anchoredTransition(reduceMotion: reduceMotion, anchor: .topTrailing))
    }

    private func detail(_ group: JourneyGroup) -> some View {
        return VStack(spacing: 0) {
            HStack(spacing: RailSpacing.s8) {
                Button {
                    RailTrace.mark("Button")
                    if editingFilters { editingFilters = false }
                    else { select(nil) }
                } label: {
                    SheetIconLabel(systemImage: "chevron.backward")
                }
                .accessibilityLabel(text("back")).accessibilityIdentifier("groupBack")
                Text(group.name).font(.headline)
                Spacer(minLength: 0)
                if adding || editingFilters {
                    Text((itineraries.groupCounts[group.id] ?? 0).formatted())
                        .monospacedDigit().foregroundStyle(RailPalette.detail)
                        .railNumberChange(itineraries.groupCounts[group.id])
                        .accessibilityIdentifier("groupMemberCount")
                } else {
                    eye(group)
                    groupMore(group)
                }
            }
            .buttonStyle(RailPressStyle())
            .padding(.horizontal, RailSpacing.s8)
            if expandedGroup == group.id {
                options(group, stats: false).padding(.horizontal, RailSpacing.s12)
            }
            if confirming {
                VStack(alignment: .leading, spacing: RailSpacing.s8) {
                    Text(text("confirm")).font(.subheadline)
                    HStack {
                        Button(localization.text("ios.cancel", fallback: "Cancel")) { RailTrace.mark("Button"); confirming = false }
                        Spacer()
                        Button(text("delete"), role: .destructive) { RailTrace.mark("Button"); change(group, deleting: true) }
                            .accessibilityIdentifier("groupDeleteConfirm")
                    }.buttonStyle(.railTertiary).frame(minHeight: RailSize.touch)
                }
                .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                .transition(RailMotion.disclosure(reduceMotion: reduceMotion))
            } else if !editingFilters {
                HStack {
                    Button {
                        RailTrace.mark("Button")
                        select(group.id, addingTrips: !adding)
                    } label: {
                        Label(adding ? localization.text("ios.done", fallback: "Done") : text("add"),
                              systemImage: adding ? "checkmark" : "plus")
                    }
                    .accessibilityIdentifier("groupAddTrips")
                    Spacer()
                    Button { RailTrace.mark("Button"); openStatistics(group) } label: {
                        Label(text("stats"), systemImage: "chart.bar")
                    }
                    .disabled(itineraries.groupCounts[group.id] == nil)
                    .accessibilityIdentifier("groupStatistics")
                }
                .buttonStyle(.railSecondary)
                .font(.subheadline.weight(.medium))
                .frame(minHeight: RailSize.touch)
                .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                if adding {
                    Text(text("previewHint"))
                        .font(.footnote).foregroundStyle(RailPalette.detail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                        .padding(.bottom, RailSpacing.s4)
                        .transition(RailMotion.disclosure(reduceMotion: reduceMotion))
                }
            }
            JourneyGroupTripPicker(
                trains: itineraries.store?.trains ?? [], groupID: adding ? nil : group.id,
                editing: $editingFilters, searchFocus: $focus
            ) { trips, filtered in
                tripList(trips, group: group, filtered: filtered)
            }
            .id(page)
        }
    }

    @ViewBuilder private func tripList(_ trips: [Train], group: JourneyGroup, filtered: Bool) -> some View {
        if trips.isEmpty {
            Text(text(filtered ? "noMatches" : "noTrips"))
                .foregroundStyle(RailPalette.detail).padding()
            Spacer()
        } else {
            List(trips, id: \.id) { trip in
                tripRow(trip, group: group)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: RailSpacing.screenInset,
                                              bottom: 0, trailing: RailSpacing.screenInset))
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var more: some View {
        SheetIconLabel(systemImage: "ellipsis")
    }

    private func tripRow(_ trip: Train, group: JourneyGroup) -> some View {
        let member = trip.belongs(to: group.id)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                if adding {
                    Button {
                        RailTrace.mark("Button")
                        change(group, train: trip)
                    } label: {
                        Image(systemName: member ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(member ? RailPalette.accent : Color.secondary)
                            .railSymbolChange()
                            .railAnimation(RailMotion.selection, value: member, reduceMotion: reduceMotion)
                            .frame(width: RailSize.touch, height: RailSize.touch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(RailPressStyle())
                    .accessibilityIdentifier("groupToggle-" + trip.id)
                    .accessibilityLabel(text(member ? "remove" : "addTrip") + " · " + trip.origin + " → " + trip.destination)
                    .accessibilityAddTraits(member ? .isSelected : [])
                }
                TripSourceButton { source in
                    openTrip(trip, source)
                    focus = false
                } label: {
                    JourneySummaryRow(train: trip, isSelected: false, showsDate: true,
                                      previewsGroup: adding)
                }
                .accessibilityIdentifier("groupTrip-" + trip.id)
                if !adding {
                    Button {
                        RailTrace.mark("Button")
                        expandedTrip = expandedTrip == trip.id ? nil : trip.id
                        moving = false
                    } label: { more }
                    .buttonStyle(RailPressStyle())
                    .accessibilityLabel(text("more"))
                    .accessibilityIdentifier("groupTripActions-" + trip.id)
                }
            }
            if !adding && expandedTrip == trip.id {
                tripActions(trip, group: group)
            }
        }
    }

    private func tripActions(_ trip: Train, group: JourneyGroup) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                RailTrace.mark("Button")
                _ = itineraries.toggleVisibility(trip.id)
            } label: {
                Label(visibilityText(trip.visible != false), systemImage: trip.visible == false ? "eye" : "eye.slash")
                    .frame(minHeight: RailSize.touch)
            }
            .accessibilityIdentifier("groupTripVisibility")
            if groups.count > 1 {
                Button { RailTrace.mark("Button"); moving.toggle() } label: {
                    Label(text("move"), systemImage: "folder")
                        .frame(minHeight: RailSize.touch)
                }
                .accessibilityIdentifier("groupTripMove")
                if moving {
                    ForEach(groups.filter { $0.id != group.id }) { other in
                        Button { RailTrace.mark("Button"); change(group, train: trip, moveTo: other) } label: {
                            Label(other.name, systemImage: "arrow.turn.down.right")
                                .frame(minHeight: RailSize.touch)
                        }
                        .accessibilityIdentifier("groupTripTarget-" + other.id)
                    }
                    .padding(.leading, RailSpacing.s12)
                }
            }
            Button { RailTrace.mark("Button"); change(group, train: trip) } label: {
                Label(text("remove"), systemImage: "minus.circle").frame(minHeight: RailSize.touch)
            }
            .accessibilityIdentifier("groupTripRemove")
        }
        .padding(.leading, RailSpacing.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.subheadline).foregroundStyle(RailPalette.accent)
        .buttonStyle(RailRowPressStyle())
        .transition(RailMotion.anchoredTransition(reduceMotion: reduceMotion, anchor: .topTrailing))
    }

    private func change(_ group: JourneyGroup, train: Train? = nil, moveTo: JourneyGroup? = nil,
                        deleting: Bool = false) {
        guard !saving else { return }
        failed = false
        saving = true
        Task { @MainActor in
            defer { saving = false }
            guard await itineraries.changeGroup(group, trainID: train?.id, moveTo: moveTo, deleting: deleting)
            else { failed = true; return }
            expandedTrip = nil
            if let train, !train.belongs(to: group.id), adding {
                didAdd(group, train)
            }
            if deleting {
                onDelete(group.id)
                select(nil)
            }
        }
    }
}
