import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// What was ridden: the series, the set and its cars, the car ridden, the
/// livery and the two platforms that matter most. A timetable's published
/// formation and a ticket's car fill these; other stops' platforms are on
/// their rows.
struct EditorVehicleSection: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel
    let suggestions: [TripDraftModel.Field: String]

    var body: some View {
        let missing = model.missingDetails
        Section {
            Button { RailTrace.mark("Button"); model.showsVehiclePicker = true } label: {
                EditorCompactRow(title: localization.text("ios.editor.vehicleType"),
                                 source: model.filledBy[.vehicleType]) {
                    Text(model.draft.vehicleType.flatMap { $0.isEmpty ? nil : $0 }
                         ?? text("vehicleAdd", fallback: "Add"))
                        .foregroundStyle(missing.vehicleType ? RailPalette.accent : Color.primary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
            .accessibilityIdentifier("newTripVehicleType")
            .id(EditorAnchor.vehicle.rawValue)
            if model.draft.vehicleType?.isEmpty ?? true, let suggested = suggestions[.vehicleType] {
                EditorSuggestionChip(value: suggested, identifier: "newTripSuggestVehicle") {
                    model.optionalText(.vehicleType, \.vehicleType).wrappedValue = suggested
                }
            }
            HStack(spacing: RailSpacing.s12) {
                compactNumber(text("setNumber", fallback: "Set"), field: .setNumber,
                              binding: model.stockText(.setNumber, \.setNumber), keyboard: .asciiCapable,
                              identifier: "newTripSetNumber")
                Divider()
                compactNumber(text("carCount", fallback: "Cars"), field: .carCount,
                              binding: model.stockNumber(.carCount, \.carCount), keyboard: .numberPad,
                              identifier: "newTripCarCount")
                Divider()
                compactNumber(text("riddenCar", fallback: "Car ridden"), field: .riddenCar,
                              binding: model.stockNumber(.riddenCar, \.riddenCar), keyboard: .numberPad,
                              identifier: "newTripRiddenCar")
            }
            if model.draft.rollingStock?.setNumber == nil, let suggested = suggestions[.setNumber] {
                EditorSuggestionChip(value: suggested, identifier: "newTripSuggestSet") {
                    model.stockText(.setNumber, \.setNumber).wrappedValue = suggested
                }
            }
            NavigationLink {
                EditorCarNumbersView(model: model)
            } label: {
                EditorCompactRow(title: text("carNumbers", fallback: "Car numbers"),
                                 source: model.filledBy[.carNumbers]) {
                    Text(carNumbersSummary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }.railTraceTap("NavigationLink")
            .accessibilityIdentifier("newTripCarNumbers")
            EditorCompactRow(title: text("livery", fallback: "Livery"), source: model.filledBy[.livery]) {
                EditorInlineTextField(title: text("livery", fallback: "Livery"),
                                      text: model.stockText(.livery, \.livery))
                    .accessibilityIdentifier("newTripLivery")
            }
            if model.draft.rollingStock?.livery == nil, let suggested = suggestions[.livery] {
                EditorSuggestionChip(value: suggested, identifier: "newTripSuggestLivery") {
                    model.stockText(.livery, \.livery).wrappedValue = suggested
                }
            }
            HStack {
                Text(text("platforms", fallback: "Platforms"))
                Spacer()
                Text(text("departureShort", fallback: "Dep.")).railText(.tertiary)
                PlatformEntryBadge(platform: model.departurePlatform, identifier: "newTripDeparturePlatform")
                Text(text("arrivalShort", fallback: "Arr.")).railText(.tertiary)
                PlatformEntryBadge(platform: model.arrivalPlatform, identifier: "newTripArrivalPlatform")
            }
            if !missing.isEmpty {
                Label(missingText(missing), systemImage: "square.and.pencil")
                    .railText(.secondary)
                    .accessibilityIdentifier("newTripNeedsDetails")
            }
        } header: {
            EditorSectionHeading(text("vehicle", fallback: "Train and car"), "tram.fill")
        }
    }

    /// A short stacked field for the set/cars/car row: caption above value.
    private func compactNumber(
        _ title: String, field: TripDraftModel.Field, binding: Binding<String>,
        keyboard: UIKeyboardType, identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
            HStack(spacing: RailSpacing.s4) {
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(2)
                if model.filledBy[field] != nil {
                    Image(systemName: model.filledBy[field]?.symbol ?? "")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                        .accessibilityLabel(localization.text(
                            "ios.newTrip.fillSource.\(model.filledBy[field]?.rawValue ?? "")", fallback: ""))
                }
            }
            TextField(title, text: (binding).railTraced("TextField"))
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
    }

    private var carNumbersSummary: String {
        let numbers = (model.draft.rollingStock?.cars ?? []).compactMap(\.number)
        if numbers.isEmpty { return text("vehicleAdd", fallback: "Add") }
        return numbers.count == 1 ? numbers[0] : "\(numbers[0]) … \(numbers[numbers.count - 1])"
    }
}

/// One number per car of the set, in order. The rows follow Cars; a car
/// without a number is not stored.
struct EditorCarNumbersView: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel

    var body: some View {
        RailMenuForm {
            Section {
                ForEach(model.carSequences, id: \.self) { sequence in
                    EditorCompactRow(title: text("carRow", fallback: "Car {n}", ["n": .string(String(sequence))])) {
                        EditorInlineTextField(title: text("carNumber", fallback: "Number"),
                                              text: model.carNumber(sequence), keyboard: .asciiCapable)
                            .accessibilityIdentifier("newTripCarNumber-\(sequence)")
                    }
                }
            } footer: {
                Text(text("carNumbersNote", fallback: "Set Cars first to list every car of the set."))
            }
        }
        .navigationTitle(text("carNumbers", fallback: "Car numbers"))
        .railInlineNavigation()
    }
}

/// Seat, class, fare and kind, from the ticket or typed.
struct EditorTicketSection: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel

    @FocusState private var ticketFocus: TicketFocus?
    private enum TicketFocus: Hashable { case seat, seatClass, fare }

    private static let kinds = ["ticket", "expressSupplement", "seatReservation"]

    var body: some View {
        Section {
            HStack(spacing: RailSpacing.s12) {
                stacked(text("seat", fallback: "Seat"), field: .seat) {
                    TextField(text("seat", fallback: "Seat"), text: (model.ticketText(.seat, \.seat)).railTraced("TextField"))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($ticketFocus, equals: .seat)
                        .accessibilityIdentifier("newTripSeat")
                }
                Divider()
                stacked(text("seatClass", fallback: "Class"), field: .seatClass) {
                    TextField(text("seatClass", fallback: "Class"), text: (model.ticketText(.seatClass, \.seatClass)).railTraced("TextField"))
                        .autocorrectionDisabled()
                        .focused($ticketFocus, equals: .seatClass)
                        .accessibilityIdentifier("newTripSeatClass")
                }
            }
            .id(EditorAnchor.ticket.rawValue)
            EditorCompactRow(title: text("fare", fallback: "Fare"), source: model.filledBy[.fare]) {
                HStack(spacing: RailSpacing.s4) {
                    TextField("0", text: model.fareText.railTraced("TextField"))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.numberPad)
                        .autocorrectionDisabled()
                        .labelsHidden()
                        .focused($ticketFocus, equals: .fare)
                        .accessibilityIdentifier("newTripFare")
                        #if targetEnvironment(macCatalyst)
                        .onKeyPress(keys: [.tab], phases: [.down, .repeat]) { press in
                            guard ticketFocus == .fare, press.modifiers.isSubset(of: [.shift]) else { return .ignored }
                            ticketFocus = press.modifiers.contains(.shift) ? .seatClass : .seat
                            return .handled
                        }
                        #endif
                    if let currency = model.draft.ticket?.currency ?? model.regionCurrency {
                        Text(currency).railText(.secondary)
                    }
                }
            }
            let kindTitle = text("ticketKind", fallback: "Ticket")
            let unset = text("ticketKindNone", fallback: "Not set")
            NavigationLink {
                TripChoiceList(title: kindTitle, values: [""] + kindOptions, selection: model.readerBinding(
                    .ticketKind, get: { model.draft.ticket?.kind ?? "" },
                    set: { value in model.updateTicket { $0.kind = value.isEmpty ? nil : value } })) {
                    $0.isEmpty ? unset : kindLabel($0)
                }
            } label: {
                EditorCompactRow(title: kindTitle, source: model.filledBy[.ticketKind]) {
                    Text(model.draft.ticket?.kind.flatMap { $0.isEmpty ? nil : kindLabel($0) } ?? unset)
                        .foregroundStyle(.primary)
                }
            }.railTraceTap("NavigationLink")
            .accessibilityIdentifier("newTripTicketKind")
        } header: {
            EditorSectionHeading(text("ticket", fallback: "Ticket"), "ticket")
        }
    }

    /// A kind from another source stays choosable.
    private var kindOptions: [String] {
        let current = model.draft.ticket?.kind ?? ""
        return current.isEmpty || Self.kinds.contains(current) ? Self.kinds : Self.kinds + [current]
    }

    private func kindLabel(_ kind: String) -> String {
        Self.kinds.contains(kind) ? localization.text("ios.ticket.kind.\(kind)", fallback: kind) : kind
    }

    private func stacked<Content: View>(
        _ title: String, field: TripDraftModel.Field, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
            HStack(spacing: RailSpacing.s8) {
                Text(title).railText(.tertiary)
                FillSourceBadge(source: model.filledBy[field])
            }
            content()
        }
        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
    }
}
