import RailPresentation
import SwiftUI

/// How much of the panel is showing.
///
/// Named rather than measured, because the content is written against these
/// three states: at `.compact` a card shows only enough to say what it is, at
/// `.medium` it shows its body, at `.expanded` it takes the window. Content
/// that branches on a raw height ends up with a different answer on every
/// device; content that branches on a stage does not.
enum SheetStage: Int, CaseIterable, Comparable {
    case compact
    case medium
    case expanded

    static func < (lhs: SheetStage, rhs: SheetStage) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The same stop, in the vocabulary §4.3 gives the reader.
    ///
    /// Two names for three states looks like duplication and is not. This enum
    /// keys *measurements* — `compactChrome`, `mediumHeight`, the detent
    /// dictionary — and its cases are named for what the CONTENT does at each
    /// one. `PanelDetent` is what the interface SAYS, it is shared with the web
    /// app, and it is what the release physics are written against. Renaming
    /// the cases here would have renamed a measurement key to a user-facing
    /// word; keeping two names and one mapping is what makes the boundary
    /// visible.
    var detent: PanelDetent {
        switch self {
        case .compact: .docked
        case .medium: .half
        case .expanded: .full
        }
    }

    init(_ detent: PanelDetent) {
        switch detent {
        case .docked: self = .compact
        case .half: self = .medium
        case .full: self = .expanded
        }
    }

    /// What a tap on the grabber advances to. Wraps, so the control is never
    /// inert — see ``PanelDetent/next``.
    var next: SheetStage { SheetStage(detent.next) }
    var higher: SheetStage { SheetStage(detent.higher) }
    var lower: SheetStage { SheetStage(detent.lower) }
}

extension View {
    /// Keeps a covered card mounted while taking it out of the reader's way.
    ///
    /// Deliberately *not* `frame(maxHeight: 0)`, which is how this is usually
    /// written: the panel states its own height, so nothing here contributes
    /// to layout anyway, and proposing zero height to a covered `ScrollView`
    /// is what loses its offset. Hidden, inert, unspoken — and unchanged.
    ///
    /// ## The swap is a single frame, on purpose
    ///
    /// Both layers draw straight onto the panel's surface and neither carries
    /// a background of its own, so any interval in which both are partly
    /// visible is an interval in which the reader is looking at two sets of
    /// text through one another. A cross-fade between them IS that interval —
    /// it was 0.16 seconds here, short enough to pass for a flicker and long
    /// enough to look like one, and slowing it down only made the double
    /// exposure legible.
    ///
    /// So the layers do not animate at all: `nil` rather than no modifier,
    /// which also stops a `withAnimation` around the selection from putting
    /// the fade back on the layer that is leaving. The motion belongs to the
    /// card that ARRIVES, over its own content, where there is nothing behind
    /// it to show through — see ``ArrivingJourneyCard``.
    func residentLayer(isTop: Bool) -> some View {
        self
            #if os(iOS) && !targetEnvironment(macCatalyst)
            // Native scroll children can otherwise remain accessibility
            // targets behind an editor, note or nested details page.
            .accessibilityElement(children: .contain)
            #endif
            .opacity(isTop ? 1 : 0)
            .allowsHitTesting(isTop)
            .accessibilityHidden(!isTop)
            .animation(nil, value: isTop)
    }
}

