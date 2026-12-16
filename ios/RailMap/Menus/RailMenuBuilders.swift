import SwiftUI

/// The one Copy/Share pair for a station row's context menu. Every surface
/// that shows a station — editor, picker, completion, ride detail — offers
/// the same two verbs on the same resolved copy text; only how that text is
/// resolved differs, and that stays at the call site.
struct StationCopyShareMenuItems: View {
    @Environment(AppLocalization.self) private var localization

    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Button {
            StationQualifierCopy.copy(text)
        } label: {
            Label(localization.text("ios.editor.copyStation", fallback: "Copy"),
                  systemImage: "doc.on.doc")
        }
        ShareLink(item: text) {
            Label(localization.text("ios.share", fallback: "Share"),
                  systemImage: "square.and.arrow.up")
        }
    }
}
