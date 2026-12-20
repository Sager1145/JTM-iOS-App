import RailCore
import RailPresentation
import SwiftUI

/// Date text plus a date-only picker. The binding is the record's `Train.date`.
///
/// An empty field stores nil. Invalid text is kept and footnoted — the picker
/// may display today for layout, but only an explicit confirmation writes it.
struct EditorDateField: View {
    @Environment(AppLocalization.self) private var localization
    let title: String
    @Binding var date: String?
    let region: Region
    var focus: FocusState<RideDraftIssue.Field?>.Binding?
    var field: RideDraftIssue.Field?
    var accessibilityID: String?
    @State private var pendingPickerDate: Date?

    private var clock: RegionClock { region.clock }

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                dateTextField
            }
            .frame(minHeight: RailSize.touch)
            DatePicker(title, selection: (pickerSelection).railTraced("DatePicker"), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.timeZone, clock.timeZone)
                .environment(\.calendar, clock.calendar)
            Button(localization.text("ios.editor.useSelectedDate")) {
                RailTrace.mark("Button")
                let formatted = RecordDate.text(from: pickerSelection.wrappedValue, in: clock)
                if case .valid(_, _, _, let canonical) = EditorTime.parseDate(formatted) {
                    date = canonical
                }
            }
            if case .invalid = EditorTime.parseDate(date) {
                RailStatusLabel(kind: .error, text: localization.text("ios.editor.dateRule"))
            }
        }
        .onChange(of: date) { _, _ in pendingPickerDate = nil }
        .onChange(of: region) { _, _ in pendingPickerDate = nil }
    }

    @ViewBuilder private var dateTextField: some View {
        if let focus, let field {
            baseTextField.focused(focus, equals: field)
        } else {
            baseTextField
        }
    }

    private var baseTextField: some View {
        TextField(title, text: (text).railTraced("TextField"), prompt: Text(localization.text("ios.newTrip.dateHint", fallback: "YYYY-MM-DD")))
            .keyboardType(.numbersAndPunctuation)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier(accessibilityID ?? "")
            // Short forms (1105, 11/5, 20261105) become the full date on Return.
            .onSubmit {
                RailTrace.mark("onSubmit")
                let year = clock.calendar.component(.year, from: pickerSelection.wrappedValue)
                if case .valid(_, _, _, let canonical) = EditorTime.parseDateInput(date, defaultYear: year) {
                    date = canonical
                }
            }
    }

    private var text: Binding<String> {
        Binding(
            get: { date ?? "" },
            set: { raw in
                switch EditorTime.parseDate(raw) {
                case .unset:
                    date = nil
                case .invalid:
                    date = raw
                case .valid(_, _, _, let canonical):
                    date = canonical
                }
            }
        )
    }

    /// Today is only the wheel's layout seed. The picker is pinned to the
    /// region's calendar, the one `RecordDate` reads and writes.
    private var pickerSelection: Binding<Date> {
        Binding(
            get: {
                if let pendingPickerDate { return pendingPickerDate }
                if case .valid(let year, let month, let day, _) = EditorTime.parseDate(date) {
                    return RecordDate.date(from: (year: year, month: month, day: day), in: clock)
                }
                return RecordDate.date(from: RecordDate.todayParts(in: clock), in: clock)
            },
            set: { pendingPickerDate = $0 }
        )
    }
}

/// Keep the day while the user deletes and retypes individual clock digits.
/// The model still receives a service time, including any explicit day change.
struct CivilClockInput: View {
    let title: String
    @Binding var serviceTime: String
    @State private var editingDay: Int?
    @FocusState private var focused: Bool
    @Environment(AppLocalization.self) private var localization

    var body: some View {
        TextField(title, text: (Binding(
            get: { JourneyTimeText(serviceTime).clock },
            set: { input in
                let day = editingDay ?? JourneyTimeText(serviceTime).dayOffset
                let updated = JourneyTimeText.edited(input, onDay: day)
                if case .valid(_, let clock) = EditorTime.parseTime(updated) {
                    editingDay = clock.dayOffset
                } else {
                    editingDay = day
                }
                serviceTime = updated
            }
        )).railTraced("TextField"), prompt: Text(localization.text("ios.newTrip.clockHint", fallback: "H:MM")))
        .focused($focused)
        .onChange(of: focused) { _, active in if !active { editingDay = nil } }
        .keyboardType(.numbersAndPunctuation)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }
}