/// The journey card, settling into the place the list just left.
///
/// ## Why this is a view with state, and not a transition
///
/// The obvious spelling of an arrival is a `.transition` on the card, or an
/// offset on the layer that holds it. Neither works here, and the reason is
/// the same for both: `ridesList` is mounted before the reader taps a row and
/// after it, so anything the LIST layer animates has a previous value to
/// travel from — but the card is built when a journey is selected and taken
/// down when it is not. On the frame it arrives, every value it has is being
/// created at its resting state. Measured over a slowed-down handover, the
/// list moved and the card simply appeared, fully drawn, in one frame.
///
/// So the arrival is driven by state that changes AFTER the card is mounted.
/// `settled` is `false` for exactly one rendered frame — the card is laid out
/// where it belongs and drawn slightly small, slightly low and invisible —
/// and then `task` springs it to its resting state. That is a transaction
/// like any other, with a before and an after, which is the one thing an
/// insertion cannot give.
///
/// Rising rather than sliding in from a side, because the row it came from
/// was below it in the same panel; scaling from `.top` rather than the
/// middle, because the header is the part that has to look planted while the
/// rest of the card is still on its way.
///
/// There is no matching departure. Closing the card puts the reader back on a
/// list that is ALREADY drawn underneath it, so a card animating out is a
/// card the list is read through for the length of the animation — the one
/// thing this arrangement cannot afford. Going in is a movement; coming back
/// is a cut.
///
/// Changing journey is going in again. The caller keys this view to the
/// journey's id, so a second selection takes the first card down in the same
/// frame and mounts a fresh one that arrives the same way — over a panel
/// with nothing else drawn on it, since the list is under the card, not
/// beside it. Nothing here can tell a first selection from a switch, and
/// nothing needs to. The one exception is the caller's as well: while the
/// transport is on screen it keeps a single identity through the run's
/// hand-offs, so the card arrives when the run begins and when it is
/// stopped, not at every journey in between.
struct ArrivingJourneyCard<Content: View>: View {
    /// §9.4: less motion means the card fades into place from where it
    /// belongs, rather than travelling or growing there.
    var reduceMotion: Bool
    @ViewBuilder var content: Content

    @State private var settled = false

    var body: some View {
        content
            .scaleEffect(scale, anchor: .top)
            .offset(y: rise)
            #if os(iOS) && !targetEnvironment(macCatalyst)
            // The source list is already hidden for non-row presentations.
            // Keep the incoming content legible from its first frame.
            .opacity(settled ? 1 : 0.82)
            #else
            .opacity(settled ? 1 : 0)
            #endif
            .task {
                withAnimation(
                    RailMotion.animation(RailMotion.card, reduceMotion: reduceMotion)
                ) {
                    settled = true
                }
            }
    }

    private var scale: CGFloat {
        settled || reduceMotion ? 1 : RailMotion.arrivalScale
    }

    private var rise: CGFloat {
        settled || reduceMotion ? 0 : RailMotion.arrivalRise
    }
}

// MARK: - shared card furniture, and what used to sit above it
//
// The hand-drawn panel that lived here is gone: `RideSheetMetrics` (three
// measured stops, `dragging`, the rubber band), `SheetHandle` and
// `railSheetSurface()` were the geometry, gesture and material of a panel this
// app drew itself, and §9.5.6 replaced all three with one resident system
// Sheet — which owns detents, direction, predicted endpoint, velocity handoff,
// boundary resistance and the iOS 26 morph to edge-to-edge (see
// `BottomChrome.swift`). They had no callers left, and leaving them meant the
// question "where is this app's panel physics written" had two answers that
// disagreed; `PanelDetentResolver` still holds the shared arithmetic in
// RailPresentation, where the web app and its tests read it.
//
// `SheetCompactHeightKey` and `compactChromeProbe` went with them: nothing
// read the preference, and `RideCard` was still rendering a hidden second copy
// of its own header on every layout pass to publish it. What they were built
// to do — measure the collapsed stop rather than guess it — is done now by
// `BottomChromeMetrics.compactRow`, from the reader's text size.


/// A round icon button in a card's top row.
///
/// The glyph sits on a compact circle inside a full touch target.
struct SheetIconButton<Label: View>: View {
    var accessibilityLabel: Text
    var action: () -> Void
    @ViewBuilder var label: Label

    static var visualSide: CGFloat { RailSize.compactControl }

    // Compact glyphs share the menu's visual size and 44-point hit target.

