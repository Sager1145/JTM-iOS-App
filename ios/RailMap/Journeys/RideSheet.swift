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

// A floating sheet and its nested tab controller have different global
// origins. Measure the row, mask and traveling fields in the same panel.
enum TripFlightSpace: Hashable, Sendable { case panel }

/// A row can be hosted by a separate UIKit controller inside TabView.
/// Convert between the two actual views at tap and release, including the
/// floating sheet margins, without publishing scroll updates to SwiftUI.
@MainActor final class TripFlightAnchor {
    weak var view: UIView?

    struct Probe: UIViewRepresentable {
        let anchor: TripFlightAnchor
        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            anchor.view = view
            return view
        }
        func updateUIView(_ view: UIView, context: Context) { anchor.view = view }
    }
}

enum TripElement: Hashable, Sendable {
    case row, logo, title
    case date, translation, service, origin, destination, departure, arrival
    case arrow, duration, originDelay, destinationDelay
}

struct TripRowSnapshot: Sendable {
    let frames: [TripElement: CGRect]
}

/// Only the row tracks scrolling. Its labels are measured locally, so scrolling
/// a long list doesn't publish a new set of frames to the workspace every tick.
@MainActor final class TripRowMeasurements {
    let space = UUID()
    let anchor = TripFlightAnchor()
    weak var panel: TripFlightAnchor?
    var detail: RideDetailContent.RowJob?
    var row = CGRect.zero
    var labels: [TripElement: CGRect] = [:]

    func snapshot() -> TripRowSnapshot {
        var row = self.row
        if let source = anchor.view, let destination = panel?.view,
           source.window != nil, source.window === destination.window, !source.bounds.isEmpty {
            row = source.convert(source.bounds, to: destination)
        }
        var result = labels.mapValues { $0.offsetBy(dx: row.minX, dy: row.minY) }
        result[.row] = row
        return TripRowSnapshot(frames: result)
    }
}

enum TripExpansion: Sendable {
    case idle
    case measuring(TripRowMeasurements)
    case card(TripCardMotion)

    @MainActor var detailsReady: Bool {
        if case .card(let motion) = self { return motion.detailsReady }
        return true
    }
}

extension EnvironmentValues {
    @Entry var tripExpansion: TripExpansion = .idle
    @Entry var tripDetailTravel: CGFloat = 0
}

private struct TripElementMotion: ViewModifier {
    let element: TripElement
    let wraps: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.tripExpansion) private var expansion

    @ViewBuilder func body(content: Content) -> some View {
        switch expansion {
        case .measuring(let measurements):
            let space = measurements.space
            content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: {
                measurements.labels[element] = $0.isEmpty ? nil : $0
            }
        case .card(let motion):
            if let source = motion.snapshot.frames[element], !source.isEmpty {
                let changesLine = wraps && motion.snapshot.frames[element == .service ? .title : .service].map {
                    abs($0.midY - source.midY) < source.height / 2
                } == true
                content.modifier(TripLabelFlight(element: element, source: source,
                    sourceRatio: motion.typeScale(for: element, size: dynamicTypeSize),
                    wraps: changesLine, progress: motion.progress))
            } else {
                content.tripDetailMotion(expansion)
            }
        case .idle:
            content
        }
    }
}

/// A single glyph run travels in both directions. All styling comes from
/// the same roles used in the list, never from an opacity handoff.
nonisolated struct TripLabelFlight: ViewModifier {
    let element: TripElement
    let source: CGRect
    let sourceRatio: CGFloat
    let wraps: Bool
    var progress: CGFloat

    var textScale: CGFloat {
        sourceRatio + (1 - sourceRatio) * min(1, max(0, progress))
    }

    @ViewBuilder func body(content: Content) -> some View {
        let t = min(1, max(0, progress))
        switch element {
        case .title, .service, .translation, .date, .departure, .arrival, .origin, .destination:
            let label = content.scaleEffect(textScale)
            if wraps {
                label.modifier(CurvedTravel(source: source, progress: t, service: element == .service))
            } else {
                // Date, stations and clocks all use the same spring fraction.
                // No independent arc or delayed catch-up at either endpoint.
                label.visualEffect { view, proxy in
                    let end = proxy.frame(in: .named(TripFlightSpace.panel))
                    return view.offset(self.translation(to: end))
                }
            }
        default:
            let start = source
            let rest = 1 - t
            content.visualEffect { view, proxy in
                let end = proxy.frame(in: .named(TripFlightSpace.panel))
                let ratio = min(start.width / max(1, end.width), start.height / max(1, end.height))
                return view.scaleEffect(1 + (ratio - 1) * rest)
                    .offset(x: (start.midX - end.midX) * rest, y: (start.midY - end.midY) * rest)
            }
        }
    }

    func translation(to target: CGRect) -> CGSize {
        let rest = 1 - min(1, max(0, progress))
        return CGSize(width: (source.midX - target.midX) * rest,
                      height: (source.midY - target.midY) * rest)
    }

    // Let a wrapping name clear the service number vertically before
    // sliding underneath it. Both directions follow the same curve.
    private nonisolated struct CurvedTravel: ViewModifier, Animatable {
        let source: CGRect
        var progress: CGFloat
        let service: Bool

        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            let start = source
            let progress = min(1, max(0, self.progress))
            let rest = 1 - progress
            let squared = progress * progress
            let name = !service
            let horizontal = name ? 1 - squared * squared * progress : rest
            // Separate the two baselines before their horizontal spans
            // intersect. The clearance vanishes at both endpoints.
            let clearance = 4 * progress * rest
            let lift = service ? 0.6 * start.height * clearance : 0
            let lead = name ? 0.75 * start.height * clearance : 0
            return content.visualEffect { view, proxy in
                let target = proxy.frame(in: .named(TripFlightSpace.panel))
                return view.offset(x: (start.midX - target.midX) * horizontal + lead,
                                   y: (start.midY - target.midY) * rest - lift)
            }
        }
    }
}

