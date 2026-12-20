import SwiftUI

/// Group and year selection share a scrollable row with a stationary status icon.
struct StatisticsScopeBar<Value: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var highlight
    let symbol: String
    let allLabel: String
    let options: [(id: Value, title: String)]
    let selection: Value?
    let accessibilityPrefix: String
    let allID: String
    var updating: String? = nil
    let select: (Value?) -> Void

    var body: some View {
        HStack(spacing: RailSpacing.s4) {
            Group {
                if let updating {
                    ProgressView().controlSize(.small).accessibilityLabel(updating)
                } else {
                    Image(systemName: symbol).accessibilityHidden(true)
                }
            }
            .frame(width: 22)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, RailSpacing.s4)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: RailSpacing.s4) {
                        choice(allLabel, value: nil)
                        ForEach(options, id: \.id) { item in
                            choice(item.title, value: item.id)
                        }
                    }
                    .railAnimation(RailMotion.selection, value: selection, reduceMotion: reduceMotion)
                }
                .contentMargins(.bottom, 0, for: .scrollContent)
                .scrollIndicators(.hidden)
                .onChange(of: selection, initial: true) { old, value in
                    withAnimation(old == value || reduceMotion ? nil : RailMotion.selection) {
                        proxy.scrollTo(identifier(for: value), anchor: .center)
                    }
                }
            }
        }
    }

    private func choice(_ label: String, value: Value?) -> some View {
        let selected = selection == value
        return Button {
            RailTrace.mark("Button")
            select(value)
        } label: {
            Text(label)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(selected ? RailPalette.accent : .statsCaption)
                .padding(.horizontal, RailSpacing.s12)
                .frame(minHeight: WorkspaceMenuMetrics.buttonSide)
                .background {
                    if selected {
                        Capsule().fill(RailPalette.selection)
                            .railSelectionIndicator(in: highlight, reduceMotion: reduceMotion)
                    }
                }
                .railMinimumTouchTarget()
                .contentShape(Rectangle())
        }
        .buttonStyle(RailPressStyle())
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier(for: value))
        .id(identifier(for: value))
    }

    private func identifier(for value: Value?) -> String {
        "\(accessibilityPrefix)-\(value.map { String(describing: $0) } ?? allID)"
    }
}
