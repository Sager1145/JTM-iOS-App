import RailApplication
import RailCore
import SwiftUI

/// The import screen: choose, check, confirm, watch, and be told what happened.
///
/// The web app's paste box has two buttons — 驗證匯入 JSON and 開始載入／逐條匯入
/// — and the second one commits without ever showing what it is about to do.
/// The order here is the spec's (§8.7): parse and validate first, always;
/// show the scope and the mode; commit only from a screen that has already
/// said what will be added, replaced and kept.
struct DataImportView: View {
    @Environment(AppLocalization.self) private var localization
    @Environment(\.dismiss) private var dismiss
    @Bindable var flow: ImportFlow
    @Bindable var itineraries: ItineraryStore
    @Bindable var library: RideLibrary

    @State private var replacement: Replacement?
    private struct Replacement: Identifiable {
        let id: UInt64
        let detail: String
    }

    private func replacementDetail(_ report: ImportPreflight.Report) -> String {
        localization.text("data.modeReplaceDetail", params: [
            "kept": .number(Double(report.replaced)),
            "count": .number(Double(report.added)),
        ])
    }

    var body: some View {
        NavigationStack {
            RailMenuForm {
                if flow.phaseKind != .finished {
                    sourceSection
                    if !flow.isRunning { modeSection }
                }
                phaseSection
            }
            .accessibilityIdentifier("importForm")
            .alert(item: $replacement) { request in
                Alert(
                    title: Text(localization.text("data.modeReplace")),
                    message: Text(request.detail),
                    primaryButton: .destructive(Text(localization.text("data.modeReplace"))) {
                        flow.commit(itineraries: itineraries, library: library,
                                    confirmedReplacement: request.id)
                    },
                    secondaryButton: .cancel(Text(localization.text("ios.cancel"))))
            }
            .navigationTitle(localization.text("sec.import", fallback: "Import"))
            .railInlineNavigation()
            .toolbar {
                RailEditingToolbar(
                    cancelTitle: Text(localization.text(flow.phaseKind == .finished ? "ios.done" : "ios.cancel")),
                    cancelID: "importCancel",
                    cancelDisabled: !flow.canCancel,
                    onCancel: {
                        if flow.phaseKind != .finished { flow.cancel() }
                        dismiss()
                    })
            }
            .railPinnedBar(edge: .bottom) { actionBar }
            // §10.2: an import finishes on a screen the reader may not be
            // looking at, and a result that only appears is a result a screen
            // reader never mentions. Announced once per outcome — polite for
            // "done", assertive for the failure that stopped it — rather than
            // as a live region on the section, which would re-read the whole
            // summary every time the progress number moved.
            .onChange(of: flow.phaseKind) { _, kind in
                #if DEBUG
                RailTrace.record("import.phase", String(describing: kind))
                #endif
                switch kind {
                case .checked:
                    if case .checked(let report) = flow.phase, let issue = report.issues.first {
                        announce(localization.text("data.errorImportTitle") + " " + issue.detail, assertive: true)
                    }
                case .finished:
                    announce(localization.text("data.importDoneShort"), assertive: false)
                case .failed:
                    announce(localization.text("data.errorImportTitle"), assertive: true)
                default: break
                }
            }
            // Finder can open a document before the library finishes loading.
            .task(id: itineraries.canReplace) {
                flow.prepareForPresentation()
                guard itineraries.canReplace else { return }
                // A file the reader has just chosen needs no typing, so the
                // check starts by itself. Pasted text does not: checking on
                // every keystroke would report errors about a half-typed
                // document.
                if case .editing = flow.phase, flow.origin != .pasted, !flow.text.isEmpty {
                    flow.check(itineraries: itineraries)
                }
            }
        }
    }

    // MARK: - source

