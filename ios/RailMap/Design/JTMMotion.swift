import SwiftUI

#if os(iOS) && !targetEnvironment(macCatalyst)
/// The map and interactive detent updates never inherit a page animation.
enum JTMMotion {
    static let cardResponse = 0.32
    static let card = Animation.spring(response: cardResponse, dampingFraction: 0.88)
    // A critically damped spring keeps the reveal and its inverse in bounds.
    static let tripDuration = 0.44
    static let tripCard = Animation.smooth(duration: tripDuration)
    static let navigation = Animation.spring(response: 0.32, dampingFraction: 0.92)
    static let drawer = Animation.interactiveSpring(response: 0.32, dampingFraction: 0.9)
    static let layout = Animation.snappy(duration: 0.28, extraBounce: 0.02)
    static let press = Animation.spring(duration: 0.16, bounce: 0.12)
    static let fade = Animation.spring(response: 0.16, dampingFraction: 1, blendDuration: 0.08)
    static let counter = Animation.spring(response: 0.30, dampingFraction: 0.86)

    @MainActor static func speed(_ animation: Animation) -> Animation {
        #if DEBUG
        return animation.speed(PanelInspector.shared.speed)
        #else
        return animation
        #endif
    }

    @MainActor static func action(_ name: String) {
        #if DEBUG
        RailEvents.record(.action, name)
        #endif
    }
}

extension EnvironmentValues {
    @Entry var groupOrigin: Namespace.ID?
}

struct GroupOrigin: ViewModifier {
    @Environment(\.groupOrigin) private var space
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        if #available(iOS 18, *), let space, !reduced {
            content.matchedTransitionSource(id: "groups", in: space)
        } else { content }
    }
}

extension View {
    @ViewBuilder func groupArrival(in space: Namespace.ID, reduced: Bool) -> some View {
        if #available(iOS 18, *), !reduced {
            navigationTransition(.zoom(sourceID: "groups", in: space))
        } else {
            jtmMenuArrival(.topTrailing)
        }
    }
}

struct JTMButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.railMinimumTouchTarget().railPressFeedback(configuration.isPressed)
    }
}

struct JTMMenuArrival: ViewModifier {
    let anchor: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduced ? 1 : 0.965, anchor: anchor)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(reduced ? JTMMotion.fade : JTMMotion.speed(JTMMotion.navigation)) {
                    shown = true
                }
                JTMMotion.action("menu opened")
            }
            .onDisappear {
                shown = false
                JTMMotion.action("menu closed")
            }
    }
}

extension View {
    func jtmMenuArrival(_ anchor: UnitPoint) -> some View {
        modifier(JTMMenuArrival(anchor: anchor))
    }
}
#else
extension View {
    func jtmMenuArrival(_ anchor: UnitPoint) -> some View { self }
}
#endif

extension View {
    func jtmBorderlessAction() -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        buttonStyle(JTMButtonStyle()).foregroundStyle(.tint)
        #else
        buttonStyle(.borderless)
        #endif
    }

    func jtmPlainAction() -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        buttonStyle(JTMButtonStyle())
        #else
        buttonStyle(.plain)
        #endif
    }
}

/// The track owns its dimensions. Only the selected background changes frames.
struct JTMSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let choices: [Value]
    let label: (Value) -> String

    init(_ title: String, selection: Binding<Value>, choices: [Value], label: @escaping (Value) -> String) {
        self.title = title
        _selection = selection
        self.choices = choices
        self.label = label
    }

    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var track

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.self) { choice in
                let active = selection == choice
                Button {
                    RailTrace.mark("Button")
                    guard !active else { return }
                    JTMMotion.action("segment selected")
                    selection = choice
                } label: {
                    Text(label(choice))
                        .font(.subheadline.weight(active ? .semibold : .regular))
                        .contentTransition(reduced ? .opacity : .interpolate)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if active {
                                Capsule().fill(Color(uiColor: .systemBackground))
                                    .railSelectionIndicator(in: track, reduceMotion: reduced)
                            }
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(RailPressStyle())
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .background { Capsule().fill(RailPalette.control).padding(.vertical, 3) }
        .animation(reduced ? JTMMotion.fade : JTMMotion.speed(JTMMotion.layout), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
    #else
    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(choices, id: \.self) { choice in Text(label(choice)).tag(choice) }
        }.pickerStyle(.segmented)
    }
    #endif
}