    var body: some View {
        Button(action: { [perform = action] in RailTrace.mark("Button"); perform() }) {
            label
                .railGlyph(.control)
                .foregroundStyle(Color.primary)
                .frame(width: Self.visualSide, height: Self.visualSide)
                .railMenuControlSurface(in: Circle())
                .railMinimumTouchTarget()
                .accessibilityHidden(true)
        }
        .buttonStyle(RailPressStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

extension SheetIconButton where Label == Image {
    init(systemImage: String, accessibilityLabel: Text, action: @escaping () -> Void) {
        self.init(accessibilityLabel: accessibilityLabel, action: action) {
            Image(systemName: systemImage)
        }
    }
}

/// Popup menus share the same compact close command as their other actions.
struct SheetCloseButton: View {
    var accessibilityLabel: Text
    var action: () -> Void

    var body: some View {
        SheetIconButton(systemImage: "xmark", accessibilityLabel: accessibilityLabel, action: action)
            .keyboardShortcut(.cancelAction)
    }
}

/// The same shape as ``SheetIconButton`` for things that open a menu, which
/// cannot be expressed as a `Button`'s action.
///
/// ## `isActive`, and what it is for
///
/// A scope control drawn as a glyph does not say what its value is. The two
/// scope buttons in the panel header — the date filter and the region — used
/// to be capsules wide enough to spell theirs, and the round shape the reader
/// asked for cannot. So the button states the one thing that cannot be
/// recovered by opening it: whether the scope is NARROWED at all.
///
/// The tint role is §6.2's — "可点击、选中、当前路线" — and a filter the reader
/// has switched on is the selected case of it. Off, nothing changes: an
/// unfiltered scope is the ordinary state and must not read as a badge.
/// The active SF Symbol badge keeps that state visible without relying on hue.
struct SheetIconLabel: View {
    var systemImage: String
    /// Whether the control this labels is currently narrowing something.
    var isActive: Bool = false
    /// How many hidden choices the control holds (the trip filter's badge).
    var badge: Int = 0

    var body: some View {
        Image(systemName: systemImage)
            .railGlyph(.control)
            .railSymbolChange()
            .foregroundStyle(isActive ? AnyShapeStyle(RailPalette.accent) : AnyShapeStyle(Color.primary))
            .frame(width: SheetIconButton<Image>.visualSide, height: SheetIconButton<Image>.visualSide)
            .railMenuControlSurface(in: Circle(), isActive: isActive)
            .overlay(alignment: .bottomTrailing) {
                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold)) // ui-token-ok: status checkmark badge on a compact circle
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, RailPalette.accent)
                        .offset(x: 3, y: 3)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text(badge, format: .number)
                        .font(.system(size: 11, weight: .bold)) // ui-token-ok: numeric badge on a compact circle
                        .monospacedDigit()
                        .railNumberChange(badge)
                        .foregroundStyle(.white)
                        .padding(.horizontal, RailSpacing.s4)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(RailPalette.accent, in: Capsule())
                        .offset(x: 4, y: -4)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .animation(RailMotion.crossfade, value: isActive)
            .railMinimumTouchTarget()
    }
}

/// Shared hierarchy for map popup menus: identity first, round commands at
/// the trailing edge, and scrolling detail beneath the fixed header.
struct PopupMenuHeader<Actions: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var actions: () -> Actions
    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = WorkspaceMenuMetrics.titleSize

