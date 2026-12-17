import SwiftUI

/// Map and the floating control stack, defined once.
/// Compact and side-by-side layouts choose only where that content sits.
/// Portrait sheet lift and dock frames stay with their owners.
struct WorkspaceMapChrome<MapContent: View, Controls: View>: View {
    enum Placement {
        /// Phone sheet overlay. The caller owns the portrait arithmetic.
        case compactOverlay(
            lift: CGFloat,
            railPresent: Bool,
            railFade: Double,
            railLift: CGFloat
        )
        /// Docked card. The map fills the window; controls float on the
        /// trailing edge.
        case sideBySide(
            railPresent: Bool
        )
    }

    let placement: Placement
    let map: MapContent
    let controls: Controls

    @ViewBuilder var body: some View {
        switch placement {
        case let .compactOverlay(lift, railPresent, railFade, railLift):
            compactBody(
                lift: lift, railPresent: railPresent,
                railFade: railFade, railLift: railLift)
        case let .sideBySide(railPresent):
            sideBySideBody(railPresent: railPresent)
        }
    }

    private func compactBody(
        lift: CGFloat,
        railPresent: Bool,
        railFade: Double,
        railLift: CGFloat
    ) -> some View {
        ZStack(alignment: .bottomTrailing) {
            map.railLevel(.canvas)
            // One view for the whole drag. Branching between `controls` and
            // `controls.hidden()` gave the rail two identities, so every
            // crossing of a presence threshold tore down and remade its glass
            // capsules (a flash, and a jump while the new ones laid out).
            // Presence is opacity and hit testing only; the fade itself is
            // continuous in the sheet height (see `ResidentMapChrome`).
            controls
                .padding(.trailing, RailSpacing.mapChromeInset)
                .background {
                    GeometryReader { rail in
                        Color.clear.preference(
                            key: RailControlHeightKey.self, value: rail.size.height)
                    }
                }
                .offset(y: -railLift)
                .opacity(railFade)
                .railLevel(.chrome)
                .allowsHitTesting(railPresent)
                .accessibilityHidden(!railPresent)
        }
    }

    private func sideBySideBody(
        railPresent: Bool
    ) -> some View {
        ZStack(alignment: .bottomTrailing) {
            map.railLevel(.canvas)
            Group {
                if railPresent { controls }
                else { controls.hidden() }
            }
                .background {
                    GeometryReader { rail in
                        Color.clear.preference(key: RailControlHeightKey.self, value: rail.size.height)
                    }
                }
                .padding(RailSpacing.mapChromeInset)
                .opacity(railPresent ? 1 : 0)
                .railLevel(.chrome)
                .allowsHitTesting(railPresent)
                .accessibilityHidden(!railPresent)
        }
    }
}