/// Clock text plus an hour/minute picker. Empty stores nil, invalid input
/// stays editable and 25:10 is displayed as 01:10 on the following date.
struct EditorTimeField: View {
    /// Must stay aligned with RailCore's `Dates.maxDayOffset`, which is
    /// internal to that module. `EditorTime.confirmPicker` remains the final
    /// grammar check when this bound changes.
    private static let maximumPickerDayOffset = 366

    private enum ServiceDay: Hashable {
        case today
        case next
        case later
    }

    @Environment(AppLocalization.self) private var localization
    let title: String
    @Binding var time: String?
    /// The clock the journey's region keeps; pickers and dates are read on it.
    let regionClock: RegionClock
    /// A journey has one service date. This picker presents the civil date at
    /// this stop, then stores it as the existing service-day clock offset.
    var serviceDate: String? = nil
    var accessibilityID: String? = nil
    @State private var pendingPickerTime: Date?
    @State private var pendingPickerDayOffset: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                timeTextField
            }
            .frame(minHeight: RailSize.touch)
            if let dateBounds {
                DatePicker(
                    localization.text("ios.editor.date"),
                    selection: (pickerDateSelection).railTraced("DatePicker"),
                    in: dateBounds,
                    displayedComponents: .date)
                    .environment(\.timeZone, regionClock.timeZone)
                    .environment(\.calendar, regionClock.calendar)
                    .accessibilityIdentifier("\(accessibilityID ?? "rideEditorTime")Date")
            } else {
                Picker(localization.text("ios.editor.serviceDay"), selection: (pickerDay).railTraced("Picker")) {
                    Text(localization.text("ios.editor.today")).tag(ServiceDay.today)
                    Text(localization.text("ios.editor.nextServiceDay")).tag(ServiceDay.next)
                    Text(localization.text("ios.editor.later")).tag(ServiceDay.later)
                }
                if pickerDay.wrappedValue == .later {
                    Stepper(
                        localization.text("ios.editor.serviceDaysLater", params: [
                            "count": .number(Double(pickerDayOffset.wrappedValue))
                        ]),
                        value: (pickerDayOffset).railTraced("Stepper"),
                        in: 2...Self.maximumPickerDayOffset
                    )
                }
            }
            DatePicker(title, selection: (pickerSelection).railTraced("DatePicker"), displayedComponents: .hourAndMinute)
                .environment(\.timeZone, regionClock.timeZone)
                .environment(\.calendar, regionClock.calendar)
            Button(localization.text("ios.editor.useSelectedTime")) {
                RailTrace.mark("Button")
                let parts = regionClock.calendar.dateComponents(
                    [.hour, .minute], from: pickerSelection.wrappedValue)
                let confirmed = EditorTime.confirmPicker(
                    dayOffset: pickerDayOffset.wrappedValue,
                    hour: parts.hour ?? 0,
                    minute: parts.minute ?? 0)
                if case .valid(_, let clock) = confirmed.parsed {
                    time = EditorTime.canonical(clock)
                }
            }
            if case .invalid = EditorTime.parseTime(time) {
                RailStatusLabel(kind: .error, text: localization.text("ios.editor.invalidClock"))
            }
            if let serviceDate,
               case .valid(_, let clock) = EditorTime.parseTime(time),
               clock.dayOffset > 0,
               let civilDate = Dates.addDays(serviceDate, clock.dayOffset) {
                Text("\(civilDate) " + String(
                    format: "%02d:%02d", clock.hour, clock.minute))
                    .font(.footnote.monospacedDigit()) // ui-token-ok: monospaced data
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("\(accessibilityID ?? "rideEditorTime")Civil")
            }
        }
        .onChange(of: time) { _, _ in
            pendingPickerTime = nil
            pendingPickerDayOffset = nil
        }
        .onChange(of: serviceDate) { _, _ in pendingPickerDayOffset = nil }
    }

    private var timeTextField: some View {
        CivilClockInput(title: title, serviceTime: text)
            .accessibilityIdentifier(accessibilityID ?? "")
    }

    private var text: Binding<String> {
        Binding(
            get: { time ?? "" },
            set: { raw in
                switch EditorTime.parseTime(raw) {
                case .unset:
                    time = nil
                case .invalid:
                    time = raw
                case .valid(_, let clock):
                    time = EditorTime.canonical(clock)
                }
            }
        )
    }

    /// The wheel shows the folded hour (25:10 looks like 01:10). Only the
    /// confirmation button writes, retaining the service-day offset.
    private var pickerSelection: Binding<Date> {
        Binding(
            get: {
                if let pendingPickerTime { return pendingPickerTime }
                if case .valid(_, let parsed) = EditorTime.parseTime(time),
                   let date = regionClock.calendar.date(
                    from: DateComponents(hour: parsed.hour, minute: parsed.minute)) {
                    return date
                }
                return Date()
            },
            set: { pendingPickerTime = $0 }
        )
    }

    /// The day selector has three compact choices. Selecting “Later” starts
    /// at two days and exposes the exact offset, while existing multi-day
    /// values retain their own offset until confirmation.
    private var pickerDay: Binding<ServiceDay> {
        Binding(
            get: {
                switch pickerDayOffset.wrappedValue {
                case 0: .today
                case 1: .next
                default: .later
                }
            },
            set: { selection in
                switch selection {
                case .today: pendingPickerDayOffset = 0
                case .next: pendingPickerDayOffset = 1
                case .later: pendingPickerDayOffset = max(2, pickerDayOffset.wrappedValue)
                }
            }
        )
    }

    private var pickerDayOffset: Binding<Int> {
        Binding(
            get: {
                if let pendingPickerDayOffset { return pendingPickerDayOffset }
                if case .valid(_, let clock) = EditorTime.parseTime(time) {
                    return clock.dayOffset
                }
                return 0
            },
            set: { pendingPickerDayOffset = $0 }
        )
    }

    private var dateBounds: ClosedRange<Date>? {
        guard let serviceDate,
              case .valid(_, _, _, let base) = EditorTime.parseDate(serviceDate),
              let first = RecordDate.date(from: base, in: regionClock),
              let lastText = Dates.addDays(base, Self.maximumPickerDayOffset),
              let last = RecordDate.date(from: lastText, in: regionClock)
        else { return nil }
        return first...last
    }

    private var pickerDateSelection: Binding<Date> {
        Binding(
            get: {
                guard let serviceDate,
                      let date = Dates.addDays(serviceDate, pickerDayOffset.wrappedValue),
                      let selection = RecordDate.date(from: date, in: regionClock)
                else { return Date() }
                return selection
            },
            set: { selected in
                guard let serviceDate,
                      let start = RecordDate.date(from: serviceDate, in: regionClock)
                else { return }
                let offset = regionClock.calendar.dateComponents(
                    [.day], from: start, to: selected).day ?? 0
                pendingPickerDayOffset = min(Self.maximumPickerDayOffset, max(0, offset))
            }
        )
    }
}