    var body: some View {
        HStack(alignment: .center, spacing: WorkspaceMenuMetrics.titleActionSpacing) {
            VStack(alignment: .leading, spacing: WorkspaceMenuMetrics.subtitleSpacing) {
                Text(title)
                    .font(.system(size: titleSize, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).railText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: WorkspaceMenuMetrics.actionSpacing) { actions() }
        }
        .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
        .padding(.top, WorkspaceMenuMetrics.topInset)
        .padding(.bottom, WorkspaceMenuMetrics.bottomInset)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Trip list → ride card

enum TripElement: Hashable, Sendable {
    case row, logo, title
    #if os(iOS) && !targetEnvironment(macCatalyst)
    case date, translation, service, origin, destination, departure, arrival
    case arrow, duration, originDelay, destinationDelay
    #endif
}

struct TripRowSnapshot: Sendable {
    let frames: [TripElement: CGRect]
}

/// Only the row tracks scrolling. Its labels are measured locally, so scrolling
/// a long list doesn't publish a new set of frames to the workspace every tick.
@MainActor final class TripRowMeasurements {
    let space = UUID()
    #if os(iOS) && !targetEnvironment(macCatalyst)
    var detail: RideDetailContent.RowJob?
    #endif
    var row = CGRect.zero
    var labels: [TripElement: CGRect] = [:]

    func snapshot() -> TripRowSnapshot {
        var result = labels.mapValues { $0.offsetBy(dx: row.minX, dy: row.minY) }
        result[.row] = row
        return TripRowSnapshot(frames: result)
    }
}

enum TripExpansion: Sendable {
    case idle
    case measuring(TripRowMeasurements)
    #if os(iOS) && !targetEnvironment(macCatalyst)
    case card(TripCardMotion)
    #else
    case card(TripRowSnapshot, phase: TripCardMotion.Phase, detailsReady: Bool)
    #endif

    @MainActor var detailsReady: Bool {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if case .card(let motion) = self { return motion.detailsReady }
        #else
        if case .card(_, _, let ready) = self { return ready }
        #endif
        return true
    }

    @MainActor var showsDetails: Bool {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if case .card(let motion) = self { return motion.phase.open }
        #else
        if case .card(_, let phase, _) = self { return phase.open }
        #endif
        return true
    }
}

extension EnvironmentValues {
    @Entry var tripExpansion: TripExpansion = .idle
    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Entry var tripDetailTravel: CGFloat = 0
    #endif
}

private struct TripElementMotion: ViewModifier {
    let element: TripElement
    @Environment(\.tripExpansion) private var expansion

    @ViewBuilder func body(content: Content) -> some View {
        switch expansion {
        case .measuring(let measurements):
            let space = measurements.space
            content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: {
                #if os(iOS) && !targetEnvironment(macCatalyst)
                measurements.labels[element] = $0.isEmpty ? nil : $0
                #else
                measurements.labels[element] = $0
                #endif
            }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        case .card(let motion):
            if let source = motion.snapshot.frames[element], !source.isEmpty {
                content.modifier(TripLabelFlight(element: element, source: source,
                    progress: motion.progress))
            } else {
                content.tripDetailFade(expansion)
            }
        #else
        case .card(let snapshot, let phase, _):
            moving(content, snapshot: snapshot, progress: phase.open ? 1 : 0)
        #endif
        case .idle:
            content
        }
    }

    #if !os(iOS) || targetEnvironment(macCatalyst)
    private func moving(_ content: Content, snapshot: TripRowSnapshot, progress: CGFloat) -> some View {
        let start = snapshot.frames[element]
        let rest = 1 - progress
        return content.visualEffect { view, proxy in
            let target = proxy.frame(in: .global)
            let source = start ?? target
            let scale = min(source.width / max(target.width, 1), source.height / max(target.height, 1))
            return view.scaleEffect(1 + (scale - 1) * rest)
                .offset(x: (source.midX - target.midX) * rest, y: (source.midY - target.midY) * rest)
        }
    }
    #endif
}

#if os(iOS) && !targetEnvironment(macCatalyst)
/// Keep both text layouts fixed. Their glyphs travel about the same center
/// while the spring blends the original weight and color into the detail style.
private struct TripLabelFlight: ViewModifier {
    let element: TripElement
    let source: CGRect
    let progress: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        switch element {
        case .title, .service, .translation, .date, .departure, .arrival, .origin, .destination:
            let scale = typeScale
            content
                .scaleEffect(scale + (1 - scale) * progress)
                .opacity(progress)
                .overlay {
                    rowLabel(content)
                        .frame(width: source.width, height: source.height)
                        .scaleEffect(1 + (1 / scale - 1) * progress)
                        .opacity(1 - progress)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .modifier(Travel(source: source, date: element == .date, progress: progress))
        default:
            let start = source
            let rest = 1 - progress
            content.visualEffect { view, proxy in
                let end = proxy.frame(in: .global)
                let ratio = min(start.width / max(1, end.width), start.height / max(1, end.height))
                return view.scaleEffect(1 + (ratio - 1) * rest)
                    .offset(x: (start.midX - end.midX) * rest, y: (start.midY - end.midY) * rest)
            }
        }
    }

    private var typeScale: CGFloat {
        let styles: (UIFont.TextStyle, UIFont.TextStyle)
        switch element {
        case .title, .service: styles = (.footnote, .headline)
        case .translation: styles = (.caption1, .subheadline)
        case .date: styles = (.footnote, .subheadline)
        case .departure, .arrival: styles = (.subheadline, .title3)
        default: return 1
        }
        return AppTypographyPolicy.preferredFont(forTextStyle: styles.0).pointSize
            / AppTypographyPolicy.preferredFont(forTextStyle: styles.1).pointSize
    }

    @ViewBuilder private func rowLabel(_ content: Content) -> some View {
        switch element {
        case .title, .service, .date:
            content.font(.footnote).foregroundStyle(RailPalette.detail)
        case .translation:
            content.railText(.tertiary)
        case .departure, .arrival:
            content.font(.subheadline.weight(.medium))
        default:
            content.multilineTextAlignment(element == .origin ? .leading : .trailing)
        }
    }

    // Only the date takes a curved path, below the train name.
    private struct Travel: ViewModifier {
        let source: CGRect
        let date: Bool
        let progress: CGFloat

        func body(content: Content) -> some View {
            if date {
                content.modifier(DatePath(source: source, progress: progress))
            } else {
                let start = source, rest = 1 - progress
                content.visualEffect { view, proxy in
                    let target = proxy.frame(in: .global)
                    return view.offset(x: (start.midX - target.midX) * rest,
                                       y: (start.midY - target.midY) * rest)
                }
            }
        }
    }

    private nonisolated struct DatePath: ViewModifier, Animatable {
        let source: CGRect
        var progress: CGFloat
        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            let t = min(1, max(0, progress))
            let source = source
            return content.visualEffect { view, proxy in
                let target = proxy.frame(in: .global)
                return view.offset(x: (source.midX - target.midX) * (1 - t * t),
                                   y: (source.midY - target.midY + 2 * source.height * t) * (1 - t))
            }
        }
    }
}
#endif

private struct TripDetailFade: ViewModifier {
    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Environment(\.tripDetailTravel) private var travel
    #endif
    let expansion: TripExpansion
    func body(content: Content) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let opacity: CGFloat
        if case .card(let motion) = expansion { opacity = motion.progress }
        else { opacity = 1 }
        let active = expansion.detailsReady && opacity == 1
        return content
            .opacity(opacity)
            .offset(y: travel * (1 - opacity))
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
        #else
        let visible = expansion.showsDetails
        return content.animation(RailMotion.crossfade.delay(visible ? 0.12 : 0)) {
            $0.opacity(visible ? 1 : 0)
        }
        #endif
    }
}

extension View {
    /// Keep the trailing dismissal target responsive during the spring.
    @ViewBuilder func tripHeaderActions(_ expansion: TripExpansion) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if case .card(let motion) = expansion {
            let active = motion.phase.open
            self.opacity(motion.progress)
                .allowsHitTesting(active)
                .accessibilityHidden(!active)
        } else { self }
        #else
        tripDetailFade(expansion)
        #endif
    }

