import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// The region picker, a row of the Journey section when more than one
/// region is enabled.
struct EditorRegionRow: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel

    var body: some View {
        #if targetEnvironment(macCatalyst)
        Picker(selection: $model.region) {
            ForEach(Region.enabledOrdered, id: \.self) { region in
                Text(localization.text(region.localizationKey, fallback: region.fallbackName)).tag(region)
            }
        } label: {
            EditorSectionHeading(text("journey", fallback: "Journey"), "point.topleft.down.to.point.bottomright.curvepath")
        }
        .pickerStyle(.menu)
        .accessibilityLabel(text("region", fallback: "Region"))
        .accessibilityIdentifier("newTripRegion")
        #else
        NavigationLink {
            TripChoiceList(title: text("region", fallback: "Region"), values: Region.enabledOrdered,
                           selection: $model.region) { region in
                localization.text(region.localizationKey, fallback: region.fallbackName)
            }
        } label: {
            HStack {
                EditorSectionHeading(text("journey", fallback: "Journey"), "point.topleft.down.to.point.bottomright.curvepath")
                Spacer()
                Text(localization.text(model.region.localizationKey, fallback: model.region.fallbackName))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tint)
            }
            .frame(minHeight: RailSize.touch)
        }.railTraceTap("NavigationLink")
        .accessibilityLabel(text("region", fallback: "Region"))
        .accessibilityValue(localization.text(model.region.localizationKey, fallback: model.region.fallbackName))
        .accessibilityIdentifier("newTripRegion")
        #endif
    }
}

/// Region, From, the stops along the way, and To. Swap sits beside the two
/// ends instead of on a row of its own; stations near the reader are offered
/// under an empty From.
struct EditorStationsSection: View, JourneyEditorLabelling {
    @Environment(DisplaySettings.self) private var displaySettings: DisplaySettings?
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel
    var showsInsertions = true

