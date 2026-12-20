import RailCore
import RailPresentation
import SwiftUI

// The §7 components, in the order the spec lists them: JourneySummary,
// RouteTiming, StatusBadge, QuietActionGroup.
//
// They all take a resolved `JourneyPresentation` rather than a train plus a
// pile of booleans. That is the point of Slice 1 existing: the question "is
// this surface about the journey, or about something that happened to it" is
// answered once, in a module with tests, and these views render the answer.

extension Stop {
    /// A passing time is retained for calculations, but the timetable column
    /// always uses the pass mark, including when an actual time was recorded.
    var timelinePassMark: String? { stopType == "pass_through" ? "レ" : nil }
}

// MARK: - §7.5 StatusBadge

/// A capsule that says what state a journey is in.
///
/// Two rules from §7.5 are structural here rather than conventional: the
/// capsule always contains TEXT (`StatusPresentation.title` is not optional,
/// so there is no way to build a badge that is only a colour), and there is no
/// success badge — the resolver returns `status == nil` for a healthy journey,
/// so "路线正常" cannot be drawn even by accident.
struct JourneyStatusBadge: View {
    var status: StatusPresentation
    var compact = false

    @Environment(AppLocalization.self) private var localization
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Label {
            Text(localization.journeyText(status.title))
                .foregroundStyle(.primary)
        } icon: {
            Image(systemName: status.tone.systemImage)
                .foregroundStyle(status.tone.iconColor)
        }
        .font(.footnote.weight(.semibold)) // ui-token-ok: status badge text, footnote is the minimum
        .labelStyle(.titleAndIcon)
        // A status is a sentence, not a label: at an accessibility size
        // 「路線未完成，6 段中 4 段」 needs more than three lines, and a status
        // that has been cut in half is the one piece of text on the card that
        // must not be guessed at (§14.4).
        .lineLimit(compact ? (dynamicTypeSize.isAccessibilitySize ? nil : 1) : 3)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, RailSpacing.s8)
        .padding(.vertical, RailSpacing.s4)
        .background {
            if compact && dynamicTypeSize.isAccessibilitySize {
                RoundedRectangle(
                    cornerRadius: RailStyle.controlCornerRadius,
                    style: .continuous
                )
                .fill(status.tone.color.opacity(status.tone.fillOpacity))
            } else {
                Capsule()
                    .fill(status.tone.color.opacity(status.tone.fillOpacity))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// §5.2's 状态放大, in §13.3's order.
///
/// The four lines are the four fields, and they are in this order because the
/// spec puts them in it:
///
///   badge            发生了什么   `presentation.title`
///   affected         影响了什么   `presentation.subtitle`, when it is not just
///                                the journey's own endpoints
///   kept             保留了什么   `status.title`
///   detail                        `status.detail`
///
/// "保留了什么" is why this block exists at all rather than a toast: §3.1 says an
/// error that blocks the task must stay beside the content, and the sentence a
/// reader most needs after "路线无法绘制" is that their record is still there.
struct JourneyStateBlock: View {
    var presentation: JourneyPresentation

    @Environment(AppLocalization.self) private var localization

    /// Whether there is anything to draw. A healthy journey has neither a
    /// badge nor a status, and draws nothing at all.
    static func isPresent(_ presentation: JourneyPresentation) -> Bool {
        presentation.heroStatus != nil || presentation.status != nil
            || affected(presentation) != nil
    }

    /// The subtitle, unless it is the endpoints the Hero already shows in full
    /// above — repeating them would push the actual reason down the card.
    static func affected(_ presentation: JourneyPresentation) -> PresentationText? {
        guard let subtitle = presentation.subtitle else { return nil }
        guard subtitle.key != JourneyPresentationResolver.Keys.endpoints else { return nil }
        return subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s8) {
            if let badge = presentation.heroStatus {
                JourneyStatusBadge(status: badge)
            }
            if let affected = Self.affected(presentation) {
                Text(localization.journeyText(affected))
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let status = presentation.status {
                Text(localization.journeyText(status.title))
                    .railText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = status.detail {
                    Text(localization.journeyText(detail))
                        .railText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RailSpacing.cardPadding)
        .background(
            (presentation.status?.tone ?? .neutral).color
                .opacity((presentation.status?.tone ?? .neutral).fillOpacity * 0.55),
            // §6.4's radius-control. This block is a panel INSIDE a card, so
            // it takes the small token rather than the card one — the rule is
            // that radius expresses depth: small control < content card <
            // sheet, and a block nested in a card must not match the card.
            in: RoundedRectangle(
                cornerRadius: RailStyle.controlCornerRadius,
                style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - §7.3 RouteTiming

/// Origin and destination with their times, side by side or stacked.
///
/// §7.3 and §10.1 both require the stacked form: at an accessibility text size
/// the two station names cannot share a line, and the answer is a vertical
/// layout with a downward arrow — not a smaller font. `ViewThatFits` handles
/// the merely-narrow case; the accessibility size is decided outright, because
/// a name long enough to fit and short enough to be unreadable is exactly the
/// case `minimumScaleFactor` gets wrong.
///
/// Times are `monospacedDigit` (§14.2) and are never reformatted: `25:10` is a
/// business fact about an overnight service, and turning it into `01:10` on the
/// next date loses the thing the reader wrote down.
///
/// Between the two endpoints is a ``connector(_:)`` rather than an arrow: it
/// carries how long the ride takes, because that is the subtraction a reader
/// does for themselves the moment they see two times, and because the middle
/// of this row was otherwise the widest empty space on the card.
struct RouteTimingView: View {
    var origin: String
    var destination: String
    var departure: StopTimingStatus.TimeDisplay?
    var arrival: StopTimingStatus.TimeDisplay?
    var originPlatform: Int? = nil
    var destinationPlatform: Int? = nil
    /// The two endpoints' station codes and the region they belong to — what
    /// the readings table is asked with. See `StationNaming.swift`: without
    /// them the lookup falls through to Japan's engine, which annotates
    /// rather than replaces, and every name is handed back unchanged.
    var originCode: String? = nil
    var destinationCode: String? = nil
    var region: Region? = nil
    var usesSmallTimes = false
    var isListRow = false

    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Environment(\.tripExpansion) private var expansion
    #endif

    @Environment(AppLocalization.self) private var localization
    /// The two fonts an endpoint prints in, and the only definition of them.
    /// `endpoint` sets its station name and time in these, and the connector
    /// builds its two bands from a hidden line in these same fonts, so the
    /// arrow's centre is the station line's centre and the elapsed time's
    /// centre is the time line's centre at every Dynamic Type size, without
    /// any measured constant that could drift from what `endpoint` renders.
    private var nameFont: Font { .headline }
    private var timeFont: Font {
        if isListRow { return .subheadline.weight(.medium) }
        return (usesSmallTimes ? Font.caption : Font.title3).weight(.semibold)
    }

    var body: some View {
        // Both size proposals and VoiceOver use the same station lookups.
        let start = localization.stationName(origin, code: originCode, region: region)
        let end = localization.stationName(destination, code: destinationCode, region: region)
        let duration = elapsed
        ViewThatFits(in: .horizontal) {
            sideBySide(start, end, duration)
            stacked(start, end, duration)
        }
        .accessibilityElement(children: .ignore)
        .foregroundStyle(.primary)
        .accessibilityLabel(Text(spokenSummary(start, end, duration)))
        .accessibilityIdentifier("rideCardTiming")
    }

    private func sideBySide(_ start: String, _ end: String, _ duration: String?) -> some View {
        HStack(alignment: .top, spacing: RailSpacing.s12) {
            endpoint(
                start, isOrigin: true, time: departure, platform: originPlatform,
                alignment: isListRow ? .leading : .center)
            connector(.rightwards, elapsed: duration)
            endpoint(
                end, isOrigin: false, time: arrival,
                platform: destinationPlatform, alignment: isListRow ? .trailing : .center)
        }
    }

    private func stacked(_ start: String, _ end: String, _ duration: String?) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            endpoint(
                start, isOrigin: true, time: departure, platform: originPlatform,
                alignment: .leading)
            connector(.downwards, elapsed: duration)
            endpoint(
                end, isOrigin: false, time: arrival,
                platform: destinationPlatform, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Which way this row runs, which is also which way its arrow points.
    private enum ConnectorDirection { case rightwards, downwards }

    /// The arrow between the two endpoints, and how long the ride between them
    /// takes.
    ///
    /// The middle of the side-by-side form is the widest empty space on the
    /// selected journey's card — two short station names leave most of the row
    /// to a single small glyph — and the number that belongs in it is the one
    /// fact the row implies without ever saying: a reader looking at 16:14 and
    /// 17:06 is subtracting them. So the empty column carries the answer
    /// instead of white space, and the arrow stops floating alone in it.
    ///
    /// Deliberately the only thing added here. A duration is derived from what
    /// is already printed, so it cannot disagree with the row; anything else
    /// that would fill the same space (the operator, the line, the distance)
    /// is L3 material and belongs to the detail below, not to the Hero.
    @ViewBuilder
    private func connector(_ direction: ConnectorDirection, elapsed: String?) -> some View {
        switch direction {
        case .rightwards:
            // Under the arrow rather than beside it, which keeps the middle
            // column no wider than the wider of the two. Width spent here is
            // width taken from the station names — and it is the names, not
            // the connector, that `ViewThatFits` is protecting when it drops
            // to the stacked form.
            //
            // Each band is one hidden line in `endpoint`'s own font (`nameFont`,
            // `timeFont`) with the arrow / minutes centred on it, and the gap
            // between them is `endpoint`'s 2 points, so this column is the same
            // two lines the endpoints either side of it are.
            VStack(spacing: 2) {
                band(font: nameFont) { arrow(direction) }
                elapsedLabel(elapsed, font: timeFont)
            }
        case .downwards:
            // Beside the arrow here, for the mirror-image reason: the stacked
            // form exists because the row ran out of WIDTH, so it has width to
            // spare and no height to spare. No band either — there are no two
            // columns left to line up with.
            HStack(spacing: RailSpacing.s4) {
                arrow(direction)
                elapsedLabel(elapsed, font: nil)
            }
        }
    }

    private func arrow(_ direction: ConnectorDirection) -> some View {
        Image(systemName: direction == .rightwards ? "arrow.right" : "arrow.down")
            .font(.footnote.weight(.semibold)) // ui-token-ok: connector glyph sized to the action label
            .foregroundStyle(RailPalette.detail)
            .accessibilityHidden(true)
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .tripElement(.arrow)
            #endif
    }

    /// One line tall in `font`, with `content` centred on it. The line is a
    /// hidden `Text` set in the endpoint's font, so the band is exactly as tall
    /// as the endpoint's real line.
    private func band<Content: View>(
        font: Font, @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            Text("0").font(font).hidden()
            content()
        }
    }

    /// The elapsed time, centred on the endpoints' time line when `font` (the
    /// endpoint's time font) is given.
    ///
    /// The band is applied here rather than outside, because a `nil` duration
    /// must take no height at all: a frame wrapped around the empty case would
    /// reserve a line for a number that is not there, and the row would open a
    /// gap under the arrow on exactly the records that have the least to say.
    @ViewBuilder
    private func elapsedLabel(_ elapsed: String?, font: Font?) -> some View {
        if let elapsed {
            let label = Text(elapsed)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                // States its true width, so the candidate this sits in reports
                // honestly whether it fits — the same reason every label in
                // `QuietActionGroup` carries it.
                .fixedSize()
                .accessibilityHidden(true)
                #if os(iOS) && !targetEnvironment(macCatalyst)
                .tripElement(.duration)
                #endif
            if let font {
                band(font: font) { label }
            } else {
                label
            }
        }
    }

    /// How long the ride takes, spelled the way every other duration in the
    /// app is spelled.
    ///
    /// Computed from the two times this row is ALREADY showing rather than
    /// passed in beside them: the caller would be reading the same two stops,
    /// and a duration that can disagree with the times printed either side of
    /// it is worse than no duration at all.
    ///
    /// `nil` rather than a guess whenever the arithmetic does not close. §7.3
    /// keeps a business time exactly as recorded, so an overnight service
    /// written as `25:10` subtracts correctly — and one written as `01:10`
    /// cannot be told from a typo, where inventing 23 hours would be inventing
    /// the one number the reader did not write down.
    private var elapsed: String? {
        guard let departure, let arrival,
            let start = TransferGuide.Clock.minutes(departure.shown),
            let end = TransferGuide.Clock.minutes(arrival.shown),
            end > start
        else { return nil }
        // `StatisticsFormat` rather than a local spelling: 「1 小時 5 分」 is a
        // sentence this app already knows how to write in four languages, and
        // the statistics panel is where it was first needed, not where it
        // belongs.
        return StatisticsFormat.duration(Double(end - start), localization)
    }

    private func endpoint(
        _ name: String, isOrigin: Bool, time: StopTimingStatus.TimeDisplay?, platform: Int?,
        alignment: HorizontalAlignment
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(name)
                .font(nameFont)
                .fixedSize(horizontal: false, vertical: true)
                #if os(iOS) && !targetEnvironment(macCatalyst)
                .tripElement(isOrigin ? .origin : .destination)
                #endif
                .multilineTextAlignment(
                    alignment == .center ? .center : alignment == .trailing ? .trailing : .leading)
            if let time {
                HStack(spacing: RailSpacing.s4) {
                    Text(JourneyTimeText.compact(time.shown))
                        #if !os(iOS) || targetEnvironment(macCatalyst)
                        .font(timeFont)
                        #endif
                        .monospacedDigit()
                    if let scheduled = time.scheduled {
                        Text(JourneyTimeText.compact(scheduled))
                            .font(.caption)
                            .monospacedDigit()
                            .strikethrough()
                    }
                }
                #if os(iOS) && !targetEnvironment(macCatalyst)
                .tripElement(isOrigin ? .departure : .arrival)
                .font(timeFont)
                #endif
                DelayMarker(display: time)
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    .tripElement(isOrigin ? .originDelay : .destinationDelay)
                    #endif
            }
            if let platform, platform >= 0 {
                PlatformBadge(number: platform)
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    .compositingGroup()
                    .tripDetailFade(expansion)
                    #endif
            }
        }
        .frame(
            maxWidth: .infinity,
            alignment: alignment == .center ? .center : alignment == .trailing ? .trailing : .leading)
    }

    /// The bare clock, or "Departure 10:35, scheduled 10:30, 5 min late" when
    /// an actual time was recorded against a schedule.
    private func spokenTime(
        role key: String, _ fallback: String, _ display: StopTimingStatus.TimeDisplay
    ) -> String {
        guard display.offsetMinutes != nil else {
            return StopTimingStatus.spokenClock(display.shown, localization: localization)
        }
        return StopTimingStatus.spoken(
            role: localization.countryText(key, fallback: fallback), display,
            localization: localization)
    }

    /// §10.2: one journey reads as one sentence, not as four labels.
    private func spokenSummary(_ start: String, _ end: String, _ elapsed: String?) -> String {
        var parts = [start]
        if let departure { parts.append(spokenTime(role: "popup.departure", "Departure", departure)) }
        if let originPlatform, originPlatform >= 0 { parts.append(localization.platformText(originPlatform)) }
        parts.append(end)
        if let arrival { parts.append(spokenTime(role: "popup.arrival", "Arrival", arrival)) }
        if let destinationPlatform, destinationPlatform >= 0 {
            parts.append(localization.platformText(destinationPlatform))
        }
        // Last, because it is the sentence's conclusion rather than one of its
        // facts: the reader has just been told both ends and both times.
        if let elapsed { parts.append(elapsed) }
        return parts.joined(separator: ", ")
    }

}

/// The small signed marker beside an actual time: "+5 min", "−3 min" or "On
/// time". The sign and an SF Symbol carry the meaning; colour only adds to it.
/// Draws nothing when there is no scheduled time to compare against.
struct DelayMarker: View {
    var display: StopTimingStatus.TimeDisplay
    var font: Font = .caption2

    @Environment(AppLocalization.self) private var localization

    var body: some View {
        if let text = StopTimingStatus.markerText(display, localization: localization) {
            HStack(spacing: RailSpacing.s2) {
                Image(systemName: StopTimingStatus.markerSymbol(display))
                Text(text).monospacedDigit()
            }
            .font(font.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize()
        }
    }

    private var tint: Color {
        if display.isLate { return .orange }
        if display.isEarly { return .blue }
        return .secondary
    }
}

struct PlatformBadge: View {
    @Environment(AppLocalization.self) private var localization
    let number: Int
    var compact = false

    var body: some View {
        Text(localization.platformText(number))
            .font((compact ? Font.caption2 : .caption).weight(.semibold))
            .foregroundStyle(RailPalette.detail)
            .padding(.horizontal, compact ? RailSpacing.s4 : RailSpacing.s8)
            .padding(.vertical, 2)
            .background(RailPalette.control, in: Capsule(style: .continuous))
            .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - §7.1 JourneySummary

/// Each list row is a single service. Statistics supplies its own surrounding block.
struct JourneySummaryRow: View {
    enum Surface { case list, inherited }
    @Environment(ItineraryStore.self) private var itineraries: ItineraryStore?
    let train: Train
    let isSelected: Bool
    let showsDate: Bool
    var surface: Surface = .list
    var isOverdue = false
    var previewsGroup = false

    @Environment(AppLocalization.self) private var localization
    @Environment(DisplaySettings.self) private var display: DisplaySettings?

    var body: some View {
        let translated = display?.showJourneyTranslations == true
        Group {
            if surface == .list {
                HStack(alignment: .center, spacing: RailSpacing.s12) {
                    RouteLogoSquare(train: train, side: RailSize.listLogo).tripElement(.logo)
                    VStack(alignment: .leading, spacing: RailSpacing.s4) {
                        listMetadata(translated ? JourneyTitle.cardName(localization.journeyDisplayTrain(train), showsTranslation: true) : nil)
                        timing
                    }
                }
                #if os(iOS) && !targetEnvironment(macCatalyst)
                .modifier(RideDetailContent.VisibleRow(train: train))
                #endif
                .padding(.vertical, RailSpacing.s12)
                .background {
                    if isSelected || isOverdue {
                        let tint = isOverdue ? Color.orange : RailPalette.accent
                        #if os(iOS) && !targetEnvironment(macCatalyst)
                        let shape = RoundedRectangle(cornerRadius: RailStyle.cardCornerRadius, style: .continuous)
                        #else
                        let shape = RoundedRectangle(cornerRadius: RailRadius.control, style: .continuous)
                        #endif
                        shape.fill(tint.opacity(0.12))
                            .overlay { shape.strokeBorder(tint.opacity(isOverdue ? 1 : 0.55), lineWidth: isOverdue ? 2 : 1) }
                            .padding(.horizontal, -RailSpacing.s8)
                            .transition(.opacity)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: RailSpacing.s8) {
                    HStack(spacing: RailSpacing.s12) {
                        RouteLogoSquare(train: train)
                        service(JourneyTitle.cardName(localization.journeyDisplayTrain(train), showsTranslation: translated))
                    }
                    timing
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .animation(RailMotion.crossfade, value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityValue(isOverdue
            ? Text(localization.text("ios.journey.overdue", fallback: "Overdue")) : Text(""))
    }

    private var timing: some View {
        RouteTimingView(
            origin: train.origin, destination: train.destination,
            departure: RideCardTimeText.departureDisplay(train.stops),
            arrival: RideCardTimeText.arrivalDisplay(train.stops),
            originCode: train.originStationCode, destinationCode: train.destinationStationCode,
            region: Region.resolved(train), usesSmallTimes: true, isListRow: surface == .list)
    }

    private func listMetadata(_ name: JourneyTitle.CardName?) -> some View {
        let date = train.date.flatMap { $0.isEmpty ? nil : $0 }
            ?? TripDateLabel.label(nil, .compact, language: localization.language)
        return VStack(alignment: .leading, spacing: RailSpacing.s2) {
            HStack(alignment: .firstTextBaseline, spacing: RailSpacing.s8) {
                if !previewsGroup && (train.visible == false || itineraries?.groupVisibility.includes(train) == false) {
                    Image(systemName: "eye.slash")
                }
                JourneyServiceFields(train: train)
                Spacer(minLength: 0)
                if showsDate {
                    Text(verbatim: date).monospacedDigit().fixedSize()
                        #if os(iOS) && !targetEnvironment(macCatalyst)
                        .tripElement(.date)
                        #endif
                        .layoutPriority(1)
                }
            }
            if let name, name.original != nil {
                Text(verbatim: name.primary)
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    .tripElement(.translation)
                    #endif
                    .railText(.tertiary)
            }
        }
        .font(.footnote)
        .foregroundStyle(RailPalette.detail)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func service(_ name: JourneyTitle.CardName) -> some View {
        let date = train.date.flatMap { $0.isEmpty ? nil : $0 } ?? Dates.undated
        return VStack(alignment: .leading, spacing: RailSpacing.s2) {
            let day = Text(verbatim: date).monospacedDigit()
            Text(verbatim: name.primary)
            if let original = name.original { Text(verbatim: "(\(original))").railText(.tertiary) }
            if showsDate && surface == .inherited { day }
        }
        .font(surface == .list ? .footnote.weight(.medium) : .subheadline.weight(.semibold))
        .foregroundStyle(RailPalette.detail)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - §7.6 QuietActionGroup

/// The one filled button, the quiet verbs beside it, and everything else in a
/// More menu.
///
/// The single-prominent-action rule of §3.1 is not enforced here by care: the
/// group takes `JourneyPresentation.primaryAction`, which is `Optional` and
/// singular, so there is no way to hand it two. An invalid edit draft resolves
/// to `nil` and the row correctly draws no filled button at all.
struct QuietActionGroup: View {
    var presentation: JourneyPresentation
    /// The selected-journey card keeps its controls on one scan line:
    /// primary, edit, then More. Other surfaces retain the stacked
    /// layout because their action sets are not constrained to those roles.
    var arrangesJourneyControlsInOneRow = false
    /// "Add note" for the selected trip. Present, it is the fifth control on
    /// the one-row layout (icon-only, after Edit) and a labelled button in the
    /// stacked layout, so the action is never lost at any text size.
    var addNote: (() -> Void)?
    var openGroups: (() -> Void)? = nil
    var perform: (JourneyPresentation.PrimaryAction) -> Void
    var performSecondary: (SecondaryAction) -> Void

    @Environment(AppLocalization.self) private var localization
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var actionButtonHeight: CGFloat? {
        arrangesJourneyControlsInOneRow ? SheetIconButton<Image>.visualSide : nil
    }

    var body: some View {
        let quiet = presentation.secondaryActions.filter(\.showsInQuietRow)
        let more = presentation.secondaryActions.filter { !$0.showsInQuietRow }

        if arrangesJourneyControlsInOneRow && !dynamicTypeSize.isAccessibilitySize {
            // One scan line where one scan line fits, and something legible
            // where it does not.
            //
            // The row itself is right; what was wrong is that it could not
            // FAIL. `journeyRowQuietButton` carried `minimumScaleFactor`, so
            // the arrangement reported that it fitted at any width by
            // shrinking its own text — which is why a 300-point landscape
            // sidebar (§4.3) drew 「聚焦」 and 「播放」 as half words instead
            // of falling back to something that fits. `ViewThatFits` can only
            // choose between candidates that state their true width, so the
            // shrink is gone and the fallbacks are real:
            //
            //   1. every control labelled, on one line
            //   2. the primary keeps a SHORT label — 経路 / Focus / 聚焦 — and
            //      the quiet verbs become the icons they already are next to
            //      編集, which is the degradation a system toolbar makes when
            //      it narrows
            //   3. COMPACT: the same short label with less padding, and the
            //      circles laid out at their 40-pt visual width with the 44-pt
            //      hit area extended into the gaps. Five controls in about
            //      262 pt for "Focus", so a 300-pt docked panel (~268 pt
            //      inside its insets) keeps the label
            //   4. last resort: the filled primary drops to its icon, so the
            //      row cannot overflow when a label is longer than candidate 3
            //      allows (フォーカス). The user's decision of 2026-11-15: the
            //      label goes only when no labelled candidate fits
            //
            // The extra action (Groups or Add Note) uses the same circle in each candidate.
            // There is deliberately no stacked candidate at these text
            // sizes. A stacked group in a 300-point landscape sidebar puts its
            // second row under the floating tab bar, so "it fitted" was true
            // of the layout and false of the screen — a fallback that hides
            // three of the four controls is worse than the crowding it was
            // avoiding. Candidate 4 is five fixed-width controls and always
            // fits; stacking belongs to the accessibility sizes below, where
            // the panel is tall and the tab bar is not over the content.
            ViewThatFits(in: .horizontal) {
                journeyControlRow(quiet, more: more, labelsQuietActions: true)
                journeyControlRow(
                    quiet, more: more, labelsQuietActions: false, shortPrimary: true)
                journeyControlRow(
                    quiet, more: more, labelsQuietActions: false, shortPrimary: true,
                    compact: true)
                journeyControlRow(
                    quiet, more: more, labelsQuietActions: false, shortPrimary: true,
                    compact: true, iconOnlyPrimary: true)
            }
        } else if arrangesJourneyControlsInOneRow {
            // An accessibility text size does not get a narrower font, it gets
            // the stacked layout. §10.1 asks the LAYOUT to follow the setting:
            // four controls cannot share a scan line at `accessibility5` at
            // any font this app is allowed to pick, so clamping the type here
            // would be answering a layout question by overruling the reader.
            stackedControls(quiet, more: more)
        } else {
            stackedControls(quiet, more: more)
        }
    }

    /// The component's original arrangement, and now also the last fallback
    /// for the one-row one.
    private func stackedControls(
        _ quiet: [SecondaryAction], more: [SecondaryAction]
    ) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.s8) {
            if let primary = presentation.primaryAction {
                primaryButton(primary)
            }
            if !quiet.isEmpty || !more.isEmpty || addNote != nil {
                quietRow(quiet, more: more)
            }
        }
    }

    /// The journey controls on one line: primary, edit, More.
    ///
    /// `labelsQuietActions` is the single knob between the two one-line
    /// candidates — with it the quiet verbs carry their words, without it they
    /// are icons. The primary keeps its label either way: §3.1 gives a surface
    /// one filled action, and an unlabelled one is a filled button that does
    /// not say what it does.
    private func journeyControlRow(
        _ quiet: [SecondaryAction], more: [SecondaryAction],
        labelsQuietActions: Bool, shortPrimary: Bool = false,
        compact: Bool = false, iconOnlyPrimary: Bool = false
    ) -> some View {
        HStack(spacing: RailSpacing.s8) {
            if let primary = presentation.primaryAction {
                if iconOnlyPrimary {
                    journeyRowIconPrimaryButton(primary)
                } else {
                    primaryButton(primary, short: shortPrimary, compact: compact)
                        .layoutPriority(1)
                }
            }
            ForEach(quiet, id: \.self) { action in
                if action == .edit || !labelsQuietActions {
                    journeyRowIconButton(action, compact: compact)
                } else {
                    quietButton(action, expands: false)
                        .layoutPriority(1)
                }
            }
            if let openGroups {
                Button(action: { [perform = openGroups] in RailTrace.mark("Button"); perform() }) { journeyRowIcon("folder", compact: compact) }
                    .buttonStyle(RailPressStyle())
                    .accessibilityLabel(Text(localization.text("ios.journeyGroup.title")))
                    .accessibilityIdentifier("rideGroups")
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    .modifier(GroupOrigin())
                    #endif
                    #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
                    .inspectBounds(control: true)
                    #endif
            } else if addNote != nil { journeyRowAddNoteButton(compact: compact) }
            if !more.isEmpty || (openGroups != nil && addNote != nil) {
                moreMenu(more) { journeyRowIcon("ellipsis", compact: compact) }
            }
        }
        // All circular commands occupy their actual 40-point visual bounds.
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func primaryButton(
        _ action: JourneyPresentation.PrimaryAction, short: Bool = false,
        compact: Bool = false
    ) -> some View {
        let appearance = action.appearance(localization)
        let title = short ? appearance.shortLabel : appearance.label
        return Button { RailTrace.mark("Button"); perform(action) } label: {
            Label(title, systemImage: appearance.systemImage)
                .font(.footnote.weight(.semibold)) // ui-token-ok: compact action label
                .lineLimit(1)
                // States its TRUE width. Without this the label truncates to
                // whatever it is offered, so the full-label candidate below
                // reported that it fitted a 300-point sidebar by cutting its
                // own verb in half — and `ViewThatFits`, told that the first
                // candidate fits, never reached the short one.
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 2)
        }
        // A compact visual button with a 44-point landing area (built into the style).
        // The action stays easy to hit without reading as a
        // full-width call-to-action that overwhelms the journey itself.
        .buttonStyle(
            compact
                ? .railPrimary(visualHeight: actionButtonHeight, horizontalPadding: 6)
                : .railPrimary(visualHeight: actionButtonHeight)
        )
        .accessibilityLabel(Text(appearance.label))
        // Which action this IS varies by state — 経路 / 聚焦 — and its
        // label is the reader's language on top of that, so a harness has no
        // string to look it up by. `ConsoleSweepTests` tried three English ones
        // and silently walked past the journey card on every non-English
        // simulator; the identifier is what the resolver's choice can be
        // reached through without naming it.
        .accessibilityIdentifier("journeyPrimaryAction")
    }

    @ViewBuilder
    private func quietRow(_ quiet: [SecondaryAction], more: [SecondaryAction]) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: RailSpacing.s8) {
                ForEach(quiet, id: \.self) { quietButton($0, multiline: true) }
                addNoteButton(multiline: true)
                if !more.isEmpty || (openGroups != nil && addNote != nil) { moreMenu(more) { SheetIconLabel(systemImage: "ellipsis") } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: RailSpacing.s8) {
                ForEach(quiet, id: \.self) { quietButton($0) }
                addNoteButton(multiline: false)
                if !more.isEmpty || (openGroups != nil && addNote != nil) { moreMenu(more) { SheetIconLabel(systemImage: "ellipsis") } }
            }
        }
    }

    private func quietButton(
        _ action: SecondaryAction, expands: Bool = true, multiline: Bool = false
    ) -> some View {
        let appearance = action.appearance(localization)
        return Button { RailTrace.mark("Button"); performSecondary(action) } label: {
            Label(appearance.label, systemImage: appearance.systemImage)
                .font(.footnote.weight(.semibold)) // ui-token-ok: compact action label
                .lineLimit(multiline ? nil : 1)
                .minimumScaleFactor(expands && !multiline ? 0.85 : 1)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: !expands, vertical: multiline)
                .padding(.horizontal, expands ? 0 : 2)
                .frame(maxWidth: expands ? .infinity : nil)
        }
        .buttonStyle(.railSecondary(visualHeight: actionButtonHeight))
        .accessibilityLabel(Text(appearance.label))
    }

    /// Last-resort primary: the same filled tint, the action's icon only, in a
    /// 40-pt circle with the 44-pt hit area like its neighbours. The full label
    /// stays as the accessibility label and the identifier is unchanged.
    private func journeyRowIconPrimaryButton(
        _ action: JourneyPresentation.PrimaryAction
    ) -> some View {
        let appearance = action.appearance(localization)
        return Button { RailTrace.mark("Button"); perform(action) } label: {
            Image(systemName: appearance.systemImage)
                .railGlyph(.control)
                .foregroundStyle(Color.white)
                .frame(
                    width: SheetIconButton<Image>.visualSide,
                    height: SheetIconButton<Image>.visualSide)
                .background(RailPalette.accent, in: Circle())
                .modifier(CompactHitArea(compact: true))
                .accessibilityHidden(true)
        }
        .buttonStyle(RailPressStyle())
        .accessibilityLabel(Text(appearance.label))
        .accessibilityIdentifier("journeyPrimaryAction")
    }

    private func journeyRowIconButton(
        _ action: SecondaryAction, compact: Bool = false
    ) -> some View {
        let appearance = action.appearance(localization)
        return Button {
            RailTrace.mark("Button")
            performSecondary(action)
        } label: {
            journeyRowIcon(appearance.systemImage, compact: compact)
                .accessibilityHidden(true)
        }
        .buttonStyle(RailPressStyle())
        .accessibilityLabel(Text(appearance.label))
        .accessibilityIdentifier(action == .edit ? "journeyMenuEdit" : "journeySecondary-\(action)")
        #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
        .inspectBounds(control: true)
        #endif
    }

    private var addNoteLabel: String { localization.text("ios.tripNotes.add") }

    /// The fifth circle of the one-row layout: same icon, size and press style
    /// as `journeyRowIconButton`. The identifier is the one the UI tests tap.
    private func journeyRowAddNoteButton(compact: Bool) -> some View {
        Button {
            RailTrace.mark("Button")
            addNote?()
        } label: {
            journeyRowIcon("exclamationmark.bubble", compact: compact)
                .accessibilityHidden(true)
        }
        .buttonStyle(RailPressStyle())
        .accessibilityLabel(Text(addNoteLabel))
        .accessibilityIdentifier("tripNotesAdd")
    }

    /// Stacked layouts have the room for the words, so the action keeps them.
    @ViewBuilder
    private func addNoteButton(multiline: Bool) -> some View {
        if let openGroups {
            Button(action: { [perform = openGroups] in RailTrace.mark("Button"); perform() }) {
                Label(localization.text("ios.journeyGroup.title"), systemImage: "folder")
            }
            .accessibilityIdentifier("rideGroups")
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .modifier(GroupOrigin())
            #endif
        } else if let addNote {
            Button(action: { [perform = addNote] in RailTrace.mark("Button"); perform() }) {
                Label(addNoteLabel, systemImage: "exclamationmark.bubble")
                    .font(.footnote.weight(.semibold)) // ui-token-ok: compact action label
                    .lineLimit(multiline ? nil : 1)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: multiline)
            }
            .buttonStyle(.railSecondary(visualHeight: actionButtonHeight))
            .accessibilityLabel(Text(addNoteLabel))
            .accessibilityIdentifier("tripNotesAdd")
        }
    }

    /// Icon-only menu controls share the header's compact visual size. Accent-coloured glyphs match the quiet
    /// buttons while the neutral fill keeps the primary action unique.
    private func journeyRowIcon(_ systemImage: String, compact: Bool = false) -> some View {
        Image(systemName: systemImage)
            // A fixed point size, not `.subheadline`. A text style scales with
            // Dynamic Type and this glyph lives in a 40-point circle that does
            // not, so at an accessibility size the icon grew straight out of
            // its own shape. `MapControlBar.ControlButton` fixes its glyph for
            // exactly this reason: a control's meaning and its 40-point frame
            // do not get clearer by doubling the mark inside it.
            .railGlyph(.control)
            .foregroundStyle(.tint)
            .frame(
                width: SheetIconButton<Image>.visualSide,
                height: SheetIconButton<Image>.visualSide)
            .railMenuControlSurface(in: Circle())
            .modifier(CompactHitArea(compact: compact))
    }

    /// The one "More" menu, in both its circle (the one-row layout) and its
    /// sheet-icon (the stacked layout) dress. The press style is the same as
    /// `journeyRowIconButton` beside the circle — things that look alike have
    /// to behave alike, or the row teaches the reader that its own controls
    /// are inconsistent.
    private func moreMenu<LabelView: View>(
        _ actions: [SecondaryAction], @ViewBuilder label: () -> LabelView
    ) -> some View {
        Menu {
            if openGroups != nil, let addNote {
                Button(action: { [perform = addNote] in RailTrace.mark("Button"); perform() }) { Label(addNoteLabel, systemImage: "exclamationmark.bubble") }
                    .accessibilityIdentifier("tripNotesAdd")
            }
            menuItems(actions)
        } label: {
            label()
        }.railTraceTap("Menu")
        .buttonStyle(RailPressStyle())
        .accessibilityLabel(
            Text(localization.countryText("ios.journey.moreActions", fallback: "More")))
        .accessibilityIdentifier("journeyMoreActions")
    }

    @ViewBuilder
    private func menuItems(_ actions: [SecondaryAction]) -> some View {
        // §5.2: destructive last, and with the role, so the system draws it
        // the way readers already expect a delete to be drawn.
        ForEach(actions.filter { !$0.appearance(localization).isDestructive }, id: \.self) {
            menuButton($0)
        }
        let destructive = actions.filter { $0.appearance(localization).isDestructive }
        if !destructive.isEmpty {
            Divider()
            ForEach(destructive, id: \.self) { menuButton($0) }
        }
    }

    private func menuButton(_ action: SecondaryAction) -> some View {
        let appearance = action.appearance(localization)
        return Button(role: appearance.isDestructive ? .destructive : nil) {
            RailTrace.mark("Button")
            performSecondary(action)
        } label: {
            Label(appearance.label, systemImage: appearance.systemImage)
        }
        .accessibilityIdentifier("journeySecondary-\(action)")
    }
}

// MARK: - what a compact summary shows of a resolved surface

extension JourneyPresentation {

    /// The state a Hero amplifies (§5.2), or `nil` when there is nothing to
    /// explain.
    ///
    /// The test is structural rather than a second priority chain: the resolver
    /// returns a *record value* title (the train number, `key == nil`) exactly
    /// when the surface is about the journey itself, and a catalog key when it
    /// is about something that happened to it. So a healthy journey can never
    /// grow a badge here — §7.5's "`resolved`、`normal` 之类成功状态不应在每个
    /// 卡片永久显示" holds without this view knowing what `resolved` is.
    var heroStatus: StatusPresentation? {
        guard title.key != nil else { return nil }
        return StatusPresentation(title: title, tone: status?.tone ?? .neutral)
    }

    /// The same state, as a dense list row shows it — which is not always.
    ///
    /// While the route store is working, EVERY journey is in the same
    /// preparing/resolving state at once, and two hundred identical grey pills
    /// carry no information the workspace's own progress line does not carry
    /// once. §7.5 asks a badge to appear "只在状态对决策有帮助时".
    ///
    /// The filter is again structural, not a second chain: the resolver leaves
    /// `primaryAction` empty exactly for the states where there is nothing for
    /// the reader to do yet (§13.2 — offering "Rebuild" against a solve already
    /// running is a second answer to one question). So a neutral state with no
    /// action is the transient one, and everything else — hidden,
    /// needs review, unavailable — still says so in the row.
    var summaryStatus: StatusPresentation? {
        guard let hero = heroStatus else { return nil }
        guard hero.tone != .neutral || primaryAction != nil else { return nil }
        return hero
    }
}

/// The landing area of a 40-pt circle in the journey control row. Normally the
/// layout frame is 44 pt. In the compact candidate the layout frame is the
/// 40-pt visual and the hit shape extends 2 pt on every side into the 8-pt
/// gaps, so the tappable size stays 44 pt (`WorkspaceMenuMetrics.touchSide`)
/// while five controls take less width.
private struct CompactHitArea: ViewModifier {
    var compact: Bool

    func body(content: Content) -> some View {
        if compact {
            let outset = (WorkspaceMenuMetrics.touchSide - SheetIconButton<Image>.visualSide) / 2
            content
                .frame(
                    width: SheetIconButton<Image>.visualSide,
                    height: SheetIconButton<Image>.visualSide)
                .contentShape(Rectangle().inset(by: -outset))
        } else {
            content
                .frame(minWidth: WorkspaceMenuMetrics.touchSide,
                       minHeight: WorkspaceMenuMetrics.touchSide)
                .contentShape(.rect)
        }
    }
}

extension AppLocalization {
    func journeyDisplayTrain(_ train: Train) -> Train {
        guard let type = train.trainType, TripDraftModel.serviceTypes.contains(type) else { return train }
        var display = train
        display.trainType = text("ios.editor.serviceType.\(type)")
        return display
    }
}

/// Keep the train class, running number and name in the same order in both
/// places, including records whose number was parsed from a trailing code.
struct JourneyServiceFields: View {
    @Environment(AppLocalization.self) private var localization
    let train: Train

    var body: some View {
        let fields = JourneyTitle.listService(localization.journeyDisplayTrain(train))
        let singleRow = HStack(alignment: .firstTextBaseline, spacing: RailSpacing.s8) {
            #if os(iOS) && !targetEnvironment(macCatalyst)
            serviceIdentity(fields.type, fields.number)
            if !fields.name.isEmpty { Text(verbatim: fields.name).tripElement(.title) }
            #else
            identity(type: fields.type, number: fields.number)
            if !fields.name.isEmpty { Text(verbatim: fields.name) }
            #endif
        }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        ViewThatFits(in: .horizontal) {
            singleRow.fixedSize()
            // Wrap the whole name to the leading edge instead of squeezing
            // it beside the code and leaving a suffix in a narrow column.
            if !fields.name.isEmpty && (!fields.type.isEmpty || !fields.number.isEmpty) {
                VStack(alignment: .leading, spacing: RailSpacing.s2) {
                    serviceIdentity(fields.type, fields.number)
                    Text(verbatim: fields.name).tripElement(.title)
                }
                .lineLimit(1)
                .fixedSize()
            }
            Text(verbatim: [fields.type, fields.number, fields.name]
                .filter { !$0.isEmpty }.joined(separator: "  "))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .tripElement(.title)
        }
        #else
        singleRow.tripElement(.title)
        #endif
    }

    #if os(iOS) && !targetEnvironment(macCatalyst)
    @ViewBuilder private func serviceIdentity(_ type: String, _ number: String) -> some View {
        if !type.isEmpty || !number.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: RailSpacing.s8) {
                identity(type: type, number: number)
            }
            .tripElement(.service)
        }
    }
    #endif

    @ViewBuilder private func identity(type: String, number: String) -> some View {
        if !type.isEmpty {
            Text(verbatim: type).fontWeight(.medium)
        }
        if !number.isEmpty {
            Text(verbatim: number).fontWeight(.semibold).monospacedDigit()
                .foregroundStyle(.primary)
        }
    }
}