// Keep the badge just below its traveling time. A separate translation
// based on the entire row height can carry it through the action buttons.
private nonisolated struct TripPlatformFlight: ViewModifier {
    let timeBottom: CGFloat
    var progress: CGFloat

    func body(content: Content) -> some View {
        let t = min(1, max(0, progress))
        let start = timeBottom
        content.visualEffect { view, proxy in
            let end = proxy.frame(in: .named(TripFlightSpace.panel))
            return view.scaleEffect(t, anchor: .top)
                .offset(y: (start - end.minY) * (1 - t))
        }
    }
}

private struct TripDetailMotion: ViewModifier {
    @Environment(\.tripDetailTravel) private var travel
    let expansion: TripExpansion
    func body(content: Content) -> some View {
        let progress: CGFloat
        if case .card(let motion) = expansion { progress = motion.progress }
        else { progress = 1 }
        let active = expansion.detailsReady && progress == 1
        return content
            // Resolve text, controls and their backgrounds as one layout
            // before moving it with the shared spring.
            .geometryGroup()
            .offset(y: travel * (1 - progress))
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
    }
}

// Read the spring at the badge, so changing direction does not invalidate
// the station lookups and both layout alternatives in RouteTimingView.
private struct TripPlatformMotion: ViewModifier {
    let expansion: TripExpansion
    let time: TripElement

    @ViewBuilder func body(content: Content) -> some View {
        if case .card(let motion) = expansion, let source = motion.snapshot.frames[time] {
            content.modifier(TripPlatformFlight(timeBottom: source.maxY, progress: motion.progress))
        } else {
            content.tripDetailMotion(expansion)
        }
    }
}

extension View {
    /// Keep phase observation at the controls rather than in RideCard.body.
    @ViewBuilder func tripHeaderActions(_ expansion: TripExpansion) -> some View {
        if case .card(let motion) = expansion {
            modifier(TripHitTesting(motion: motion))
        } else { self }
    }

    /// The card mask controls how much of the moving interior is visible.
    func tripDetailMotion(_ expansion: TripExpansion) -> some View {
        modifier(TripDetailMotion(expansion: expansion))
    }

    func tripPlatform(_ expansion: TripExpansion, time: TripElement) -> some View {
        modifier(TripPlatformMotion(expansion: expansion, time: time))
    }

    func tripElement(_ element: TripElement, wraps: Bool = false) -> some View {
        modifier(TripElementMotion(element: element, wraps: wraps))
    }
}

/// Animate the path rather than resizing a stack of views on every frame.
/// The list uses the same path with an even-odd fill to cut out the card.
nonisolated struct TripCardPath: Shape {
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

/// Allow a short preparation window without blocking interaction on a slow load.
struct TripTimelinePending: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        let pending = nextValue()
        value = value || pending
    }
}

private struct TripOpeningKey: Equatable {
    let motion: ObjectIdentifier
    let pending: Bool
}

/// Keep the moving glyphs fully opaque until they align with the source
/// within one physical pixel. A wider crossfade doubles the baseline.
private nonisolated struct TripHandoffMask: View, Animatable {
    let start: CGRect
    let inverse: Bool
    let displayScale: CGFloat
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let travel = max(abs(start.minY), abs(start.minX), start.height, start.width, 1)
        // Two translucent copies composite to less than full coverage.
        // Exchange ownership once aligned so the text never dims at rest.
        let landed = abs(progress) * travel * displayScale <= 0.5
        TripCardPath(start: start, inverse: inverse, progress: progress)
            .fill(.white, style: FillStyle(eoFill: inverse))
            .opacity(!inverse && landed ? 0 : 1)
            .background {
                Color.white.opacity(inverse && landed ? 1 : 0)
            }
    }
}

