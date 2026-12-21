import RailCore
import SwiftUI

/// What a trip still lacks after the automatic sources ran. Counted, never
/// filled: the reader enters what is left by hand.
struct MissingTripDetails: Equatable {
    var vehicleType: Bool
    var departurePlatform: Bool
    var arrivalPlatform: Bool
    /// Ridden stops between the ends with no platform.
    var otherPlatforms: Int

    init(train: Train, departurePlatform: Int?, arrivalPlatform: Int?) {
        vehicleType = (train.vehicleType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        self.departurePlatform = departurePlatform == nil
        self.arrivalPlatform = arrivalPlatform == nil
        otherPlatforms = train.stops.count > 2
            ? train.stops.dropFirst().dropLast().filter {
                $0.platformNumber == nil && $0.rideSegment && $0.stopType != "pass"
            }.count
            : 0
    }

    var isEmpty: Bool { !vehicleType && !departurePlatform && !arrivalPlatform && otherPlatforms == 0 }
    var platformCount: Int { (departurePlatform ? 1 : 0) + (arrivalPlatform ? 1 : 0) + otherPlatforms }
}

/// Platform entry uses the same navigation column as station selection.
struct PlatformEntryBadge: View {
    @Environment(AppLocalization.self) private var localization
    @Binding var platform: Int?
    let identifier: String
    @Environment(\.platformEntry) private var openPlatform

    var body: some View {
        Button {
            RailTrace.mark("Button")
            openPlatform?($platform)
        } label: {
            Text(platform.map { localization.text(
                "ios.detail.platformValue", params: ["number": .number(Double($0))]) }
                ?? localization.text("ios.newTrip.platformAdd", fallback: "+ Platform"))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(platform == nil ? RailPalette.accent : Color.primary)
                .padding(.horizontal, RailSpacing.s8)
                .padding(.vertical, RailSpacing.s4)
                .background(
                    platform == nil ? RailPalette.accent.opacity(0.12) : RailPalette.control,
                    in: Capsule())
                .frame(minHeight: RailSize.touch)
                .contentShape(Rectangle())
        }
        .jtmBorderlessAction()
        .accessibilityIdentifier(identifier)
    }
}

private struct PlatformEntryKey: EnvironmentKey {
    static let defaultValue: (@MainActor @Sendable (Binding<Int?>) -> Void)? = nil
}

extension EnvironmentValues {
    var platformEntry: (@MainActor @Sendable (Binding<Int?>) -> Void)? {
        get { self[PlatformEntryKey.self] }
        set { self[PlatformEntryKey.self] = newValue }
    }
}

struct PlatformEntryNavigation: ViewModifier {
    @Environment(AppLocalization.self) private var localization
    @State private var target: Binding<Int?>?
    func body(content: Content) -> some View {
        content
            .environment(\.platformEntry, { target = $0 })
            .navigationDestination(isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } })) {
                if let target {
                    ScrollView {
                        PlatformPad(platform: target) { self.target = nil }.frame(maxWidth: .infinity)
                    }
                    .navigationTitle(localization.text("ios.newTrip.platforms"))
                    .railInlineNavigation()
                }
            }
    }
}

/// 1–20 as one grid of keys, an "other number" field, and Clear.
private struct PlatformPad: View {
    @Environment(AppLocalization.self) private var localization
    @Binding var platform: Int?
    let done: () -> Void
    @State private var other = ""

    @ScaledMetric(relativeTo: .body) private var otherFieldWidth: CGFloat = 96
    private static let keyColumns = 5

    private let columns = Array(repeating: GridItem(.fixed(RailSize.touch), spacing: RailSpacing.s4),
                                count: PlatformPad.keyColumns)
    /// Key columns at touch size plus their gaps and the content padding.
    private let padWidth = CGFloat(PlatformPad.keyColumns) * RailSize.touch
        + CGFloat(PlatformPad.keyColumns - 1) * RailSpacing.s4 + 2 * RailSpacing.s12

