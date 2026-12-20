import SwiftUI

/// The one Copy/Share pair for a station row's context menu. Every surface
/// that shows a station — editor, picker, completion, ride detail — offers
/// the same two verbs on the same resolved copy text; only how that text is
/// resolved differs, and that stays at the call site.
struct StationCopyShareMenuItems: View {
    @Environment(AppLocalization.self) private var localization

    private let resolveText: () -> String

    init(_ text: String) { resolveText = { text } }

    // SwiftUI constructs the contextMenu value while laying out each row.
    // Keep catalog-backed labels lazy until it asks for the menu contents.
    init(resolving text: @escaping () -> String) { resolveText = text }

    var body: some View {
        let text = resolveText()
        Button {
            RailTrace.mark("Button")
            StationQualifierCopy.copy(text)
        } label: {
            Label(localization.text("ios.editor.copyStation", fallback: "Copy"),
                  systemImage: "doc.on.doc")
        }
        ShareLink(item: text) {
            Label(localization.text("ios.share", fallback: "Share"),
                  systemImage: "square.and.arrow.up")
        }.railTraceTap("ShareLink")
    }
}
