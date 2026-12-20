import SwiftUI

enum DockedCardDragSpace: Hashable {
    case container
}

/// A docked menu retains its content while changing height. Duo and Trip
/// headers accept drags. The timeline keeps its own scrolling gesture.
struct DockedCard<Content: View>: View {
    let content: Content
    let width: CGFloat
    let room: CGFloat
    let metrics: BottomChromeMetrics
    let settledStage: SheetStage
    let morph: PanelMorph
    var headerDragHeight: CGFloat = 0
    /// Header origin in the fixed, bottom-aligned drag container.
    var headerDragTop: CGFloat = 0
    var onStageChange: ((SheetStage) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragTranslation: CGFloat = 0
    @State private var draggingHeader = false
    @GestureState private var gestureActive = false

    private var height: CGFloat {
        let minimum = min(room, metrics.height(of: metrics.stages.first ?? .compact))
        let proposed = min(room, metrics.height(of: settledStage)) - dragTranslation
        let limited = min(room, max(minimum, proposed))
        guard metrics.tripMinimum != nil, proposed != limited else { return limited }
        // Use a diminishing response outside either stop. Bound the stretch
        // so even a fast full-window pull cannot drag the card off screen.
        let excess = proposed - limited
        let limit = max(1, minimum * 0.16)
        return limited + excess * 0.55 / (1 + abs(excess) * 0.55 / limit)
    }
    private var shape: some Shape {
        RoundedRectangle(
            cornerRadius: WorkspaceMenuMetrics.sheetCornerRadius, style: .continuous)
    }

    var body: some View {
        // Keep one structural identity when a Trip opens or closes so the
        // source list and its row geometry survive the return animation.
        card
            .simultaneousGesture(headerDrag, including: onStageChange == nil ? .subviews : .all)
            .onChange(of: gestureActive) { _, active in
                // A system interruption can skip onEnded entirely.
                if !active && draggingHeader { settle(at: nil) }
            }
            .onChange(of: onStageChange != nil) { _, enabled in
                if !enabled {
                    draggingHeader = false
                    dragTranslation = 0
                }
            }
    }

    private var card: some View {
        content
            .frame(width: width, height: height)
            .scrollContentBackground(.hidden)
            .railPanelViewport()
            .clipShape(shape)
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .contentShape(.interaction, shape)
            #endif
            .railGlass(in: shape)
            .onAppear { syncMorph() }
            .onChange(of: height) { _, _ in syncMorph() }
    }

    private var headerDrag: some Gesture {
        // The card's own origin moves as it grows. Measuring there feeds
        // that movement back into translation and makes the height oscillate.
        DragGesture(minimumDistance: 10, coordinateSpace: .named(DockedCardDragSpace.container))
            .updating($gestureActive) { _, active, _ in active = true }
            .onChanged { value in
                if !draggingHeader {
                    guard beganInHeader(value) else { return }
                    draggingHeader = true
                }
                // Track the actual frame after rubber-banding. This also
                // attenuates release velocity as resistance increases.
                var tracking = Transaction(animation: nil)
                tracking.isContinuous = true
                tracking.tracksVelocity = !reduceMotion
                withTransaction(tracking) { dragTranslation = value.translation.height }
            }
            .onEnded { value in
                RailTrace.mark("onEnded")
                guard draggingHeader || beganInHeader(value) else { return }
                let base = min(room, metrics.height(of: settledStage))
                let released = base - value.translation.height
                let minimum = min(room, metrics.height(of: metrics.stages.first ?? .compact))
                // A quick reversal while still stretched must return to
                // the crossed stop, never fling through it to the other one.
                let projected = released < minimum || released > room
                    ? released : base - value.predictedEndTranslation.height
                settle(at: metrics.stage(nearest: projected))
            }
    }

    private func settle(at target: SheetStage?) {
        draggingHeader = false
        withAnimation(reduceMotion ? nil : RailMotion.gesture) {
            dragTranslation = 0
            if let target { onStageChange?(target) }
        }
    }

    private func beganInHeader(_ value: DragGesture.Value) -> Bool {
        onStageChange != nil && abs(value.translation.height) > abs(value.translation.width)
            && (headerDragTop...headerDragTop + headerDragHeight).contains(value.startLocation.y)
    }

    private func syncMorph() {
        morph.update(
            stage: metrics.stage(nearest: height),
            expansion: metrics.headerExpansionProgress(for: height))
    }
}