private struct TripCardSurface: View {
    @Environment(\.displayScale) private var displayScale
    let row: CGRect
    let mask: Bool
    var inverse = false
    let motion: TripCardMotion

    var body: some View {
        GeometryReader { proxy in
            let progress = motion.progress
            let bounds = proxy.frame(in: .named(TripFlightSpace.panel))
            let start = row.offsetBy(dx: -bounds.minX, dy: -bounds.minY).insetBy(dx: -RailSpacing.s8, dy: 0)
            let shape = TripCardPath(start: start, inverse: inverse, progress: progress)
            if mask {
                TripHandoffMask(start: start, inverse: inverse, displayScale: displayScale, progress: progress)
                    // Scope completion to the moving mask. A native sheet
                    // can keep sibling animations in the parent transaction alive.
                    .transaction(value: progress) { transaction in
                        guard !inverse, transaction.animation != nil else { return }
                        if motion.phase == .opening {
                            transaction.addAnimationCompletion(criteria: .logicallyComplete) {
                                motion.finishOpening()
                            }
                        } else if motion.phase == .closing {
                            transaction.addAnimationCompletion(criteria: .removed) {
                                motion.finishReturn()
                            }
                        }
                    }
            } else {
                shape.fill(Color.primary.opacity(0.07))
                    .overlay { shape.stroke(Color.primary.opacity(0.24), lineWidth: 1) }
                    .opacity(1 - progress)
                    // Both endpoints are borderless. Fade out the moving
                    // outline before handing the source back to the list.
                    .opacity(progress)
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
    let initialDetail: RideDetailContent.RowJob?
    let initialTimeline: RideDetailContent.Prepared?
    private(set) var snapshot: TripRowSnapshot
    private(set) var phase = Phase.initial
    private(set) var slidingOut = false
    // Enable interaction once the opening spring finishes.
    private(set) var detailsReady = false

    init(id: String, row: TripRowMeasurements) {
        self.id = id
        measurements = row
        initialDetail = row.detail
        initialTimeline = row.detail?.value
        snapshot = row.snapshot()
    }

    var progress: CGFloat { phase.open ? 1 : 0 }
    #if DEBUG
    @ObservationIgnored private let meter = CardFrameWindow()
    #endif

    // Endpoint sizes are shared by the title and service, and by both
    // clocks. Keep the resolved values for the reverse trip as well.
    @ObservationIgnored private var fontSize: DynamicTypeSize?
    @ObservationIgnored private var points: [UIFont.TextStyle: CGFloat] = [:]

    fileprivate func typeScale(for element: TripElement, size: DynamicTypeSize) -> CGFloat {
        if fontSize != size {
            fontSize = size
            points.removeAll(keepingCapacity: true)
        }
        func pointSize(_ style: UIFont.TextStyle) -> CGFloat {
            if let cached = points[style] { return cached }
            let value = AppTypographyPolicy.preferredFont(forTextStyle: style).pointSize
            points[style] = value
            return value
        }

        let styles: (UIFont.TextStyle, UIFont.TextStyle)
        switch element {
        case .title, .service: styles = (.footnote, .headline)
        case .translation: styles = (.caption1, .subheadline)
        case .date: styles = (.footnote, .subheadline)
        case .departure, .arrival: styles = (.subheadline, .title3)
        default: return 1
        }
        return pointSize(styles.0) / pointSize(styles.1)
    }

    private var spring: Animation {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        JTMMotion.speed(RailMotion.tripCard)
        #else
        RailMotion.tripCard
        #endif
    }

    func expand() {
        guard phase == .initial else { return }
        #if DEBUG
        meter.begin("open")
        #endif
        withAnimation(spring, completionCriteria: .removed) {
            phase = .opening
            #if DEBUG
            RailEvents.record(.menu, "opening")
            #endif
        } completion: {
            self.finishOpening()
        }
    }

    fileprivate func finishOpening() {
        guard phase == .opening, !slidingOut else { return }
        phase = .expanded
        #if DEBUG
        meter.finish()
        RailEvents.record(.menu, "expanded")
        #endif
        detailsReady = true
    }

    @ObservationIgnored private var onReturn: (@MainActor () -> Void)?

    func finishReturn() {
        guard phase == .closing, let completion = onReturn else { return }
        onReturn = nil
        #if DEBUG
        meter.finish()
        #endif
        completion()
    }

    func close(slide: Bool = false, completion: @escaping @MainActor () -> Void) {
        guard !slidingOut, phase != .closing else { return }
        #if DEBUG
        meter.begin("close")
        #endif
        if slide, phase.open {
            // Keep the live card mounted until the slide finishes. Changing
            // the native detents can discard a SwiftUI removal transition.
            withAnimation(RailMotion.cardReturn, completionCriteria: .removed) {
                slidingOut = true
            } completion: {
                #if DEBUG
                self.meter.finish()
                #endif
                completion()
            }
            return
        }
        // A resizable dock can move while its list is hidden. Resolve the
        // return frames at dismissal and freeze them for the entire spring.
        if !measurements.row.isEmpty {
            let target = measurements.snapshot()
            if target.frames != snapshot.frames { snapshot = target }
        }
        onReturn = completion
        // Keep both resident layers mounted until the return spring has
        // actually left the render tree, including after an interrupted open.
        withAnimation(spring, completionCriteria: .removed) {
            phase = .closing
            detailsReady = false
            #if DEBUG
            RailEvents.record(.menu, "closing")
            #endif
        } completion: {
            self.finishReturn()
        }
    }
}

/// Reveal the original list around the shrinking card, without ever drawing
/// a second copy of the selected row behind the moving title.
struct TripListLayer: ViewModifier {
    let isTop: Bool
    let motion: TripCardMotion?
    var slidingMapCard = false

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
            .residentLayer(isTop: isTop || motion != nil || slidingMapCard)
            .allowsHitTesting(isTop)
            .accessibilityHidden(!isTop)
            .mask {
                if let motion, let row = motion.snapshot.frames[.row] {
                    TripCardSurface(row: row, mask: true, inverse: true, motion: motion)
                        .background(Color.white.opacity(motion.slidingOut ? 1 : 0))
                        .ignoresSafeArea(.container, edges: docked ? [] : .bottom)
                } else {
                    // The phone tab bar extends into the bottom safe area.
                    // The docked map detail slides over a stationary page.
                    // Reveal the page from its top as the detail moves down.
                    Rectangle()
                        .ignoresSafeArea(.container, edges: docked ? [] : .bottom)
                        .scaleEffect(y: slidingMapCard ? 0 : 1, anchor: .top)
                }
            }
    }
}

private struct TripHitTesting: ViewModifier {
    let motion: TripCardMotion
    func body(content: Content) -> some View {
        // A render mask never disables the native controls behind it.
        // Disable the whole subtree, including its gesture, during return.
        content.allowsHitTesting(motion.phase.open && !motion.slidingOut)
            .accessibilityHidden(!motion.phase.open || motion.slidingOut)
            .offset(y: motion.slidingOut ? 96 : 0)
            .opacity(motion.slidingOut ? 0 : 1)
    }
}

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

struct ExpandingTripCard<Content: View>: View {
    let motion: TripCardMotion
    var dismiss: (() -> Void)?
    @Environment(\.railOnDockSurface) private var docked
    @ViewBuilder var content: Content

    var body: some View {
        let snapshot = motion.snapshot
        content
            // Keep the environment stable. The masks, shared fields and
            // detail modifiers observe phase, never the entire timetable.
            .environment(\.tripExpansion, .card(motion))
            .background {
                if let row = snapshot.frames[.row] {
                    TripCardSurface(row: row, mask: false, motion: motion)
                        .ignoresSafeArea(.container, edges: docked ? [] : .bottom)
                }
            }
            .mask {
                if let row = snapshot.frames[.row] {
                    TripCardSurface(row: row, mask: true, motion: motion)
                        .ignoresSafeArea(.container, edges: docked ? [] : .bottom)
                } else {
                    Rectangle()
                }
            }
            .contentShape(.interaction, Rectangle())
            .modifier(TripHitTesting(motion: motion))
            // A constant tier survives direction changes and dismissal.
            .railLevel(.hero)
            // Same train, new motion: a cached timeline may never change
            // its pending flag. Always start a new task for the new selection.
            .overlayPreferenceValue(TripTimelinePending.self) { pending in
                Color.clear
                    .allowsHitTesting(false)
                    .task(id: TripOpeningKey(motion: ObjectIdentifier(motion), pending: pending)) {
                        guard motion.phase == .initial else { return }
                        if pending {
                            // Give the timeline a chance to arrive before takeoff.
                            // A stalled lookup must never leave both layers inert.
                            do { try await Task.sleep(for: .milliseconds(150)) }
                            catch { return }
                        }
                        await TripFirstFrame.wait()
                        guard !Task.isCancelled, motion.phase == .initial else { return }
                        motion.expand()
                        #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
                        if PanelInspector.shared.interruptNext {
                            PanelInspector.shared.interruptNext = false
                            try? await Task.sleep(for: .milliseconds(90))
                            if !Task.isCancelled, motion.phase == .opening { dismiss?() }
                        }
                        #endif
                    }
            }
    }
}