    var body: some View {
        VStack(spacing: RailSpacing.s8) {
            LazyVGrid(columns: columns, spacing: RailSpacing.s4) {
                ForEach(1...20, id: \.self) { number in
                    Button {
                        RailTrace.mark("Button")
                        platform = number
                        done()
                    } label: {
                        Text(String(number))
                            .font(.body.monospacedDigit())
                            .frame(minWidth: RailSize.touch, minHeight: RailSize.touch)
                            .background(
                                platform == number ? RailPalette.accent : RailPalette.control,
                                in: RoundedRectangle(cornerRadius: RailRadius.control, style: .continuous))
                            .foregroundStyle(platform == number ? Color.white : Color.primary)
                    }
                    .buttonStyle(RailPressStyle())
                    .accessibilityIdentifier("platformPadKey-\(number)")
                }
            }
            HStack(spacing: RailSpacing.s8) {
                TextField(localization.text("ios.newTrip.platformOther", fallback: "Other"), text: ($other).railTraced("TextField"))
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: otherFieldWidth)
                    .onSubmit({ [perform = commitOther] in RailTrace.mark("onSubmit"); perform() })
                Button(localization.text("ios.done", fallback: "Done"), action: { [perform = commitOther] in RailTrace.mark("Button"); perform() })
                    .lineLimit(1).fixedSize()
                    .disabled(Int(other) == nil)
                Spacer(minLength: 0)
                Button(localization.text("ios.newTrip.platformClear", fallback: "Clear"), role: .destructive) {
                    RailTrace.mark("Button")
                    platform = nil
                    done()
                }
                .lineLimit(1).fixedSize()
                .disabled(platform == nil)
            }
        }
        .padding(RailSpacing.s12)
        // At least the key grid; wider when large text needs it for the bottom row.
        .frame(minWidth: padWidth)
    }

    private func commitOther() {
        // The record allows any whole number from 0; letters do not fit it.
        guard let value = Int(other.trimmingCharacters(in: .whitespaces)), value >= 0 else { return }
        platform = value
        done()
    }
}

/// Vehicle type: suggestions for this trip first, then free text. A page
/// pushed in the editor's navigation stack.
struct VehiclePickerView: View {
    @Environment(AppLocalization.self) private var localization
    @Environment(\.dismiss) private var dismiss
    @Binding var vehicleType: String?
    let suggestions: [String]
    @State private var typed = ""

    var body: some View {
        RailMenuList {
            Section {
                HStack {
                    TextField(localization.text("ios.editor.vehicleType"), text: ($typed).railTraced("TextField"))
                        .submitLabel(.done)
                        .onSubmit({ [perform = commitTyped] in RailTrace.mark("onSubmit"); perform() })
                        .accessibilityIdentifier("vehiclePickerField")
                    Button(localization.text("ios.done", fallback: "Done"), action: { [perform = commitTyped] in RailTrace.mark("Button"); perform() })
                        .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if !suggestions.isEmpty {
                Section(localization.text("ios.newTrip.vehicleSuggestions", fallback: "Suggestions")) {
                    ForEach(suggestions, id: \.self) { value in
                        RailChoiceRow(value, isSelected: vehicleType == value) {
                            vehicleType = value
                            dismiss()
                        }
                        .accessibilityIdentifier("vehiclePickerSuggestion-\(value)")
                    }
                }
            }
            if vehicleType != nil {
                Section {
                    Button(localization.text("ios.newTrip.platformClear", fallback: "Clear"), role: .destructive) {
                        RailTrace.mark("Button")
                        vehicleType = nil
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(localization.text("ios.editor.vehicleType"))
        .railInlineNavigation()
        .onAppear { typed = vehicleType ?? "" }
    }

    private func commitTyped() {
        let value = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        vehicleType = value
        dismiss()
    }

    /// Vehicle types the reader used on the same lines or the same train,
    /// most frequent first, then any they used recently.
    static func suggestions(for train: Train, among saved: [Train]) -> [String] {
        let lines = Set((train.routeSections ?? []).flatMap { $0.lineIDs ?? [] })
        let number = train.number.trimmingCharacters(in: .whitespacesAndNewlines)
        var near: [String: Int] = [:]
        var recent: [String] = []
        for other in saved where other.id != train.id {
            guard let value = other.vehicleType?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { continue }
            let otherLines = Set((other.routeSections ?? []).flatMap { $0.lineIDs ?? [] })
            if (!number.isEmpty && other.number == number) || !lines.isDisjoint(with: otherLines) {
                near[value, default: 0] += 1
            }
            if !recent.contains(value) { recent.append(value) }
        }
        let ranked = near.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        return Array((ranked + recent.filter { !ranked.contains($0) }).prefix(12))
    }
}