    /// Only opacity changes. Don't pass the card's spring into the timeline.
    func tripDetailFade(_ expansion: TripExpansion) -> some View {
        modifier(TripDetailFade(expansion: expansion))
    }

    func tripElement(_ element: TripElement) -> some View {
        modifier(TripElementMotion(element: element))
    }
}

/// Animate the path rather than resizing a stack of views on every frame.
/// The list uses the same path with an even-odd fill to cut out the card.
private nonisolated struct TripCardPath: Shape {
    let start: CGRect
    let inverse: Bool
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in bounds: CGRect) -> Path {
        let t = min(1, max(0, progress))
        let rest = 1 - t
        let rect = CGRect(x: start.minX * rest + bounds.minX * t,
                          y: start.minY * rest + bounds.minY * t,
                          width: start.width * rest + bounds.width * t,
                          height: start.height * rest + bounds.height * t)
        var path = Path()
        if inverse { path.addRect(bounds) }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let radius = RailStyle.cardCornerRadius * rest
        #else
        let radius = RailRadius.control * rest
        #endif
        path.addRoundedRect(in: rect, cornerSize: CGSize(width: radius, height: radius),
                            style: .continuous)
        return path
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
/// A visible inline timeline holds the source row until its actual data is
/// ready. Cards without a timeline (including compact panels) need no wait.
struct TripTimelinePending: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        let pending = nextValue()
        value = value || pending
    }
}

