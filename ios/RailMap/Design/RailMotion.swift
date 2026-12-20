import SwiftUI

/// Motion is scoped to the element that changes. Gesture tracking stays live,
/// and only the release gets a spring. Map rendering has its own frame clock.
enum RailMotion {
    // Stringers sheet, quick-action and shared-card springs. Keep the
    // animated scope at the changing control, never the underlying map.
    #if os(iOS) && !targetEnvironment(macCatalyst)
    static let spring = JTMMotion.layout
    static let gesture = JTMMotion.drawer
    static let navigation = JTMMotion.navigation
    static let selection = JTMMotion.layout
    static let card = JTMMotion.card
    static let tripCard = JTMMotion.tripCard
    static let cardReturn = tripCard
    static let statisticsCounter = JTMMotion.counter
    static let chart = JTMMotion.layout
    static let press = JTMMotion.press
    static let release = JTMMotion.press
    static let replace = JTMMotion.layout
    static let crossfade = JTMMotion.fade
    static let enter = JTMMotion.navigation
    static let reduced = JTMMotion.fade
    static let pressedScale: CGFloat = 0.965
    #else
    static let spring = Animation.spring(response: 0.40, dampingFraction: 0.88)
    static let gesture = Animation.interactiveSpring(response: 0.44, dampingFraction: 0.86)
    static let navigation = Animation.spring(response: 0.42, dampingFraction: 0.90)
    static let selection = Animation.spring(response: 0.34, dampingFraction: 0.82)
    static let card = Animation.spring(response: 0.42, dampingFraction: 0.84)
    static let tripCard = Animation.smooth(duration: 0.44)
    static let cardReturn = tripCard
    // Stringers’ drum balance spring, scoped to digits on a published report.
    static let statisticsCounter = Animation.spring(response: 0.60, dampingFraction: 0.80)
    static let chart = Animation.spring(response: 0.46, dampingFraction: 0.86)
    static let press = Animation.interactiveSpring(response: 0.16, dampingFraction: 0.95)
    static let release = Animation.spring(response: 0.36, dampingFraction: 0.86)
    static let replace = Animation.spring(response: 0.28, dampingFraction: 0.95)
    static let crossfade = Animation.spring(response: 0.22, dampingFraction: 1)
    static let enter = Animation.spring(response: 0.36, dampingFraction: 0.86)
    static let reduced = Animation.spring(response: 0.16, dampingFraction: 1)

    static let pressedScale: CGFloat = 0.96
    #endif
    static let disabledOpacity: CGFloat = 0.35
    static let arrivalScale: CGFloat = 0.985
    static let arrivalRise: CGFloat = 8

    static func animation(_ base: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion && base != press ? reduced : base
    }

    static func page(forward: Bool, reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .offset(x: forward ? -24 : 24).combined(with: .opacity))
    }

    static func disclosure(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .offset(y: -8).combined(with: .opacity),
            removal: .offset(y: -4).combined(with: .opacity))
    }

    /// Performs a keyboard-initiated or otherwise high-frequency state change
    /// without allowing a descendant `.animation(_:value:)` to put motion back
    /// into the transaction.
    static func withoutAnimation(_ action: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, action)
    }

    /// Whether a camera move should be animated at all.
    ///
    /// MapKit's `animated:` flag is the only control it offers over a region
    /// change, so "shorter and gentler" (§9.4) is expressed as "not animated"
    /// — the camera arrives rather than travelling. Distance-awareness (§9.2)
    /// is MapKit's own: it scales the duration by how far the camera moves.
    static func cameraAnimated(reduceMotion: Bool) -> Bool { !reduceMotion }

    /// A compact surface connected to a trigger beside it. It materializes
    /// from that trigger in ordinary motion and becomes an opacity-only change
    /// when the reader has requested less movement.
    static func anchoredTransition(
        reduceMotion: Bool, anchor: UnitPoint = .trailing
    ) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: 0.965, anchor: anchor).combined(with: .opacity),
            removal: .scale(scale: 0.98, anchor: anchor).combined(with: .opacity))
    }
}

extension View {
    /// `animation(_:value:)` with the Reduce Motion swap already applied.
    func railAnimation<V: Equatable>(
        _ animation: Animation, value: V, reduceMotion: Bool
    ) -> some View {
        self.animation(RailMotion.animation(animation, reduceMotion: reduceMotion), value: value)
    }
}

/// All custom actions use the same downstroke and interruptible release.
/// The system provides its own highlight for interactive glass.
private struct RailPressFeedback: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    let isPressed: Bool
    let dims: Bool

    func body(content: Content) -> some View {
        let down = isPressed && enabled
        // Scope feedback to the compositor properties. The label may contain
        // a whole trip row or a live chart with its own update transaction.
        content
            #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
            .inspectBounds(control: true)
            .onChange(of: down) { _, active in
                if active { JTMMotion.action("press") }
            }
            #endif
            .animation(down || reduceMotion ? RailMotion.press : RailMotion.release) {
                $0.scaleEffect(down && !reduceMotion ? RailMotion.pressedScale : 1)
                    .opacity(down && (dims || reduceMotion) ? 0.72 : 1)
            }
            .animation(RailMotion.replace) {
                $0.opacity(enabled ? 1 : RailMotion.disabledOpacity)
            }
    }
}

extension View {
    func railPressFeedback(_ pressed: Bool, dims: Bool = true) -> some View {
        modifier(RailPressFeedback(isPressed: pressed, dims: dims))
    }

    func railSymbolChange() -> some View {
        modifier(RailContentChange(numeric: false))
    }

    func railNumberChange<V: Equatable>(_ value: V) -> some View {
        modifier(RailContentChange(numeric: true))
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .monospacedDigit()
            #endif
            .animation(RailMotion.replace, value: value)
    }

    @ViewBuilder
    func railSelectionIndicator(in namespace: Namespace.ID, reduceMotion: Bool) -> some View {
        if reduceMotion {
            self.transition(.opacity)
        } else {
            matchedGeometryEffect(id: "selection", in: namespace)
        }
    }
}

private struct RailContentChange: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let numeric: Bool

    func body(content: Content) -> some View {
        content.contentTransition(reduceMotion ? .opacity :
            (numeric ? .numericText() : .symbolEffect(.replace)))
    }
}

struct RailPressStyle: ButtonStyle {
    var dims = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .railMinimumTouchTarget()
            #endif
            .railPressFeedback(configuration.isPressed, dims: dims)
    }
}

/// Row feedback is scoped to drawing so neighboring rows keep their layout.
struct RailRowPressStyle: ButtonStyle {
    /// The row's own corner radius, so the highlight stops where the row does.
    /// Defaults to §6.4's card token, which is what the rows it is used on are
    /// drawn at — a highlight on a different radius shows its corners.
    var cornerRadius: CGFloat = RailStyle.cardCornerRadius

    var scalesOnPress = true

    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration, cornerRadius: cornerRadius, scalesOnPress: scalesOnPress)
    }

    private struct RowBody: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        let scalesOnPress: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let pressed = configuration.isPressed && isEnabled
            configuration.label
                #if os(iOS) && !targetEnvironment(macCatalyst)
                .railPressFeedback(pressed && scalesOnPress, dims: false)
                #endif
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                        .animation(pressed ? RailMotion.press : RailMotion.crossfade) {
                            $0.opacity(pressed ? 1 : 0)
                        }
                        .allowsHitTesting(false)
                }
                #if !os(iOS) || targetEnvironment(macCatalyst)
                .animation(RailMotion.replace) {
                    $0.opacity(isEnabled ? 1 : RailMotion.disabledOpacity)
                }
                #endif
        }
    }
}