    @ViewBuilder
    private var sourceSection: some View {
        Section {
            switch flow.origin {
            case .file(let name):
                LabeledContent(localization.text("btn.openLocal", fallback: "Open JSON")) {
                    Text(name).lineLimit(2).multilineTextAlignment(.trailing)
                }
                DisclosureGroup(localization.text("sec.rawPreview", fallback: "Raw JSON preview")) {
                    Text(flow.text.prefix(4000))
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                    if flow.text.count > 4000 {
                        Text(localization.text("data.previewTruncated"))
                            .railText(.tertiary)
                    }
                }
            case .pasted:
                // A system paste control, so "Paste journey data" pastes: the
                // text arrives and the check starts, as it does for a chosen
                // file. Typing still waits for "Validate JSON" (audit A20).
                PasteButton(payloadType: String.self) { strings in
                    guard let pasted = strings.first, !pasted.isEmpty else { return }
                    // `load` resets the region and detection first, so the
                    // check below runs against the region the text names.
                    flow.load(pasted, origin: .pasted)
                    flow.prepareForPresentation()
                    flow.check(itineraries: itineraries)
                }
                .disabled(flow.isRunning)
                .accessibilityIdentifier("importPasteButton")
                Group {
                    #if targetEnvironment(macCatalyst)
                    ImportJSONEditor(text: ($flow.text).railTraced("TextEditor"))
                    #else
                    TextEditor(text: ($flow.text).railTraced("TextEditor"))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    #endif
                }
                    .accessibilityIdentifier("importText")
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: RailSize.textEditorMinHeight)
                    .disabled(flow.isRunning)
                    .overlay(alignment: .topLeading) {
                        if flow.text.isEmpty {
                            Text(localization.text("data.pasteHint"))
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .padding(.top, RailSpacing.s8)
                                .allowsHitTesting(false)
                        }
                    }
            }
        } header: {
            Text(localization.text("sec.importPaste", fallback: "JSON"))
        } footer: {
            if case .pasted = flow.origin {
                Text(localization.text("data.pasteCheck"))
            }
        }
    }

    // MARK: - mode

    @ViewBuilder
    private var modeSection: some View {
        Section {
            Picker(
                localization.text("country.label", fallback: "Region"), selection: ($flow.region).railTraced("Picker")
            ) {
                ForEach(Region.enabledOrdered) { entry in
                    Text(localization.text(entry.localizationKey, fallback: entry.fallbackName))
                        .tag(entry)
                }
            }
            .accessibilityIdentifier("importRegion")
            .onChange(of: flow.region) {
                if flow.report != nil { flow.check(itineraries: itineraries) }
            }
            if let detectedRegion = flow.detectedRegion, detectedRegion == flow.region {
                Text(
                    localization.text(
                        "data.regionDetected", params: ["region": .string(regionName)])
                )
                .railText(.secondary)
            }

            if flow.phaseKind != .finished {
                JourneyGroupDestinationFields(destination: $flow.destination, groups: itineraries.orderedJourneyGroups)
            }

            JTMSegments(localization.text("data.importMode"), selection: ($flow.mode).railTraced("JTMSegments"), choices: ImportPreflight.Mode.allCases) { mode in
                localization.text(mode.titleKey)
            }
            .onChange(of: flow.mode) {
                // A report is an answer about one mode. Changing the mode
                // makes it an answer to a question nobody asked any more.
                if flow.report != nil {
                    flow.check(itineraries: itineraries)
                }
            }

            VStack(alignment: .leading, spacing: RailSpacing.s4) {
                Text(
                    localization.text(
                        flow.mode.detailKey, params: [
                            "kept": .number(Double(currentCount)),
                            "count": .number(Double(flow.report?.documentCount ?? 0)),
                        ])
                )
                if flow.mode == .append {
                    Text(
                        localization.text(
                            "data.appendIdRule", params: ["example": .string(renameExample)])
                    )
                    .foregroundStyle(.secondary)
                }
            }
            .font(.footnote) // ui-token-ok: form section help text
            .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text(localization.text("data.importMode"))
        }
    }

    // MARK: - phases

    @ViewBuilder
    private var phaseSection: some View {
        switch flow.phase {
        case .editing:
            EmptyView()
        case .checking(let summary), .importing(let summary):
            Section {
                DataProgressSummaryView(summary: summary, visibility: flow.visibility) {
                    flow.cancel()
                }
                if case .importing = flow.phase {
                    Text(localization.text("data.stageInteractive"))
                        .railText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .checked(let report):
            preflightSections(report)
        case .finished(let outcome):
            Section {
                Label {
                    VStack(alignment: .leading, spacing: RailSpacing.s4) {
                        Text(
                            localization.text(
                                outcome.imported == 1 && localization.language == .en ? "data.importDoneOne" : "data.importDone",
                                params: ["count": .number(Double(outcome.imported))])
                        )
                        if outcome.renamed > 0 {
                            Text(
                                localization.text(
                                    "data.importDoneRenamed", params: ["count": .number(Double(outcome.renamed))])
                            )
                            .railText(.secondary)
                        }
                        if flow.mode == .replaceAll, library.backup != nil {
                            Text(localization.text("data.importRecoveryHint"))
                                .railText(.secondary)
                        }
                        Text(localization.text("data.routesLater"))
                            .railText(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                if let saveError = outcome.saveError {
                    DataErrorCard(
                        title: localization.text("data.saveFailedTitle"),
                        detail: saveError,
                        kept: localization.text("data.saveFailedKept"))
                }
            }
        case .failed(let failure):
            Section {
                if failure.neutral {
                    Label(
                        localization.text("data.importCancelled"),
                        systemImage: "xmark.circle"
                    )
                    .foregroundStyle(.secondary)
                } else {
                    DataErrorCard(
                        title: localization.text("data.errorImportTitle"),
                        detail: failure.title,
                        kept: localization.text(
                            "data.errorKept", params: ["count": .number(Double(failure.keptCount))]))
                }
            }
        }
    }

    @ViewBuilder
    private func preflightSections(_ report: ImportPreflight.Report) -> some View {
        Section {
            LabeledContent(localization.text("data.preflightTarget")) {
                Text(regionName)
            }
            LabeledContent(localization.text("data.journeysInFile")) {
                Text(count(report.documentCount)).monospacedDigit()
            }
            if let schema = report.schemaVersion {
                LabeledContent(localization.text("data.schemaVersion")) {
                    Text(schema).monospacedDigit()
                }
            }
            VStack(alignment: .leading, spacing: RailSpacing.s4) {
                Text(localization.text("data.preflightRegionNote", params: ["region": .string(regionName)]))
                Text(localization.text("data.preflightDateNote"))
            }
            .railText(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text(localization.text("data.preflight"))
        }

        Section {
            scopeRow("data.willAdd", report.added, emphasis: true)
            scopeRow("data.willReplace", report.replaced, emphasis: report.replaced > 0)
            scopeRow("data.willKeep", report.kept, emphasis: false)
            if !report.renames.isEmpty {
                DisclosureGroup {
                    ForEach(report.renames) { rename in
                        Text(
                            localization.text(
                                "data.renameList", params: ["from": .string(rename.from), "to": .string(rename.to)])
                        )
                        .font(.system(.footnote, design: .monospaced))
                    }
                } label: {
                    scopeLabel("data.willRename", report.renames.count)
                }
            }
            if !report.crossRegionRows.isEmpty {
                RailStatusLabel(
                    kind: .warning,
                    text: localization.text("ios.import.regionsNotConnected")
                        + " (\(report.crossRegionRows.count))")
                .accessibilityIdentifier("importCrossRegionWarning")
            }
        }

        if !report.issues.isEmpty {
            Section {
                DataErrorCard(
                    title: localization.text("data.errorImportTitle"),
                    detail: localization.text(
                        report.issues.count == 1 && localization.language == .en ? "data.importBlockedOne" : "data.importBlocked",
                        params: ["count": .number(Double(report.issues.count))]),
                    kept: localization.text(
                        "data.errorKept", params: ["count": .number(Double(currentCount))]))
                ForEach(report.issues.prefix(12)) { issue in
                    DataIssueRow(issue: issue)
                }
                if report.issues.count > 12 {
                    Text(
                        localization.text(
                            "data.moreIssues", params: ["count": .number(Double(report.issues.count - 12))])
                    )
                    .railText(.secondary)
                }
            } header: {
                Text(localization.text("data.problems"))
            }
        }
    }

    @ViewBuilder
    private func scopeRow(_ key: String, _ value: Int, emphasis: Bool) -> some View {
        LabeledContent {
            Text(count(value))
                .monospacedDigit()
                .fontWeight(emphasis ? .semibold : .regular)
        } label: {
            Text(localization.text(key))
        }
    }

    private func scopeLabel(_ key: String, _ value: Int) -> some View {
        LabeledContent {
            Text(count(value)).monospacedDigit()
        } label: {
            Text(localization.text(key))
        }
    }

    // The detailed issue list can be below the fold on a short window.
    private func pinnedIssue(_ detail: String) -> some View {
        Label {
            Text(detail).lineLimit(3)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("importPreflightError")
    }

    // MARK: - the one prominent action

    @ViewBuilder
    private var actionBar: some View {
        VStack(spacing: RailSpacing.s8) {
            switch flow.phase {
            case .editing:
                Button {
                    RailTrace.mark("Button")
                    flow.check(itineraries: itineraries)
                } label: {
                    Text(localization.text("btn.validate", fallback: "Validate JSON"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.railPrimary(fillsWidth: true))
                .disabled(!itineraries.canReplace || flow.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("importValidate")
            case .checking, .importing:
                Button(role: .cancel) { RailTrace.mark("Button"); flow.cancel() } label: {
                    Text(localization.text("ios.cancel", fallback: "Cancel"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.railSecondary(fillsWidth: true))
                .disabled(!flow.canCancel)
            case .checked(let report):
                if report.isCommittable {
                    if report.mode == .replaceAll && report.replaced > 0 {
                        Text(replacementDetail(report))
                            .font(.footnote.bold())
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("importReplacementWarning")
                    }
                    Button {
                        RailTrace.mark("Button")
                        if report.mode == .replaceAll && report.replaced > 0 {
                            replacement = Replacement(id: flow.reviewRevision, detail: replacementDetail(report))
                        } else {
                            flow.commit(itineraries: itineraries, library: library)
                        }
                    } label: {
                        Text(
                            localization.text(
                                report.added == 1 && localization.language == .en ? "data.startImportOne" : "data.startImport",
                                params: ["count": .number(Double(report.added))])
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.railPrimary(fillsWidth: true))
                    .disabled(!itineraries.canReplace || !flow.destination.isValid(in: itineraries.orderedJourneyGroups))
                    .accessibilityIdentifier("importCommit")
                } else {
                    if let issue = report.issues.first {
                        pinnedIssue(issue.detail)
                    }
                    // §3.3: an import that failed its preflight gets no
                    // prominent button. Fixing the input is the action.
                    Button {
                        RailTrace.mark("Button")
                        flow.check(itineraries: itineraries)
                    } label: {
                        Text(localization.text("data.recheck")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.railSecondary(fillsWidth: true))
                }
            case .finished:
                Button { RailTrace.mark("Button"); dismiss() } label: {
                    Text(localization.text("ios.done", fallback: "Done"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.railPrimary(fillsWidth: true))
            case .failed(let failure):
                if !failure.neutral {
                    pinnedIssue(failure.title)
                }
                Button {
                    RailTrace.mark("Button")
                    flow.reset()
                } label: {
                    Text(localization.text("data.recheck")).frame(maxWidth: .infinity)
                }
                .buttonStyle(.railSecondary(fillsWidth: true))
            }
        }
        .railActionBar()
    }

    // MARK: - helpers

    private var currentCount: Int { itineraries.store?.trains.count ?? 0 }

    private var regionName: String {
        localization.text(flow.region.localizationKey, fallback: flow.region.fallbackName)
    }

    /// What a renamed id looks like, taken from the rule rather than invented:
    /// `makeUniqueTrainId` appends `-2`, `-3`, … to the base.
    private var renameExample: String {
        (itineraries.store?.trains.first?.id).map { "\($0)-2" } ?? "odr_001-2"
    }

    private func count(_ value: Int) -> String {
        value.formatted(.number.grouping(.never))
    }

    private func announce(_ message: String, assertive: Bool) {
        var announcement = AttributedString(message)
        announcement.accessibilitySpeechAnnouncementPriority = assertive ? .high : .default
        AccessibilityNotification.Announcement(announcement).post()
    }
}

/// §7.8 rendered: stage first, count second, cancel where it is safe.
struct DataProgressSummaryView: View {
    @Environment(AppLocalization.self) private var localization
    let summary: ProgressSummary
    let visibility: ProgressVisibility
    var onCancel: (() -> Void)?

    var body: some View {
        if case .quiet = visibility {
            // Under ~400 ms nothing is shown at all (§13.2). The row still
            // exists so the section does not resize when it appears.
            Color.clear.frame(height: 0)
        } else {
            VStack(alignment: .leading, spacing: RailSpacing.s8) {
                HStack {
                    Text(stageText)
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                    Spacer()
                    if summary.canCancel, let onCancel {
                        Button(localization.text("ios.cancel", fallback: "Cancel"), action: { [perform = onCancel] in RailTrace.mark("Button"); perform() })
                            .font(.subheadline)
                    }
                }
                if showsQuantitative, let fraction = summary.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                if !summary.canInteract {
                    Text(localization.text("data.stageSaving"))
                        .railText(.tertiary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(stageText)
        }
    }

    private var showsQuantitative: Bool {
        if case .quantitative = visibility { return summary.total != nil }
        return false
    }

    private var stageText: String {
        guard showsQuantitative, let completed = summary.completed, let total = summary.total
        else {
            return localization.text(summary.stage.plainKey)
        }
        return localization.text(
            summary.stage.countedKey, params: ["count": .number(Double(completed)), "total": .number(Double(total))])
    }
}

/// One problem, with the position §8.7 requires: a JSON path, a journey id, or
/// a stop number — whichever the document actually gives.
struct DataIssueRow: View {
    @Environment(AppLocalization.self) private var localization
    let issue: ImportPreflight.Issue

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s2) {
            Text(issue.detail)
                .railText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(location)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var location: String {
        var parts: [String] = []
        if let path = issue.path {
            parts.append(localization.text("data.issueAt", params: ["path": .string(path)]))
        } else {
            parts.append(
                localization.text(
                    "data.issueAt",
                    params: ["path": .string(localization.text("data.issueDocumentRoot"))]))
        }
        if let id = issue.trainID, !id.isEmpty {
            parts.append(localization.text("data.issueTrainID", params: ["id": .string(id)]))
        }
        return parts.joined(separator: " · ")
    }
}

/// The §13.3 shape: what happened, what it affected, what was kept. The fourth
/// part — what to do next — is the surrounding screen's action bar, because
/// the actions belong to the state and not to the sentence.
struct DataErrorCard: View {
    let title: String
    let detail: String
    let kept: String

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
            RailStatusLabel(kind: .warning, font: .subheadline.weight(.semibold)) {
                Text(title)
            }
            Text(detail)
                .font(.subheadline)
            Text(kept)
                .railText(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if targetEnvironment(macCatalyst)
/// Catalyst snapshots the text input traits before the first editing notification.
/// Configure the JSON field before it can become first responder.
private struct ImportJSONEditor: UIViewRepresentable {
    @Binding var text: String

    final class Coordinator: NSObject, UITextViewDelegate {
        var binding: Binding<String>
        init(_ binding: Binding<String>) { self.binding = binding }

        func textViewDidChange(_ textView: UITextView) {
            if binding.wrappedValue != textView.text { binding.wrappedValue = textView.text ?? "" }
        }
    }

    // Catalyst accessibility clients can replace text without an editing event.
    final class JSONTextView: UITextView {
        override var text: String! {
            didSet {
                if text != oldValue { delegate?.textViewDidChange?(self) }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($text) }

    func makeUIView(context: Context) -> UITextView {
        let editor = JSONTextView()
        editor.accessibilityIdentifier = "importText"
        editor.smartQuotesType = .no
        editor.smartDashesType = .no
        editor.smartInsertDeleteType = .no
        editor.autocorrectionType = .no
        editor.autocapitalizationType = .none
        editor.spellCheckingType = .no
        editor.backgroundColor = .clear
        let font = UIFont.preferredFont(forTextStyle: .footnote)
        editor.font = .monospacedSystemFont(ofSize: font.pointSize, weight: .regular)
        editor.adjustsFontForContentSizeCategory = true
        editor.delegate = context.coordinator
        return editor
    }

    func updateUIView(_ editor: UITextView, context: Context) {
        context.coordinator.binding = $text
        editor.isEditable = context.environment.isEnabled
        if editor.text != text { editor.text = text }
    }
}
#endif
