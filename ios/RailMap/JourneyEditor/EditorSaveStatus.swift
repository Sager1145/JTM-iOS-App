import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// The one thing a disabled Save is waiting for. `TripDraftModel.canSave` is
/// true exactly when `saveBlocker` is nil; the checks follow the same order.
enum EditorSaveBlocker: Equatable {
    case dateRequired, departureRequired, arrivalRequired, typeRequired, serviceRequired, mismatch, checking
    case invalidOrder
    case repairing
    case regionConflict
    case invalidFare
    case groupName
    case timetableStops
    case times
    case noRoute
    case chooseOrigin
    case chooseDestination
    case findingRoute
    case chooseRoute, refineRoute, hsrBreak

    var key: String {
        switch self {
        case .dateRequired: "ios.newTrip.dateRequired"
        case .departureRequired: "ios.newTrip.departureRequired"
        case .arrivalRequired: "ios.newTrip.arrivalRequired"
        case .typeRequired: "ios.newTrip.typeRequired"
        case .serviceRequired: "ios.newTrip.serviceRequired"
        case .mismatch: "ios.newTrip.mismatch"
        case .checking: "ios.newTrip.checking"
        case .invalidOrder: "ios.newTrip.invalidOrder"
        case .repairing: "ios.newTrip.blocker.repairing"
        case .regionConflict: "ios.newTrip.blocker.regionConflict"
        case .invalidFare: "ios.newTrip.blocker.invalidFare"
        case .groupName: "ios.newTrip.blocker.groupName"
        case .timetableStops: "ios.newTrip.blocker.timetableStops"
        case .times: "ios.newTrip.blocker.times"
        case .noRoute: "ios.newTrip.blocker.noRoute"
        case .chooseOrigin: "ios.newTrip.blocker.chooseOrigin"
        case .chooseDestination: "ios.newTrip.blocker.chooseDestination"
        case .findingRoute: "ios.newTrip.blocker.findingRoute"
        case .hsrBreak: "ios.newTrip.hsrBreak"
        case .refineRoute: "ios.newTrip.refineRoute"
        case .chooseRoute: "ios.newTrip.blocker.chooseRoute"
        }
    }

    var anchor: EditorAnchor {
        switch self {
        case .invalidOrder, .refineRoute, .hsrBreak: .origin
        case .chooseOrigin, .regionConflict, .chooseDestination: .origin
        case .dateRequired, .departureRequired, .arrivalRequired, .times: .time
        case .typeRequired, .serviceRequired, .mismatch, .checking: .service
        case .invalidFare: .ticket
        case .groupName: .details
        case .repairing, .timetableStops, .noRoute, .findingRoute, .chooseRoute: .route
        }
    }
}

/// Where the status row scrolls the form to.
enum EditorAnchor: String, Hashable {
    case fill = "newTripAnchorFill"
    case vehicle = "newTripAnchorVehicle"
    case ticket = "newTripAnchorTicket"
    case status = "newTripAnchorStatus"
    case origin = "newTripAnchorOrigin"
    case time = "newTripAnchorTime"
    case service = "newTripAnchorService"
    case route = "newTripAnchorRoute"
    case stops = "newTripAnchorStops"
    case details = "newTripAnchorDetails"

    init(field: RideDraftIssue.Field) {
        switch field {
        case .origin, .destination: self = .origin
        case .date: self = .time
        case .number: self = .service
        case .stops, .stop: self = .stops
        case .routeSection, .routePolicy: self = .route
        case .id, .color, .record: self = .details
        }
    }
}

extension TripDraftModel {
    var requiredInput: EditorSaveBlocker? {
        guard isNewTrip else { return nil }
        if origin == nil { return .chooseOrigin }
        if destination == nil { return .chooseDestination }
        if !dateChosen || pendingTimeInput.contains(.date) { return .dateRequired }
        if !scheduledIsSet(isDeparture: true) || pendingTimeInput.contains(.departure) { return .departureRequired }
        if !scheduledIsSet(isDeparture: false) || !pendingTimeInput.isDisjoint(with: [.arrivalDate, .arrival]) {
            return .arrivalRequired
        }
        if !timesAllowSave { return .times }
        if !typeChosen { return .typeRequired }
        if requiresService && serviceText.isEmpty { return .serviceRequired }
        return nil
    }

