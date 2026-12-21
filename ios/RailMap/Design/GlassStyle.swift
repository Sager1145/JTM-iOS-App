import SwiftUI

/// Keep system blue adaptive to appearance and contrast. Operator and ticket
/// artwork supply their own colors.
enum RailPalette {
    static let accent = Color(uiColor: .systemBlue)
    static let detail = Color.primary.opacity(0.74)
    static let selection = accent.opacity(0.16)
    static let control = Color(uiColor: .tertiarySystemFill)
    static let field = Color(uiColor: .secondarySystemFill)
    static let panel = Color(uiColor: .quaternarySystemFill)
}

/// Each menu has a single native backdrop. Child pages reveal it through
/// their scroll views and use semantic fills for grouped content.
extension View {

    /// A floating surface — a control capsule, a panel.
    ///
    /// `interactive` is worth passing for anything the finger lands on: it is
    /// what makes glass respond to touch rather than sit there as a texture,
    /// and leaving it off is the difference between a control that feels
    /// pressed and one that merely changes colour.
    ///
    /// Two accessibility settings are answered here rather than at the call
    /// sites, for the same reason the availability check is (§10.5):
    ///
    ///   - **Reduce Transparency** replaces the material with an opaque
    ///     surface. Glass over a map is a legibility bet — the control takes
    ///     its colour from whatever the reader has panned under it — and this
    ///     is the setting that says not to take it.
    ///   - **Increase Contrast** adds a hairline border, because a surface
    ///     that is defined only by its blur has no edge to find.
    func railGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        modifier(RailGlassSurface(shape: AnyShape(shape), interactive: interactive))
    }

    func railMenuPresentationBackground() -> some View {
        // A large sheet or Catalyst window may otherwise turn opaque.
        // The presentation owns clipping, sizing and the system corner radius.
        scrollContentBackground(.hidden)
            .presentationBackground {
                Color.clear.railGlass(in: Rectangle())
            }
    }

    /// A single sheet or dock surface extends behind the title and content.
    /// Leave system toolbar items intact. Clip the scroll viewport so cells
    /// cannot travel behind the transparent navigation title.
    func railInlineNavigation() -> some View {
        navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .toolbarBackground(.hidden, for: .navigationBar)
            .railPanelViewport()
            .railScrollViewportClip()
    }

    /// Keep scrolling rows out of the header, but let the native scroll
    /// view draw to the sheet edge. Only the mask extends below the safe
    /// area, so the last row still scrolls clear of the home indicator.
    private func railScrollViewportClip() -> some View {
        mask { Rectangle().ignoresSafeArea(.container, edges: .bottom) }
            .railViewportHits()
    }

    /// Navigation titles and pinned bars sit outside the scroll viewport.
    /// Avoid an extra scroll-edge wash splitting the shared backdrop.
    @ViewBuilder
    func railPanelViewport() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }

    /// Reserve real space for fixed controls. A safe-area inset lets the
    /// scroll view draw under the controls and would require another backdrop.
    func railPinnedBar<Bar: View>(
        edge: VerticalEdge, @ViewBuilder bar: () -> Bar
    ) -> some View {
        VStack(spacing: 0) {
            if edge == .top { bar().layoutPriority(1).railLevel(.chrome) }
            self.railPanelViewport()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .railScrollViewportClip()
            if edge == .bottom { bar().layoutPriority(1).railLevel(.chrome) }
        }
    }

    /// Native sheets keep their lower corners concentric with the display.
    /// A fixed radius overrides that geometry as the sheet changes height.
    @ViewBuilder
    func railMenuPresentationCornerRadius() -> some View {
        if #available(iOS 26.0, *) {
            presentationCornerRadius(nil)
        } else {
            presentationCornerRadius(WorkspaceMenuMetrics.sheetCornerRadius)
        }
    }

    /// Commands inside a glass panel use semantic fills so adjacent icons
    /// share the panel's backdrop. Floating buttons own their own glass.
    func railMenuControlSurface(in shape: some Shape, isActive: Bool = false) -> some View {
        background(isActive ? RailPalette.selection : RailPalette.control, in: shape)
    }

    @ViewBuilder
    func railMenuButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass).buttonBorderShape(.capsule)
        } else {
            buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
    }
}

