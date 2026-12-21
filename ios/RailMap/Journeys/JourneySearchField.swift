import SwiftUI

/// §6.4's `radius-control`, a 44-point row, and the field's own clear button —
/// the three things that make this read as the system's search field rather
/// than as a text box that happens to filter a list.
///
/// A type of its own because it is the one part of the search destination that
/// owes the workspace nothing: two bindings and the reader's language, and no
/// knowledge of journeys, dates, stores or the map. It was 58 lines in the
/// middle of `RailWorkspaceView`, where the only thing separating it from the
/// statistics panel was a blank line.
struct JourneySearchField: View {
    @Binding var query: String
    /// Called when the reader submits the search.
    var onSubmit: () -> Void = {}

    /// The focus lives with the destination that owns the keyboard shortcut
    /// (⌘F focuses this field from anywhere), so it is bound in rather than
    /// declared here.
    @FocusState.Binding var isFocused: Bool
    var prompt: Text? = nil
    var fieldID = "journeySearchField"
    var isWorkspaceSearch = false

    @Environment(AppLocalization.self) private var localization
    @Environment(PanelMorph.self) private var morph: PanelMorph?

    var body: some View {
        let shape = Capsule()
        // A transparent viewport can leave a native editor in the iPad
        // accessibility tree. Keep the same resting label and row dimensions
        // but only host the interactive control when the workspace opens.
        let compact = isWorkspaceSearch && morph?.stage == .compact
        HStack(spacing: RailSpacing.s8) {
            Image(systemName: "magnifyingglass")
                .railGlyph(.inline)
                .foregroundStyle(RailPalette.detail)
                .accessibilityHidden(true)
            let hint = prompt ?? Text(localization.countryText(
                "ph.search", fallback: "Train, station, or identifier"))
            ZStack(alignment: .leading) {
                (query.isEmpty ? hint : Text(verbatim: query))
                    .foregroundStyle(query.isEmpty ? RailPalette.detail : Color.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(query.isEmpty || !isFocused ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if !compact {
                    TextField(text: ($query).railTraced("TextField"), prompt: Text("")) { hint }
                        .textFieldStyle(.plain)
                        .foregroundStyle(isFocused ? Color.primary : Color.clear)
                        .focused($isFocused)
                        .submitLabel(.search)
                        .onSubmit {
                            RailTrace.mark("onSubmit")
                            onSubmit()
                            isFocused = false
                        }
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        #if !targetEnvironment(macCatalyst)
                        .contentShape(.accessibility, Rectangle())
                        #endif
                        .accessibilityIdentifier(fieldID)
                        .transition(.identity)
                }
            }
            if !query.isEmpty {
                clearButton
                    .allowsHitTesting(!compact)
                    .accessibilityHidden(compact)
            }
        }
        .padding(.horizontal, WorkspaceMenuMetrics.fieldHorizontalInset)
        .frame(minHeight: WorkspaceMenuMetrics.touchSide)
        #if !targetEnvironment(macCatalyst)
        // Isolate the field and clear button from the list viewport's shape.
        .accessibilityElement(children: .contain)
        #endif
        .background(RailPalette.field, in: shape)
        .overlay {
            shape.strokeBorder(RailPalette.accent, lineWidth: 1.5)
                .animation(RailMotion.replace) { $0.opacity(isFocused ? 1 : 0) }
                .allowsHitTesting(false)
        }
        .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
        .padding(.top, WorkspaceMenuMetrics.contentTopInset)
        .padding(.bottom, WorkspaceMenuMetrics.contentSpacing)
        .onChange(of: morph?.stage) { _, stage in
            // Disabling the mounted viewport does not resign an existing
            // UIKit first responder. Compact must also dismiss its keyboard.
            if stage == .compact { isFocused = false }
        }
    }

    private var clearButton: some View {
        Button {
            RailTrace.mark("Button")
            query = ""
            isFocused = true
        } label: {
            Image(systemName: "xmark.circle.fill")
                .railGlyph(.inline)
                .foregroundStyle(RailPalette.detail)
                // Hit at 44, drawn at the glyph's own size — the same
                // two-numbers rule `SheetIconButton` states, and for the same
                // reason. A bare `Image` label gives the button the glyph's
                // bounds as its hit region, and `RailPressStyle` only scales
                // and dims, so this was a twenty-point target inside a field
                // whose whole job is to be typed in and cleared. The
                // `minHeight` on the row above binds the ROW, not the button
                // in it.
                .frame(width: RailSize.touch, height: RailSize.touch)
                .contentShape(.rect)
                // The enlarged target reclaims the field's own trailing inset
                // rather than pushing the glyph inward, so the mark stays
                // exactly where it was drawn. This is what UIKit's search
                // field does with its own clear button.
                .padding(.trailing, -WorkspaceMenuMetrics.fieldHorizontalInset)
        }
        .buttonStyle(RailPressStyle(dims: false))
        .accessibilityLabel(
            Text(localization.text("ios.clear", fallback: "Clear search")))
    }
}

extension View {
    /// Catalyst can leave the search drawer covering the previous title
    /// when a focused picker pops. Keep the field inside that page's bounds.
    @ViewBuilder
    func railPageSearch(
        text: Binding<String>, isPresented: Binding<Bool>? = nil,
        placement: SearchFieldPlacement = .automatic, prompt: Text? = nil,
        onSubmit: @escaping () -> Void = {}
    ) -> some View {
        #if targetEnvironment(macCatalyst)
        railPinnedBar(edge: .top) {
            PanelSearchField(query: text, presented: isPresented, prompt: prompt, submit: onSubmit)
        }
        #else
        if let isPresented {
            searchable(text: (text).railTraced("searchable"), isPresented: isPresented, placement: placement, prompt: prompt)
                .onSubmit(of: .search, { [perform = onSubmit] in RailTrace.mark("onSubmit"); perform() })
        } else {
            searchable(text: (text).railTraced("searchable"), placement: placement, prompt: prompt)
                .onSubmit(of: .search, { [perform = onSubmit] in RailTrace.mark("onSubmit"); perform() })
        }
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct PanelSearchField: View {
    @Environment(AppLocalization.self) private var localization
    @Binding var query: String
    var presented: Binding<Bool>?
    var prompt: Text?
    let submit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        JourneySearchField(
            query: $query, onSubmit: submit, isFocused: $focused,
            prompt: prompt ?? Text(localization.text("sec.search", fallback: "Search")),
            fieldID: "panelSearchField")
            .onChange(of: presented?.wrappedValue, initial: true) { _, active in
                if let active { focused = active }
            }
            .onChange(of: focused) { _, active in
                if let presented, presented.wrappedValue != active { presented.wrappedValue = active }
            }
    }
}
#endif