/// Hand off at the row itself, including when a swipe reverses. Only the
/// lightweight masks interpolate, never the scroll view or its station rows.
private nonisolated struct TripHandoffMask: View, Animatable {
    let motion: TripCardMotion
    let returning: Bool
    let start: CGRect
    let inverse: Bool
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        // Crossfade the two matching row layouts near the landing,
        // including the final subpixel travel of a long return.
        let travel = max(abs(start.minY), abs(start.minX), start.height, 1)
        let amount = min(1, max(0, progress * travel / RailSpacing.s4))
        TripCardPath(start: start, inverse: inverse, progress: progress)
            .fill(.white, style: FillStyle(eoFill: inverse))
            .opacity(inverse ? 1 : amount)
            .background {
                if inverse { Color.white.opacity(1 - amount) }
            }
            // A retargeted spring can settle visually without SwiftUI
            // delivering its transaction completion. Observe the actual mask.
            .onChange(of: returning && progress * travel < 0.25) { _, landed in
                if landed && !inverse {
                    Task { @MainActor in motion.finishReturn() }
                }
            }
    }
}
#endif

private struct TripCardSurface: View {
    let row: CGRect
    let mask: Bool
    var inverse = false
    let motion: TripCardMotion

    var body: some View {
        GeometryReader { proxy in
            let progress = motion.progress
            let bounds = proxy.frame(in: .global)
            let start = row.offsetBy(dx: -bounds.minX, dy: -bounds.minY).insetBy(dx: -RailSpacing.s8, dy: 0)
            let shape = TripCardPath(start: start, inverse: inverse, progress: progress)
            if mask {
                #if os(iOS) && !targetEnvironment(macCatalyst)
                TripHandoffMask(motion: motion, returning: motion.phase == .closing,
                                start: start, inverse: inverse, progress: progress)
                #else
                shape.fill(.white, style: FillStyle(eoFill: inverse))
                #endif
            } else {
                shape.fill(Color.primary.opacity(0.07))
                    .overlay { shape.stroke(Color.primary.opacity(0.24), lineWidth: 1) }
                    .opacity(1 - progress)
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    // Both endpoints are borderless. Fade out the moving
                    // outline before handing the source back to the list.
                    .opacity(progress)
                    #endif
            }
        }
        .allowsHitTesting(false)
    }
}

/// One driver for the resident list cutout, the card border, logo, date and title.
/// Keep the expanded state mounted so a close can reverse even mid-spring.
@MainActor @Observable final class TripCardMotion {
    enum Phase: Sendable {
        case initial, opening, expanded, closing
        var open: Bool { self == .opening || self == .expanded }
    }