/// SwiftUI's grouped rows have their own opaque fill even when the
/// scroll view is clear. Apply one semantic tint to the rows themselves.
/// Native sections, separators, controls and swipe actions stay intact.
struct RailMenuForm<Rows: View>: View {
    @ViewBuilder let rows: Rows

    var body: some View {
        Form { rows.listRowBackground(RailPalette.panel) }
            .scrollContentBackground(.hidden)
    }
}

struct RailMenuList<Rows: View>: View {
    @ViewBuilder let rows: Rows

    var body: some View {
        List { rows.listRowBackground(RailPalette.panel) }
            .scrollContentBackground(.hidden)
    }
}

private struct RailGlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var shape: AnyShape
    var interactive: Bool

    func body(content: Content) -> some View {
        surface(content)
            .overlay {
                if contrast == .increased {
                    shape.stroke(Color.primary.opacity(0.55), lineWidth: 1).railPassThrough()
                }
            }
    }

    @ViewBuilder
    private func surface(_ content: Content) -> some View {
        if reduceTransparency {
            content.background(Color(.secondarySystemBackground), in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(
                interactive ? .regular.interactive() : .regular,
                in: shape
            )
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }
}

// MARK: - card colours

extension Color {
    /// Resolves a semantic colour at the elevated interface level.
    ///
    /// The printed passport ticket and share images use this for their fill.
    static func railElevated(_ semantic: UIColor) -> Color {
        Color(
            UIColor { traits in
                semantic.resolvedColor(
                    with: traits.modifyingTraits {
                        $0.userInterfaceLevel = .elevated
                    })
            })
    }
}

/// Groups glass surfaces so the system can treat them as one piece of material
/// — which is what lets neighbouring capsules pick up each other's light
/// instead of each rendering its own slab.
///
/// Older systems keep the caller’s layout and individual material surfaces.
struct RailGlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: - The half-height sheets

extension View {
    /// The stops of a sheet that is ABOUT the map or the transport — half by
    /// default, full when the reader pulls it up (§4.2) — declared once so the
    /// layers, legend, station card, ride chooser and export options agree.
    ///
    /// Not on Mac Catalyst. A form sheet there is a centred window that
    /// ignores detents, yet declaring them still changed the opening: a small
    /// light bar, about a grabber's width, rose from the window's bottom edge
    /// for a third of a second while the sheet itself faded in place, and ran
    /// back down when it closed. Recorded at 60 fps on the layers sheet; the
    /// import sheet, which declares no detents, fades in with no bar. Which
    /// UIKit view the bar is was not confirmed — the ride chooser already
    /// hides its drag indicator, so do not expect `presentationDragIndicator`
    /// alone to cure a new case; leave the detents off instead.
    ///
    /// This is a gate on a capability the platform lacks, not a layout
    /// branch: which composition a window gets is still decided by its size
    /// alone (README, "no idiom check, no Catalyst check").
    func railHalfSheetDetents() -> some View {
        #if targetEnvironment(macCatalyst)
        self
        #else
        presentationDetents([.medium, .large])
        #endif
    }
}

private struct RailOnDockSurfaceKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether this subtree is drawn on the docked card (the iPad and Mac
    /// sidebar) rather than in the phone sheet.
    var railOnDockSurface: Bool {
        get { self[RailOnDockSurfaceKey.self] }
        set { self[RailOnDockSurfaceKey.self] = newValue }
    }
}

/// A custom control supplies its own surface. Standard toolbar commands
/// keep the system-provided shared background.
extension ToolbarContent {
    @ToolbarContentBuilder
    func railMenuToolbarControl() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
