import SwiftUI

/// One layout for editor section headers, including headers with a trailing value.
struct EditorSectionHeading: View {
    let title: String
    let symbol: String

    init(_ title: String, _ symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: RailSpacing.s8) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textCase(nil)
        .accessibilityAddTraits(.isHeader)
        .padding(.vertical, RailSpacing.s4)
    }
}

extension View {
    func tripEntryForm() -> some View {
        self
            .scrollContentBackground(.hidden)
            .contentMargins(.top, RailSpacing.s12, for: .scrollContent)
            .contentMargins(.horizontal, RailSpacing.screenInset, for: .scrollContent)
            .listSectionSpacing(RailSpacing.sectionGap)
            .environment(\.defaultMinListRowHeight, RailSize.touch)
            .listRowSpacing(0)
    }
}

/// Choices push into the map's existing editor column on phone, iPad and Mac.
struct TripChoiceList<Value: Hashable>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let values: [Value]
    @Binding var selection: Value
    let label: (Value) -> String

    var body: some View {
        List(values, id: \.self) { value in
            Button {
                RailTrace.mark("Button")
                selection = value
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Text(label(value)).foregroundStyle(.primary)
                    Spacer()
                    if selection == value {
                        Image(systemName: "checkmark").foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: RailSize.touch)
                .contentShape(.rect)
            }
            .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
            .accessibilityAddTraits(selection == value ? [.isSelected] : [])
            .listRowBackground(RailPalette.panel)
        }
        .navigationTitle(title)
        .railInlineNavigation()
    }
}