/// One typed date and time, the calendar one tap away. Used for every
/// date-and-time the journey editor edits.
///
/// Typing accepts the short forms of ``EditorTime/parseDateInput(_:defaultYear:)``
/// (`1105`, `11/5`, `20261105`; the year defaults to the value's own) and of
/// ``EditorTime/parseTime(_:)`` (`0930`, `9:30`). Text is checked as it is
/// typed but applied only on Return or when the field is left, so a
/// half-typed date (`11/1` on the way to `11/15`) never reaches the trip.
/// Leaving a field with text that does not parse puts the trip's value back.
///
/// An empty time box represents a clock nobody set. Typing
/// a clock sets it (`setDateTime`); moving only the date keeps the clock as it
/// is (`setDay`); emptying the box on Return or blur unsets it (`clearTime`).
struct TypedDateTimeField: View {
    @Environment(AppLocalization.self) private var localization
    let title: String
    let value: Date
    /// The clock is real (the reader, a ticket, a timetable or the saved trip
    /// gave it); otherwise `value`'s time is the editor's placeholder.
    let timeIsSet: Bool
    let clock: RegionClock
    let identifier: String
    let setDateTime: (Date) -> Void
    let setDay: (Date) -> Void
    let clearTime: () -> Void
    let advanceFromTime: (() -> Void)?
    let pendingInput: (_ date: Bool, _ pending: Bool) -> Void
    @State private var dateText = ""
    @State private var timeText = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsCalendar = false
    @State private var dateEdited = false
    @FocusState private var focused: Part?
    @ScaledMetric(relativeTo: .body) private var dateFieldMinWidth: CGFloat = 96
    @ScaledMetric(relativeTo: .body) private var timeFieldWidth: CGFloat = 56