    let id: String
    let measurements: TripRowMeasurements
    #if os(iOS) && !targetEnvironment(macCatalyst)
    let initialDetail: RideDetailContent.RowJob?
    #endif
    private(set) var snapshot: TripRowSnapshot
    private(set) var phase = Phase.initial
    private(set) var slidingOut = false
    // Enable interaction once the opening spring finishes.
    private(set) var detailsReady = false

    init(id: String, row: TripRowMeasurements) {
        self.id = id
        measurements = row
        #if os(iOS) && !targetEnvironment(macCatalyst)
        initialDetail = row.detail
        #endif
        snapshot = row.snapshot()
    }

    #if os(iOS) && !targetEnvironment(macCatalyst)
    @ObservationIgnored private var onReturn: (@MainActor () -> Void)?

    func finishReturn() {
        guard phase == .closing, let completion = onReturn else { return }
        onReturn = nil
        #if DEBUG
        meter.finish()
        #endif
        completion()
    }

    var progress: CGFloat { phase.open ? 1 : 0 }
    #if DEBUG
    @ObservationIgnored private let meter = CardFrameWindow()
    #endif
    #else
    var progress: CGFloat { phase.open ? 1 : 0 }
    #endif

    func expand() {
        guard phase == .initial else { return }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        #if DEBUG
        meter.begin("open")
        #endif
        let spring = JTMMotion.speed(RailMotion.tripCard)
        #else
        let spring = RailMotion.card
        #endif
        withAnimation(spring, completionCriteria: .logicallyComplete) {
            phase = .opening
            #if DEBUG
            RailEvents.record(.menu, "opening")
            #endif
        } completion: {
            guard self.phase == .opening else { return }
            self.phase = .expanded
            #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
            self.meter.finish()
            RailEvents.record(.menu, "expanded")
            #endif
            self.detailsReady = true
        }
    }

    func close(slide: Bool = false, completion: @escaping @MainActor () -> Void) {
        guard !slidingOut else { return }
        if slide, phase.open {
            // Keep the live card mounted until the slide finishes. Changing
            // the native detents can discard a SwiftUI removal transition.
            withAnimation(RailMotion.cardReturn, completionCriteria: .logicallyComplete) {
                slidingOut = true
            } completion: {
                completion()
            }
            return
        }
        guard phase != .closing else { return }
        // A resizable dock can move while its list is hidden. Resolve the
        // return frames at dismissal and freeze them for the entire spring.
        if !measurements.row.isEmpty {
            let target = measurements.snapshot()
            if target.frames != snapshot.frames { snapshot = target }
        }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        onReturn = completion
        #if DEBUG
        meter.begin("close")
        #endif
        let spring = JTMMotion.speed(RailMotion.cardReturn)
        #else
        let spring = RailMotion.cardReturn
        #endif
        // The complementary masks have returned the row at perceptual
        // completion. Avoid blocking taps for the spring's invisible tail.
        withAnimation(spring, completionCriteria: .logicallyComplete) {
            phase = .closing
            #if DEBUG
            RailEvents.record(.menu, "closing")
            #endif
        } completion: {
            #if os(iOS) && !targetEnvironment(macCatalyst)
            self.finishReturn()
            #else
            completion()
            #endif
        }
    }
}

/// Reveal the original list around the shrinking card, without ever drawing
/// a second copy of the selected row behind the moving title.
struct TripListLayer: ViewModifier {
    let isTop: Bool
    let motion: TripCardMotion?

    @Environment(\.railOnDockSurface) private var docked

    func body(content: Content) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        layer(content)
        #else
        if docked { layer(content) } else { content }
        #endif
    }

    private func layer(_ content: Content) -> some View {
        content
            .residentLayer(isTop: isTop || motion != nil)
            .allowsHitTesting(isTop)
            .accessibilityHidden(!isTop)
            .mask {
                if let motion, let row = motion.snapshot.frames[.row] {
                    TripCardSurface(row: row, mask: true, inverse: true, motion: motion)
                        .background(Color.white.opacity(motion.slidingOut ? 1 : 0))
                        .ignoresSafeArea(.container, edges: docked ? [] : .bottom)
                } else {
                    // The phone tab bar extends into the bottom safe area.
                    Rectangle().ignoresSafeArea(.container, edges: docked ? [] : .bottom)
                }
            }
    }
}

