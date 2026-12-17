import SwiftUI

/// Stringers Flighty, adapted for the RailMap composer. See docs/design/share.
enum ShareTheme {
    static let panel = Color(red: 19/255, green: 20/255, blue: 23/255)
    static let secondary = Color(red: 29/255, green: 31/255, blue: 35/255)
    static let muted = Color.secondary
    static let action = Color(red: 0, green: 0.6, blue: 1)
    static let rule = Color.primary.opacity(0.12)
    static let flapTop = Color(red: 36/255, green: 38/255, blue: 43/255)
    static let flapBottom = Color(red: 27/255, green: 29/255, blue: 33/255)
    static let radius: CGFloat = 24
    static let padding: CGFloat = 18
    static let gap: CGFloat = 28
    static let rail: CGFloat = 328
    static let ink = Color(red: 0.045, green: 0.14, blue: 0.22)
}

struct ShareResolution: View {
    let size: CGSize
    @ScaledMetric(relativeTo: .headline) private var digit: CGFloat = 25

    var body: some View {
        HStack(spacing: 7) {
            number(size.width)
            Text("×").font(.headline).foregroundStyle(ShareTheme.muted)
            number(size.height)
            Spacer(minLength: 0)
            Text(verbatim: "PNG").font(.caption.weight(.semibold)).foregroundStyle(ShareTheme.muted)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PNG \(Int(size.width)) × \(Int(size.height))")
    }

    private func number(_ value: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(String(Int(value)).enumerated()), id: \.offset) { _, character in
                Text(verbatim: String(character))
                    .font(.system(size: digit, weight: .bold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(width: 0.78 * digit, height: 1.3 * digit)
                    .background {
                        VStack(spacing: 0) { ShareTheme.flapTop; ShareTheme.flapBottom }
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .overlay { Color.black.frame(height: 1) }
            }
        }
    }
}

struct ShareActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(enabled ? Color.black : ShareTheme.muted)
            .background(enabled ? ShareTheme.action : ShareTheme.secondary,
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .railPressFeedback(configuration.isPressed)
            #else
            .opacity(configuration.isPressed ? 0.72 : 1)
            #endif
            .contentShape(Rectangle())
    }
}