    /// One gate for the toolbar, keyboard shortcut and persistence.
    var saveBlocker: EditorSaveBlocker? {
        if invalidFareText != nil { return .invalidFare }
        if draft.journeyGroups.contains(where: { $0.name.isEmpty }) { return .groupName }
        if repair.isRunning { return .repairing }
        if !regionConflicts.isEmpty { return .regionConflict }
        if invalidNewOrder { return .invalidOrder }
        if let requiredInput { return requiredInput }
        if needsServiceCheck, serviceGuidance.key != guidanceKey { return .checking }
        if mismatchMessage != nil && acknowledgedMismatch != mismatchIdentity { return .mismatch }
        if let timetableTrain {
            if timetableTrain.stops.count < 2 { return .timetableStops }
            return timesAllowSave ? nil : .times
        }
        if !routeEdited {
            if !hasRecordRoute || draft.stops.count < 2 { return .noRoute }
            if origin == nil && recordedEndpoint(departure: true) == nil { return .chooseOrigin }
            if destination == nil && recordedEndpoint(departure: false) == nil { return .chooseDestination }
            return timesAllowSave ? nil : .times
        }
        if origin == nil { return .chooseOrigin }
        if destination == nil { return .chooseDestination }
        if !timesAllowSave { return .times }
        if plannedIdentity != routeIdentity || searching { return .findingRoute }
        if outcome?.needsMoreStops == true { return .refineRoute }
        if selectedCorridor == nil, !historicalSaveAllowed {
            if outcome != nil && pendingSections.isEmpty {
                return region == .jp && serviceClass == "highSpeed" ? .hsrBreak : .noRoute
            }
            return .chooseRoute
        }
        return nil
    }
}

/// The status row under the navigation bar: the errors of a save that ran,
/// or, while Save is disabled, the one thing that is missing. Tapping it
/// scrolls the form to the field.
struct EditorSaveStatusRow: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    let model: TripDraftModel
    let scrollTo: (EditorAnchor) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsSections = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let anchor {
                    Button { RailTrace.mark("Button"); jump(anchor) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            if !model.saveIssues.isEmpty {
                                ForEach(model.saveIssues) { issue in
                                    RailStatusLabel(kind: .error, text: localization.text(for: issue))
                                }
                            } else if model.autofillFailed {
                                RailStatusLabel(kind: .error, text: text(
                                    "autofillFailed", fallback: "This route could not be applied."))
                            } else if let blocker = model.saveBlocker {
                                Label(localization.text(blocker.key), systemImage: "arrow.down.circle")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                    .accessibilityIdentifier("newTripSaveStatus")
                } else {
                    Label(text("ready", fallback: "Ready to save"), systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("newTripReady")
                }
                Button { RailTrace.mark("Button"); showsSections.toggle() } label: {
                    SheetIconLabel(systemImage: showsSections ? "chevron.up" : "list.bullet")
                        .railSymbolChange()
                }
                .buttonStyle(RailPressStyle())
                .accessibilityLabel(text("jumpTo", fallback: "Jump to section"))
                .accessibilityIdentifier("newTripJump")
            }
            .padding(.horizontal, 16)
            if showsSections {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        link(.fill, "fillDetails", "Fill in trip details")
                        link(.origin, "journey", "Journey")
                        link(.time, "schedule", "Schedule")
                        link(.service, "service", "Service")
                        if model.timetableTrain != nil || model.hasRecordRoute || (model.origin != nil && model.destination != nil) {
                            link(.route, "route", "Route")
                        }
                        if model.showsRecordRoute && !model.draft.stops.isEmpty {
                            Button(localization.text("sec.stops")) { RailTrace.mark("Button"); jump(.stops) }
                                .buttonStyle(.railSecondary)
                        }
                        link(.status, "rideSettings", "Trip settings")
                        link(.vehicle, "vehicle", "Train and car")
                        link(.ticket, "ticket", "Ticket")
                        link(.details, "moreDetails", "More details")
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
                .padding(.bottom, RailSpacing.rowVertical)
                .transition(RailMotion.disclosure(reduceMotion: reduceMotion))
            }
        }
        .railAnimation(RailMotion.enter, value: showsSections, reduceMotion: reduceMotion)
    }

    private func link(_ anchor: EditorAnchor, _ key: String, _ fallback: String) -> some View {
        Button(text(key, fallback: fallback)) { RailTrace.mark("Button"); jump(anchor) }
            .buttonStyle(.railSecondary)
            .accessibilityIdentifier(anchor.rawValue + "Jump")
    }

    private func jump(_ anchor: EditorAnchor) {
        showsSections = false
        scrollTo(anchor)
    }

    private var anchor: EditorAnchor? {
        if let issue = model.saveIssues.first { return EditorAnchor(field: issue.field) }
        if model.autofillFailed { return .route }
        return model.saveBlocker?.anchor
    }
}