private struct TripHitTesting: ViewModifier {
    let motion: TripCardMotion
    func body(content: Content) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        // A render mask never disables the native controls behind it.
        // Disable the whole subtree, including its gesture, during return.
        content.allowsHitTesting(motion.phase.open && !motion.slidingOut)
            .accessibilityHidden(!motion.phase.open || motion.slidingOut)
            .offset(y: motion.slidingOut ? 96 : 0)
            .opacity(motion.slidingOut ? 0 : 1)
        #else
        content.allowsHitTesting(motion.phase != .closing)
        #endif
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
/// Start on the first display update after mounting the live card. Otherwise
/// the spring clock can run through the initial SwiftUI layout and skip ahead.
@MainActor private final class TripFirstFrame: NSObject {
    private let ready: CheckedContinuation<Void, Never>

    private init(_ ready: CheckedContinuation<Void, Never>) {
        self.ready = ready
    }

    static func wait() async {
        await withCheckedContinuation { ready in
            let link = CADisplayLink(target: TripFirstFrame(ready), selector: #selector(begin(_:)))
            link.add(to: .main, forMode: .common)
        }
    }

    @objc private func begin(_ link: CADisplayLink) {
        link.invalidate()
        ready.resume()
    }
}
#endif

struct ExpandingTripCard<Content: View>: View {
    let motion: TripCardMotion
    var dismiss: (() -> Void)?
    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Environment(\.railOnDockSurface) private var docked
    #endif
    @ViewBuilder var content: Content

    var body: some View {
        let snapshot = motion.snapshot
        content
            #if os(iOS) && !targetEnvironment(macCatalyst)
            // Keep the environment stable. The masks, shared fields and
            // opacity modifiers observe phase, never the entire timetable.
            .environment(\.tripExpansion, .card(motion))
            #else
            .environment(\.tripExpansion, .card(snapshot, phase: motion.phase, detailsReady: motion.detailsReady))
            #endif
            #if !os(iOS) || targetEnvironment(macCatalyst)
            .modifier(TripHitTesting(motion: motion))
            #endif
            .background {
                if let row = snapshot.frames[.row] {
                    TripCardSurface(row: row, mask: false, motion: motion)
                        #if os(iOS) && !targetEnvironment(macCatalyst)
                        .ignoresSafeArea(.container, edges: docked ? [] : .bottom)
                        #endif
                }
            }
            .mask {
                if let row = snapshot.frames[.row] {
                    TripCardSurface(row: row, mask: true, motion: motion)
                        #if os(iOS) && !targetEnvironment(macCatalyst)
                        .ignoresSafeArea(.container, edges: docked ? [] : .bottom)
                        #endif
                } else {
                    Rectangle()
                }
            }
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .contentShape(.interaction, Rectangle())
            .modifier(TripHitTesting(motion: motion))
            // A constant tier survives direction changes and dismissal.
            .railLevel(.hero)
            .overlayPreferenceValue(TripTimelinePending.self) { pending in
                Color.clear
                    .allowsHitTesting(false)
                    .task(id: pending) {
                        guard !pending, motion.phase == .initial else { return }
                        await TripFirstFrame.wait()
                        guard !Task.isCancelled, motion.phase == .initial else { return }
                        motion.expand()
                        #if DEBUG
                        if PanelInspector.shared.interruptNext {
                            PanelInspector.shared.interruptNext = false
                            try? await Task.sleep(for: .milliseconds(90))
                            if !Task.isCancelled, motion.phase == .opening { dismiss?() }
                        }
                        #endif
                    }
            }
            #else
            .task { motion.expand() }
            #endif
    }
}