    var body: some View {
        Section {
            if Region.enabledOrdered.count > 1 {
                EditorRegionRow(model: model)
            } else {
                EditorSectionHeading(text("journey", fallback: "Journey"), "tram")
            }
            if model.catalog == nil, !model.loadFailed {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
            endpoints
            if model.origin == nil, !model.nearbyStations.isEmpty {
                nearbyRow
            }
            if showsInsertions, model.origin != nil, model.destination != nil, model.timetableTrain == nil, !model.showsRecordRoute {
                if model.vias.count > 1 {
                    NavigationLink {
                        RailMenuList {
                            if model.stationFillMessage == "invalidOrder" {
                                Text(localization.text("ios.newTrip.invalidOrder"))
                            }
                            ForEach(model.vias) { via in
                                Text(stationTitle(via.station))
                            }
                            .onMove(perform: { [move = model.moveVias] indices, destination in RailTrace.mark("onMove"); move(indices, destination) })
                        }
                        .environment(\.editMode, .constant(.active))
                        .navigationTitle(localization.text("ios.newTrip.orderStations"))
                        .railInlineNavigation()
                    } label: {
                        Label(localization.text("ios.newTrip.orderStations"), systemImage: "arrow.up.arrow.down")
                    }.railTraceTap("NavigationLink")
                }
            }
        }
    }

    /// Resolve the boarding and alighting labels from the selected corridor
    /// without turning a displayed line into a new route constraint.
    private func endpointLine(departure: Bool) -> CatalogLine? {
        let selected = departure ? model.originLine : model.destinationLine
        guard showsInsertions else { return nil }
        guard let catalog = model.catalog,
              let station = departure ? model.origin : model.destination else { return selected }
        let id: String?
        if let corridor = model.selectedCorridor {
            id = departure ? corridor.choice.lineIDs.first : corridor.choice.lineIDs.last
        } else if !model.routeEdited || model.timetableTrain != nil {
            let sections = (model.timetableTrain ?? model.draft).routeSections ?? []
            let section = departure
                ? sections.first { $0.fromN02StationCode == station.key.sourceCode }
                : sections.last { $0.toN02StationCode == station.key.sourceCode }
            id = departure ? section?.lineIDs?.first : section?.lineIDs?.last
        } else {
            return selected
        }
        guard let id, catalog.memberships(stationKey: station.key).contains(where: { $0.lineID == id })
        else { return selected }
        return catalog.line(id: id, regionCode: model.region.code) ?? selected
    }

    @ViewBuilder private var recordedStationInsertion: some View {
        let stops = model.draft.stops
        let label = Label(localization.text("ios.newTrip.addStation"), systemImage: "plus.circle")
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
            .contentShape(.rect)
        Group {
            if stops.count == 2 {
                Button {
                    RailTrace.mark("Button")
                    model.stationEdit = .insert(1)
                } label: { label }
            } else {
                Menu {
                    ForEach(stops.indices.dropLast(), id: \.self) { index in
                        let from = stops[index]
                        let to = stops[index + 1]
                        let start = localization.stationName(from.name, code: from.n02StationCode, region: model.region)
                        let end = localization.stationName(to.name, code: to.n02StationCode, region: model.region)
                        Button("\(index + 1). \(start) → \(end)") {
                            RailTrace.mark("Button")
                            model.stationEdit = .insert(index + 1)
                        }
                    }
                } label: { label }
            }
        }
        .jtmBorderlessAction()
        .accessibilityIdentifier("rideEditorAddStation")
    }

    /// From and To one above the other, with Swap drawn between them at the
    /// trailing edge, so it always sits next to the two stations it swaps.
    private var endpoints: some View {
        VStack(spacing: 0) {
            stationButton(
                title: text("from", fallback: "From"),
                station: model.origin,
                recorded: model.recordedEndpoint(departure: true),
                line: endpointLine(departure: true),
                source: model.filledBy[.origin],
                identifier: "newTripOrigin") { model.picking = .origin }
            if showsInsertions, model.showsRecordRoute, model.draft.stops.count >= 2 {
                recordedStationInsertion
            } else if showsInsertions, model.origin != nil, model.destination != nil, !model.showsRecordRoute, model.timetableTrain == nil {
                InsertStationButton(model: model, after: 0, recorded: false)
            }
            // A map tap may have added a via before the route step opens.
            ForEach(Array(model.vias.enumerated()), id: \.element.id) { index, via in
                viaRow(via, index: index)
                if showsInsertions { InsertStationButton(model: model, after: index + 1, recorded: false) }
            }
            stationButton(
                title: text("to", fallback: "To"),
                station: model.destination,
                recorded: model.recordedEndpoint(departure: false),
                line: endpointLine(departure: false),
                source: model.filledBy[.destination],
                identifier: "newTripDestination") { model.picking = .destination }
        }
        // One Form row holds both stations, so one id serves both anchors.
        .id(EditorAnchor.origin.rawValue)
        // Room for Swap, so a long station name never runs under it.
        .padding(.trailing, RailSize.touch + 6)
        .overlay(alignment: .trailing) {
            Button(action: { [perform = model.swapStations] in RailTrace.mark("Button"); perform() }) {
                Image(systemName: "arrow.up.arrow.down")
                    .railGlyph(.control)
                    .frame(width: RailSize.compactControl, height: RailSize.compactControl)
                    .railMenuControlSurface(in: Circle(), isActive: true)
                    .railMinimumTouchTarget()
                    .contentShape(Rectangle())
            }
            .buttonStyle(RailPressStyle())
            .foregroundStyle(.tint)
            .accessibilityIdentifier("newTripSwap")
            .accessibilityLabel(text("swap", fallback: "Swap stations"))
            .disabled(model.origin == nil && model.destination == nil)
        }
    }

    /// Up to three stations near the reader's last known position.
    private var nearbyRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RailSpacing.s8) {
                Image(systemName: "location")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                ForEach(Array(model.nearbyStations.enumerated()), id: \.element.id) { index, nearby in
                    Button {
                        RailTrace.mark("Button")
                        model.assign(nearby.station, to: .origin, reduceMotion: true)
                    } label: {
                        Text(text("nearbyStation", fallback: "{station} · {distance} m",
                                  ["station": .string(stationTitle(nearby.station)),
                                   "distance": .string(String(Int(nearby.meters.rounded())))]))
                            .font(.footnote) // ui-token-ok: button label inside capsule style
                            .lineLimit(1)
                    }
                    .buttonStyle(.railSecondary)
                    .accessibilityIdentifier("newTripNearby-\(index)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .contentMargins(.bottom, 0, for: .scrollContent)
        .accessibilityLabel(text("nearby", fallback: "Stations near you"))
    }

    private func viaRow(_ via: TripDraftModel.ViaStop, index: Int) -> some View {
        HStack(spacing: RailSpacing.s12) {
            marker(.via)
            VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                Text(via.passengerCall ? localization.text("ios.newTrip.passengerVia") : text("viaTitle", fallback: "Via"))
                    .railText(.tertiary)
                Text(stationTitle(via.station))
                if showsInsertions, let subtitle = stationSubtitle(via.station, line: nil, includeCountryCode: displaySettings?.showStationCountryCode ?? false) {
                    Text(subtitle)
                        .railText(.tertiary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
            StationEditMenu(model: model, index: index + 1)
            Button {
                RailTrace.mark("Button")
                model.removeStation(at: index + 1)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.red) // status-color-ok: destructive remove glyph, not a message
            }
            .buttonStyle(RailPressStyle())
            .railMinimumTouchTarget()
            .accessibilityLabel(text("removeVia", fallback: "Remove stop"))
            .accessibilityIdentifier("newTripRemoveVia-\(index)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("newTripVia-\(index)")
    }

    /// Keep the connector aligned with the centre of each variable-height row.
    private func marker(_ field: TripDraftModel.StationField) -> some View {
        Color.clear
            .frame(width: 18)
            .overlay {
                GeometryReader { proxy in
                    let mid = proxy.size.height / 2
                    Path { path in
                        if field != .origin {
                            path.move(to: CGPoint(x: 9, y: 0))
                            path.addLine(to: CGPoint(x: 9, y: mid - 7))
                        }
                        if field != .destination {
                            path.move(to: CGPoint(x: 9, y: mid + 7))
                            path.addLine(to: CGPoint(x: 9, y: proxy.size.height))
                        }
                    }
                    .stroke(RailPalette.accent.opacity(0.65), lineWidth: 2)
                }
            }
            .overlay {
                if field == .destination {
                    RoundedRectangle(cornerRadius: 3).fill(.tint).frame(width: 14, height: 14)
                } else {
                    Circle().strokeBorder(.tint, lineWidth: field == .via ? 2 : 3)
                        .frame(width: 14, height: 14)
                }
            }
            .accessibilityHidden(true)
    }

    private func stationButton(
        title: String,
        station: CatalogStation?,
        recorded: Stop?,
        line: CatalogLine?,
        source: TripDraftModel.FillSource? = nil,
        identifier: String,
        choose: @escaping () -> Void
    ) -> some View {
        let savedTitle = station == nil ? recorded.map { stop in
            BracketedStationText.title(
                officialName: stop.name,
                localizedTitle: localization.stationName(stop.name, code: stop.n02StationCode, region: model.region),
                regionCode: model.region.code, localization: localization)
        } : nil
        return Button(action: { [perform = choose] in RailTrace.mark("Button"); perform() }) {
            HStack(spacing: RailSpacing.s12) {
                marker(identifier == "newTripOrigin" ? .origin : .destination)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: RailSpacing.s8) {
                        Text(title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        FillSourceBadge(source: source)
                    }
                    Text(savedTitle ?? stationTitle(station))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(station == nil && savedTitle == nil ? Color.primary.opacity(0.72) : Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if showsInsertions, let station, let subtitle = stationSubtitle(station, line: line, includeCountryCode: displaySettings?.showStationCountryCode ?? false) {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
        .disabled(model.catalog == nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(savedTitle.map { title + "，" + $0 } ?? stationAccessibility(title: title, station: station, line: line))
        .accessibilityIdentifier(identifier)
        .contextMenu {
            if let station {
                StationCopyShareMenuItems(copyText(for: station, line: line))
            }
        }
    }
}


/// Restrict the picker before searching so irrelevant rows cannot consume
/// the shared index's result budget. The planner remains the final authority.
private struct EndpointSearchScope: Sendable {
    var stations: [String: Set<String>]?
}

struct EndpointPicker: View {
    let model: TripDraftModel
    let field: TripDraftModel.StationField
    let focusesSearch: Bool
    @State private var scope: EndpointSearchScope?

    private var anchor: CatalogStation? { field == .origin ? model.destination : model.origin }
    private var line: String? { field == .origin ? model.destinationLine?.id : model.originLine?.id }

    var body: some View {
        Group {
            if let scope {
                StationPickerView(
                    regionCode: model.region.code,
                    reachableStations: scope.stations,
                    rideDate: model.dateChosen ? model.dayString(model.departure) : nil,
                    sourceCatalog: model.catalog,
                    companyFilter: model.companyName.isEmpty ? nil : model.companyName,
                    onSelectWithLine: { [generation = model.draftGeneration] station, line, stationID in
                        model.pick(station, line: line, stationID: stationID, for: field, generation: generation)
                    },
                    focusesSearchOnAppear: focusesSearch,
                    stationAllowed: { station in
                        if field != .via { return station.key != anchor?.key }
                        let waypoints = model.orderedWaypoints
                        return model.orderAllowed(Array(waypoints.dropLast()) + [station.key.sourceCode] +
                                                  Array(waypoints.suffix(1)))
                    },
                    preferredLineIDs: Set([line].compactMap { $0 }))
            } else {
                ProgressView()
            }
        }
        .task(id: model.routeIdentity) {
            let code = anchor?.key.sourceCode
            let highSpeed = model.typeChosen && model.serviceClass == "highSpeed"
            guard let package = model.package, code != nil || highSpeed else {
                scope = EndpointSearchScope()
                return
            }
            let date = model.dateChosen ? model.dayString(model.departure) : nil
            let backwards = field == .origin
            let selected = line
            let kind = model.typeChosen ? model.trainType : nil
            let service = model.resolvedTrainNumber
            let worker = Task.detached(priority: .userInitiated) {
                let context = try loadJourneyAdmissionContext(rideDate: date, package: package)
                return LocalJourneySearch.connectedStations(
                    package: package, anchor: code, lineID: selected, backwards: backwards,
                    trainType: kind, service: service, day: date, admission: context,
                    junctions: .bundled(region: package.country))
            }
            let stations = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            scope = EndpointSearchScope(stations: stations)
        }
    }
}
