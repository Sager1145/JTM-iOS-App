import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// Departure and arrival, typed or picked (`TypedDateTimeField`), and the
/// observed clocks when the train ran early or late. The scheduled clocks are what a timetable or ticket fills; the actual ones
/// only the reader enters.
struct EditorTimeSection: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    let model: TripDraftModel
    let advanceFromArrival: () -> Void
    @FocusState private var focusedActual: Bool?

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 0) {
                dateTimeField(isDeparture: true)
                if !model.dateChosen {
                    Button(localization.text("ios.editor.useSelectedDate")) {
                        RailTrace.mark("Button")
                        model.setDay(model.departure, isDeparture: true)
                    }
                    .jtmBorderlessAction()
                    .frame(minHeight: RailSize.touch)
                    .accessibilityIdentifier("newTripConfirmDate")
                }
            }
            .listRowSeparator(.hidden, edges: .bottom)
            .id(EditorAnchor.time.rawValue)
            dateTimeField(isDeparture: false)
                .listRowSeparator(.hidden, edges: .top)
            if let source = timeSource {
                HStack(spacing: RailSpacing.s8) {
                    FillSourceBadge(source: source)
                    Text(text("timeFilled", fallback: "Check the time; changing it keeps your value."))
                        .railText(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("newTripTimeSource")
            }
            if model.showsActualTimes {
                actualRow(isDeparture: true)
                actualRow(isDeparture: false)
            } else {
                Button {
                    RailTrace.mark("Button")
                    model.showsActualTimes = true
                } label: {
                    Label(text("addActualTimes", fallback: "Add actual times"), systemImage: "clock.arrow.2.circlepath")
                        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                }
                .jtmBorderlessAction()
                .accessibilityIdentifier("newTripAddActualTimes")
            }
            if model.scheduledTimesConflict || model.actualTimesConflict {
                RailStatusLabel(kind: .error, text: text(
                    "arrivalBeforeDeparture",
                    fallback: "Arrival is before departure."))
            }
        } header: {
            HStack {
                EditorSectionHeading(text("schedule", fallback: "Schedule"), "clock")
                Spacer()
                if model.scheduledIsSet(isDeparture: true), model.scheduledIsSet(isDeparture: false),
                   !model.scheduledTimesConflict {
                    let minutes = model.arrival.timeIntervalSince(model.departure) / 60
                    let duration = StatisticsFormat.duration(minutes.rounded(), localization)
                    Text(duration)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                        .accessibilityLabel(text("elapsed", fallback: "Journey time"))
                        .accessibilityValue(duration)
                        .accessibilityIdentifier("newTripDuration")
                }
            }
        }
    }

    private func dateTimeField(isDeparture: Bool) -> some View {
        TypedDateTimeField(
            title: isDeparture ? text("departure", fallback: "Departure") : text("arrival", fallback: "Arrival"),
            value: isDeparture ? model.departure : model.arrival,
            timeIsSet: model.scheduledIsSet(isDeparture: isDeparture),
            clock: model.region.clock,
            identifier: isDeparture ? "newTripDeparture" : "newTripArrival",
            setDateTime: { model.setClock($0, isDeparture: isDeparture) },
            setDay: { model.setDay($0, isDeparture: isDeparture) },
            clearTime: { model.clearTime(isDeparture: isDeparture) },
            advanceFromTime: isDeparture ? nil : advanceFromArrival,
            pendingInput: { date, pending in
                let field: TripDraftModel.Field = date
                    ? (isDeparture ? .date : .arrivalDate) : (isDeparture ? .departure : .arrival)
                if pending { model.pendingTimeInput.insert(field) }
                else { model.pendingTimeInput.remove(field) }
            })
    }

    /// One observed clock, typed as H:MM, with how far it was from schedule.
    private func actualRow(isDeparture: Bool) -> some View {
        let id = isDeparture ? "newTripActualDeparture" : "newTripActualArrival"
        let raw = isDeparture ? model.actualDeparture : model.actualArrival
        let normalized = model.normalizedActual(raw, isDeparture: isDeparture)
        let scheduled = model.scheduledClock(isDeparture: isDeparture)
        return VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
            EditorCompactRow(title: localization.text(
                isDeparture ? "ios.editor.actualDeparture" : "ios.editor.actualArrival")) {
                CivilClockInput(title: localization.text("ios.newTrip.clockHint", fallback: "H:MM"),
                                serviceTime: model.actualTimeText(isDeparture: isDeparture))
                    .multilineTextAlignment(.trailing)
                    .focused($focusedActual, equals: isDeparture)
                    .accessibilityIdentifier(id)
                if let normalized, JourneyTimeText(normalized).dayOffset > 0 {
                    Text("+\(JourneyTimeText(normalized).dayOffset)").railText(.tertiary)
                }
            }
            if scheduled != nil { chipRow(isDeparture: isDeparture) }
            if raw != nil, normalized == nil {
                RailStatusLabel(kind: .error, text: localization.text("ios.editor.invalidClock"))
            } else if let scheduled, let status = StopTimingStatus.localizedLabel(
                scheduled: scheduled, actual: normalized, localization: localization) {
                // Compared with the scheduled clock above; a placeholder time has no delay.
                Text(status)
                    .railText(.secondary)
                    .accessibilityIdentifier(isDeparture ? "newTripActualDepartureStatus" : "newTripActualArrivalStatus")
            }
        }
    }

    /// On time, +5, +10, +15 and Custom. Borderless buttons with their own
    /// capsule: a Form row fires every default-style button on one tap.
    private func chipRow(isDeparture: Bool) -> some View {
        let typed = model.actualIsTyped(isDeparture: isDeparture)
        func chip(_ label: String, id: String, minutes: Int?) -> some View {
            Button {
                RailTrace.mark("Button")
                if let minutes {
                    model.applyActualChip(minutes: minutes, isDeparture: isDeparture)
                } else {
                    focusedActual = isDeparture
                }
            } label: {
                Text(label)
                    .font(.footnote.weight(.semibold)) // ui-token-ok: chip label
                    .foregroundStyle(.tint)
                    .padding(.horizontal, RailSpacing.s12)
                    .frame(minHeight: RailSize.compactControl)
                    .railMenuControlSurface(in: Capsule(), isActive: true)
                    .railMinimumTouchTarget()
            }
            .buttonStyle(RailPressStyle())
            .disabled(typed && minutes != nil)
            .accessibilityIdentifier(id)
        }
        func plus(_ n: Int) -> String {
            text("delayPlus", fallback: "+{minutes} min", ["minutes": .string(String(n))])
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RailSpacing.s8) {
                chip(text("delayOnTime", fallback: "On time"),
                     id: isDeparture ? "newTripActualDepartureOnTime" : "newTripActualArrivalOnTime", minutes: 0)
                chip(plus(5), id: isDeparture ? "newTripActualDeparturePlus5" : "newTripActualArrivalPlus5", minutes: 5)
                chip(plus(10), id: isDeparture ? "newTripActualDeparturePlus10" : "newTripActualArrivalPlus10", minutes: 10)
                chip(plus(15), id: isDeparture ? "newTripActualDeparturePlus15" : "newTripActualArrivalPlus15", minutes: 15)
                chip(text("delayCustom", fallback: "Custom"),
                     id: isDeparture ? "newTripActualDepartureCustom" : "newTripActualArrivalCustom", minutes: nil)
            }
        }
    }

    /// The source of a clock or day the reader has not set themselves.
    private var timeSource: TripDraftModel.FillSource? {
        model.filledBy[.departure] ?? model.filledBy[.arrival] ?? model.filledBy[.date]
    }
}

/// The two switches that say what state the trip is in: ridden, and shown on
/// the map. Ridden follows the time (`TripListRules`) until the reader sets it.
struct EditorStatusSection: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel

    var body: some View {
        Section {
            Toggle(text("ridden", fallback: "I have ridden this journey"), isOn: (Binding(
                get: { model.isRidden }, set: { model.riddenOverride = $0 })).railTraced("Toggle"))
                .accessibilityIdentifier("newTripRidden")
                .id(EditorAnchor.status.rawValue)
            if RideLedger.confirmation(of: model.draft) == .partly {
                Text(localization.text(
                    "ios.editor.riddenPartlyNote",
                    params: ["n": .number(Double(RideLedger.riddenSegmentCount(model.draft.stops)))]))
                    .railText(.secondary)
            }
            Toggle(localization.text("ios.showOnMap", fallback: "Show on map"), isOn: (Binding(
                get: { model.draft.visible != false }, set: { model.draft.visible = $0 })).railTraced("Toggle"))
                .accessibilityIdentifier("rideEditorVisible")
        } header: {
            EditorSectionHeading(text("rideSettings", fallback: "Trip settings"), "slider.horizontal.3")
        } footer: {
            Text(localization.text("ios.editor.visibilityNote"))
        }
    }
}
