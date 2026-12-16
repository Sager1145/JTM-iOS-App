import SwiftUI

/// The label colour of a button with the `.destructive` role: the accessible red
/// the status labels use (`RailStatusKind.error`), never the stock system red,
/// which is 3.6:1 on a light capsule. A destructive button is never drawn as the
/// prominent (filled) capsule: HIG forbids the primary role for destructive
/// actions, and `check-ui-tokens.sh` rejects `.railPrimary` on one.
private func railButtonLabelStyle(role: ButtonRole?, normal: AnyShapeStyle) -> AnyShapeStyle {
    role == .destructive ? AnyShapeStyle(RailStatusKind.error.tint) : normal
}

/// Inline capsules match header icons. Full-width actions use the whole
/// touch target. Both can grow vertically with the label.
struct RailCapsuleButtonStyle: ButtonStyle {
    var prominent = false
    var visualHeight: CGFloat? = nil
    /// Stretch the label to the proposed width (full-width action rows).
    var fillsWidth = false
    /// Leading and trailing padding of the capsule. 12 everywhere except the
    /// journey row's compact candidate, which narrows it to fit five controls.
    var horizontalPadding: CGFloat = RailSpacing.s12

    func makeBody(configuration: Configuration) -> some View {
        CapsuleBody(
            configuration: configuration, prominent: prominent, visualHeight: visualHeight,
            fillsWidth: fillsWidth,
            horizontalPadding: horizontalPadding)
    }

    private struct CapsuleBody: View {
        let configuration: Configuration
        let prominent: Bool
        let visualHeight: CGFloat?
        let fillsWidth: Bool
        let horizontalPadding: CGFloat

        var body: some View {
            capsule
                .railMinimumTouchTarget()
                .railPressFeedback(configuration.isPressed)
        }

        /// A destructive button keeps the quiet capsule even when asked for the
        /// prominent one: the red label on the filled tint would be unreadable.
        private var filled: Bool { prominent && configuration.role != .destructive }

        private var capsule: some View {
            configuration.label
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, WorkspaceMenuMetrics.compactButtonVerticalInset)
                // Compact labels align with circular controls at normal sizes,
                // but must be allowed to grow with Dynamic Type.
                .frame(minHeight: visualHeight ?? (fillsWidth ? RailSize.touch : RailSize.compactControl))
                .foregroundStyle(railButtonLabelStyle(
                    role: configuration.role, normal: filled ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary)))
                .background(
                    filled ? RailPalette.accent : RailPalette.control,
                    in: Capsule())
        }
    }
}

/// Tertiary action: tinted label, no fill, 44-pt touch area.
struct RailTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TextBody(configuration: configuration)
    }

    private struct TextBody: View {
        let configuration: Configuration

        var body: some View {
            configuration.label
                .foregroundStyle(railButtonLabelStyle(role: configuration.role, normal: AnyShapeStyle(.tint)))
                .railMinimumTouchTarget()
                .railPressFeedback(configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == RailCapsuleButtonStyle {
    /// Prominent capsule with the 44-pt touch area built in.
    static var railPrimary: Self { .init(prominent: true) }
    /// Quiet capsule with the 44-pt touch area built in.
    static var railSecondary: Self { .init(prominent: false) }
    static func railPrimary(visualHeight: CGFloat?, fillsWidth: Bool = false) -> Self {
        .init(prominent: true, visualHeight: visualHeight, fillsWidth: fillsWidth)
    }
    static func railPrimary(visualHeight: CGFloat?, horizontalPadding: CGFloat) -> Self {
        .init(prominent: true, visualHeight: visualHeight,
              horizontalPadding: horizontalPadding)
    }
    static func railSecondary(visualHeight: CGFloat?, fillsWidth: Bool = false) -> Self {
        .init(prominent: false, visualHeight: visualHeight, fillsWidth: fillsWidth)
    }
    static func railPrimary(fillsWidth: Bool) -> Self {
        .init(prominent: true, fillsWidth: fillsWidth)
    }
    static func railSecondary(fillsWidth: Bool) -> Self {
        .init(prominent: false, fillsWidth: fillsWidth)
    }
}

extension ButtonStyle where Self == RailTextButtonStyle {
    static var railTertiary: Self { RailTextButtonStyle() }
}

extension View {
    /// The bar that holds a sheet's or screen's bottom action buttons: the
    /// screen inset on every side over the shared surface. One padding for all
    /// four places that had their own (import, transfer guide, share, video).
    func railActionBar() -> some View {
        padding(RailSpacing.screenInset)
    }

    /// Keeps a compact control's visual style while giving the control the
    /// minimum landing area used throughout the app.
    ///
    /// Apply this to the semantic control, after its style, rather than to a
    /// surrounding row. A row-sized frame does not enlarge the button inside
    /// it, and fixed heights can clip labels when Dynamic Type needs more room.
    func railMinimumTouchTarget() -> some View {
        frame(
            minWidth: RailStyle.minimumTouchTarget,
            minHeight: RailStyle.minimumTouchTarget)
            .contentShape(.rect)
    }
}