    private enum Part: Hashable { case date, time }

    private var calendar: Calendar { clock.calendar }

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField(localization.text("ios.newTrip.dateHint", fallback: "YYYY-MM-DD"), text: (input(.date)).railTraced("TextField"))
                    .keyboardType(.numbersAndPunctuation)
                    .font(.body.weight(.medium).monospacedDigit())
                    .multilineTextAlignment(.center)
                    .autocorrectionDisabled()
                    .focused($focused, equals: .date)
                    .frame(minWidth: dateFieldMinWidth, maxWidth: .infinity, minHeight: RailSize.touch)
                    .background(RailPalette.field, in: RoundedRectangle(cornerRadius: RailRadius.control, style: .continuous))
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("\(identifier)Date")
                    .onSubmit({ [perform = submit] in RailTrace.mark("onSubmit"); perform() })
                TextField(localization.text("ios.newTrip.clockHint", fallback: "H:MM"), text: (input(.time)).railTraced("TextField"))
                    .keyboardType(.numbersAndPunctuation)
                    .font(.body.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.center)
                    .autocorrectionDisabled()
                    .focused($focused, equals: .time)
                    #if targetEnvironment(macCatalyst)
                    .onKeyPress(keys: [.tab], phases: [.down, .repeat]) { press in
                        guard let advanceFromTime, focused == .time,
                              press.modifiers.isSubset(of: [.shift]) else { return .ignored }
                        if press.modifiers.contains(.shift) { focused = .date }
                        else { advanceFromTime() }
                        return .handled
                    }
                    #endif
                    .frame(minWidth: timeFieldWidth, maxWidth: timeFieldWidth + 30, minHeight: RailSize.touch)
                    .background(RailPalette.field, in: RoundedRectangle(cornerRadius: RailRadius.control, style: .continuous))
                    .accessibilityLabel("\(title) · \(localization.text("ios.newTrip.time"))")
                    .accessibilityIdentifier("\(identifier)Time")
                    .onSubmit({ [perform = submit] in RailTrace.mark("onSubmit"); perform() })
                Button {
                    RailTrace.mark("Button")
                    focused = nil
                    showsCalendar.toggle()
                } label: {
                    SheetIconLabel(systemImage: showsCalendar ? "chevron.up" : "calendar")
                        .railSymbolChange()
                }
                .buttonStyle(RailPressStyle())
                .accessibilityLabel(localization.text("ios.newTrip.openCalendar", fallback: "Calendar"))
                .accessibilityIdentifier(identifier)
            }
            if showsCalendar {
                DatePicker(
                    title, selection: (calendarSelection).railTraced("DatePicker"),
                    displayedComponents: timeIsSet ? [.date, .hourAndMinute] : [.date])
                    .environment(\.timeZone, clock.timeZone)
                    .environment(\.calendar, clock.calendar)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .transition(RailMotion.disclosure(reduceMotion: reduceMotion))
            }
            if let problem {
                RailStatusLabel(kind: .error, text: problem)
            } else if focused == .date {
                Text(localization.text("ios.newTrip.dateForms", fallback: "e.g. 2026-11-05, 11/05 or 1105"))
                    .railText(.secondary)
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: RailSize.touch)
        .railAnimation(RailMotion.enter, value: showsCalendar, reduceMotion: reduceMotion)
        .onAppear(perform: refresh)
        .onChange(of: value) { _, _ in if focused == nil { refresh() } }
        .onChange(of: clock) { _, _ in if focused == nil { refresh() } }
        .onChange(of: timeIsSet) { _, _ in if focused == nil { refresh() } }
        .onChange(of: focused) { old, _ in if let old { normalize(old) } }
    }

    // Only edits from the keyboard count. Programmatic refreshes never
    // confirm today's placeholder date or restore a partially erased time.
    private func input(_ part: Part) -> Binding<String> {
        Binding(get: { part == .date ? dateText : timeText }, set: { text in
            if part == .date {
                dateEdited = true
                dateText = text
                if case .valid = EditorTime.parseDate(text) {
                    confirmDay()
                    pendingInput(true, false)
                } else { pendingInput(true, true) }
            } else {
                timeText = text
                if text.contains(":"), text.split(separator: ":").last?.count == 2,
                   case .valid = EditorTime.parseTime(text) {
                    apply()
                    pendingInput(false, false)
                } else { pendingInput(false, true) }
            }
        })
    }

    private func confirmDay() {
        if case .valid(let year, let month, let day, _) = parsedDate,
           let start = calendar.date(from: DateComponents(year: year, month: month, day: day)) {
            setDay(start)
            dateText = RecordDate.text(from: start, in: clock)
        }
    }

    private var parsedDate: ServiceDateParse {
        EditorTime.parseDateInput(dateText, defaultYear: calendar.component(.year, from: value))
    }

    private var problem: String? {
        if case .invalid = parsedDate {
            return localization.text("ios.newTrip.dateInvalid", fallback: "Not a date. Try 2026-11-05, 11/05 or 1105.")
        }
        if case .invalid = EditorTime.parseTime(timeText) {
            return localization.text("ios.newTrip.timeInvalid", fallback: "Not a time. Try 9:30 or 0930.")
        }
        return nil
    }

    /// The calendar's pick: a changed clock is the reader's clock, a changed
    /// day alone moves only the day.
    private var calendarSelection: Binding<Date> {
        Binding(
            get: { value },
            set: { picked in
                let parts: Set<Calendar.Component> = [.hour, .minute]
                if timeIsSet, calendar.dateComponents(parts, from: picked) != calendar.dateComponents(parts, from: value) {
                    setDateTime(picked)
                } else {
                    setDay(picked)
                }
            })
    }

    /// What the boxes show once the trip has taken an entry. The trip's own
    /// values reach this view only on the next render, so a refresh straight
    /// after an entry reads this instead of the stale properties.
    private struct Shown {
        var day: Date
        var clock: Date
        var timeSet: Bool
    }

    /// Sends the typed day and clock to the trip. `committing` (Return or
    /// leaving the field) is the only time an empty time box unsets the clock.
    @discardableResult
    private func apply(committing: Bool = false) -> Shown {
        var shown = Shown(day: value, clock: value, timeSet: timeIsSet)
        guard case .valid(let year, let month, let day, _) = parsedDate,
              let start = calendar.date(from: DateComponents(year: year, month: month, day: day))
        else { return shown }
        switch EditorTime.parseTime(timeText) {
        case .invalid:
            break
        case .unset:
            if !calendar.isDate(start, inSameDayAs: value) {
                setDay(start)
                shown.day = start
            }
            if committing, timeIsSet {
                clearTime()
                shown.timeSet = false
            }
        case .valid(_, let time):
            guard let civil = calendar.date(byAdding: .day, value: time.dayOffset, to: start),
                  let next = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: civil)
            else { break }
            let current = calendar.dateComponents([.hour, .minute], from: value)
            if !timeIsSet || current.hour != time.hour || current.minute != time.minute {
                // Any clock typed into an empty box is the reader's, even one equal to the placeholder.
                setDateTime(next)
                shown = Shown(day: next, clock: next, timeSet: true)
            } else if !calendar.isDate(civil, inSameDayAs: value) {
                setDay(civil)
                shown.day = civil
            }
        }
        return shown
    }

    /// Leaving a field shows the value in its canonical form.
    private func normalize(_ part: Part) {
        if part == .date {
            if dateEdited { confirmDay() }
            dateEdited = false
            if case .valid = parsedDate {} else { dateText = RecordDate.text(from: value, in: clock) }
        } else {
            refresh(apply(committing: true))
        }
        pendingInput(part == .date, false)
    }

    private func submit() { focused = nil }

    private func refresh() {
        refresh(Shown(day: value, clock: value, timeSet: timeIsSet))
    }

    private func refresh(_ shown: Shown) {
        dateText = RecordDate.text(from: shown.day, in: clock)
        let parts = calendar.dateComponents([.hour, .minute], from: shown.clock)
        timeText = shown.timeSet ? String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0) : ""
    }
}
