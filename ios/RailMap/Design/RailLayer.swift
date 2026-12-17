import SwiftUI

/// Relative order within one container. A sheet, menu or UIWindow is a
/// separate presentation host. Its descendants cannot reorder the presenter.
enum RailLayer: Int {
    case canvas, content, hero, chrome, scrim, presentation

    #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
    // UIWindow levels and SwiftUI sibling indices are independent.
    static let hudWindowLevel = UIWindow.Level.alert + 1
    #endif
}

extension View {
    func railLevel(_ level: RailLayer) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        zIndex(Double(level.rawValue))
        #else
        self
        #endif
    }

    /// Transparent pages share the sheet material. Retire outgoing labels
    /// immediately while preserving the incoming page's own transition.
    func railPageArrival(_ arrival: AnyTransition) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        transition(.asymmetric(insertion: arrival, removal: .identity))
        #else
        transition(arrival)
        #endif
    }

    /// Keep keyboard commands registered without leaving a pointer target.
    func railPassThrough() -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        allowsHitTesting(false)
        #else
        self
        #endif
    }

    /// A render clip by itself does not constrain the interaction region.
    func railViewportHits() -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        contentShape(.interaction, Rectangle())
        #else
        self
        #endif
    }
}
