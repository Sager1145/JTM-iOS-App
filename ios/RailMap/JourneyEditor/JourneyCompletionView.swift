import RailCore
import RailPresentation
import SwiftUI

/// The completion page's own navigation stack, unless a caller's stack shows it.
private struct CompletionContainer<Content: View>: View {
    let isPushed: Bool
    @ViewBuilder let content: Content

    var body: some View {
        if isPushed { content } else { NavigationStack { content } }
    }
}

/// Completion is staged locally; only an explicit apply changes the caller's draft.
struct JourneyCompletionView: View {
    @Environment(AppLocalization.self) private var localization
    @Environment(DisplaySettings.self) private var displaySettings: DisplaySettings?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private let initialTrains: [Train]
    private let initialContext: String
    private let allowsRawImport: Bool
    /// Shown as a page pushed in the caller's navigation stack: no stack and
    /// no Cancel of its own, the system Back button leaves. The screenshot
    /// import still presents it as a sheet; it drops this flag when it pushes.
    private let isPushed: Bool
    private let onApply: ([Train]) -> Void
    /// Temporary source compatibility for callers using the former injected gate. The catalog
    /// and corresponding-time gate always runs as well, so callers cannot loosen it.
    private let callerEligibility: ((Train) -> Bool)?

    @State private var draftTrains: [Train]
    @State private var prompt = ""
    @State private var response = ""
    @FocusState private var responseFocused: Bool
    @State private var proposed: [Train]?
    @State private var failure: String?
    @State private var auth = ChatGPTSubscriptionAuth.shared
    @State private var service: ChatGPTSubscriptionService?
    @State private var models: [ChatGPTSubscriptionProtocol.Model] = []
    @State private var selectedModel = ""
    @State private var request = JourneyCompletionRequest()
    private var isWorking: Bool { request.isWorking }
    @State private var ownsLogin = false
    @State private var previewResponse = ""
    @State private var remarks = ""
    @State private var keepsRemarks = false

    @State private var rawText = ""
    @State private var rawDraft: JourneyCompletion.RawDraft?
    @State private var rawSelections: [Int: StationKey] = [:]
    @State private var rawWasConfirmed = false
    @State private var inputRevision = 0
    @State private var catalogs: [String: EditorCatalog] = [:]
    @State private var catalogsAreLoading = true

    init(
        trains: [Train], context: String = "", allowsRawImport: Bool = false, isPushed: Bool = false,
        onApply: @escaping ([Train]) -> Void,
        isEligible: ((Train) -> Bool)? = nil
    ) {
        initialTrains = trains
        initialContext = context
        self.allowsRawImport = allowsRawImport
        self.isPushed = isPushed
        self.onApply = onApply
        callerEligibility = isEligible
        _draftTrains = State(initialValue: trains)
    }

    private func text(_ key: String) -> String { localization.text("ios.ai." + key, fallback: key) }

    private func currentService() -> ChatGPTSubscriptionService {
        if let service { return service }
        let created = ChatGPTSubscriptionService(auth: .shared)
        service = created
        return created
    }

    var body: some View {
        CompletionContainer(isPushed: isPushed) {
            RailMenuForm {
                if allowsRawImport { rawImportSection }
                subscriptionSection
                promptSection
                responseSection
                if let failure { Section { RailStatusLabel(kind: .error, text: failure) } }
                if proposed != nil || draftTrains != initialTrains
                    || (keepsRemarks && !remarks.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    reviewSection
                }
            }
            .accessibilityIdentifier("aiCompletionForm")
            .navigationTitle(text("title"))
            .railInlineNavigation()
            .toolbar {
                if !isPushed {
                    RailEditingToolbar(
                        cancelTitle: Text(localization.text("ios.cancel", fallback: "Cancel")), onCancel: { dismiss() })
                }
            }
            .task {
                let region = initialTrains.first.map { Region.resolved($0).code } ?? Region.jp.code
                await RegistryIdentityLookup.waitUntilSettled(region: region)
                await prepareCatalogs()
                rebuildDraftsAfterSettle()
            }
            .onChange(of: response) { _, value in
                if value != previewResponse { proposed = nil; failure = nil }
            }
            .onChange(of: rawText) { _, value in
                guard value != rawDraft?.sourceText else { return }
                rawDraft = nil
                rawSelections = [:]
                invalidateRawConfirmation()
            }
            .onChange(of: remarks) { _, _ in
                inputRevision += 1
                proposed = nil
                response = ""
                previewResponse = ""
                refreshPrompt(reportFailure: false)
            }
            .onDisappear {
                request.cancel()
                if ownsLogin { auth.cancelLogin() }
            }
        }
    }

    // MARK: - pasted text

    private var rawImportSection: some View {
        Section {
            Text(text("rawInstructions"))
                .railText(.secondary)
            TextEditor(text: ($rawText).railTraced("TextEditor"))
                .font(.caption.monospaced())
                .frame(minHeight: RailSize.textEditorMinHeight)
                .accessibilityLabel(text("rawInput"))
                .accessibilityIdentifier("aiRawInput")
                .disabled(isWorking)
            Button { RailTrace.mark("Button"); extractRawText() } label: {
                Label(text("extract"), systemImage: "text.viewfinder")
            }
            .disabled(
                catalogsAreLoading || isWorking
                    || rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("aiRawExtract")

            if catalogsAreLoading {
                HStack { ProgressView(); Text(text("loadingCatalog")) }
            }
            if let rawDraft {
                ForEach(rawDraft.stops) { stop in rawStopRow(stop) }
                if !rawDraft.unmatchedLines.isEmpty {
                    DisclosureGroup(text("unmatched")) {
                        Text(rawDraft.unmatchedLines.joined(separator: "\n"))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
                Button { RailTrace.mark("Button"); confirmRawDraft(rawDraft) } label: {
                    Label(
                        text(rawWasConfirmed ? "confirmed" : "confirmExtracted"),
                        systemImage: rawWasConfirmed ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .disabled(isWorking || rawWasConfirmed || builtTrain(from: rawDraft) == nil)
                .accessibilityIdentifier("aiRawConfirm")
            }
        } header: { Text(text("rawTitle")) }
    }

    @ViewBuilder
    private func rawStopRow(_ stop: JourneyCompletion.RawStop) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            HStack {
                Text(stop.matchedName).font(.headline).lineLimit(2).layoutPriority(1)
                Spacer()
                Text([stop.arrival, stop.departure].compactMap { $0 }.map(JourneyTimeText.compact).joined(separator: " / "))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if stop.candidates.isEmpty {
                Text(text("stationMatch"))
                    .railText(.tertiary)
                Text(text("chooseStation"))
                    .foregroundStyle(.secondary)
            } else if stop.confirmsSingleCandidate, let station = stop.candidates.first {
                candidateRow(stop, index: 0, station: station, selected: true)
            } else {
                Text(text("stationMatch"))
                    .railText(.tertiary)
                Button {
                    RailTrace.mark("Button")
                    guard rawSelections[stop.id] != nil else { return }
                    rawSelections[stop.id] = nil
                    invalidateRawConfirmation()
                } label: {
                    HStack {
                        Text(text("chooseStation"))
                        Spacer()
                        if rawSelections[stop.id] == nil {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                }
                .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                ForEach(Array(stop.candidates.enumerated()), id: \.element.key) { index, station in
                    Button {
                        RailTrace.mark("Button")
                        guard rawSelections[stop.id] != station.key else { return }
                        rawSelections[stop.id] = station.key
                        invalidateRawConfirmation()
                    } label: {
                        candidateRow(
                            stop, index: index, station: station,
                            selected: rawSelections[stop.id] == station.key)
                    }
                    .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                }
            }
        }
    }

    private func candidateRow(
        _ stop: JourneyCompletion.RawStop, index: Int, station: CatalogStation, selected: Bool
    ) -> some View {
        let full = stop.candidateLabels.indices.contains(index) ? stop.candidateLabels[index] : station.name
        let qualifier = StationQualifierCopy.qualifier(fromFull: full, name: station.name)
        let country = station.key.regionCode.uppercased()
        return HStack(alignment: .firstTextBaseline, spacing: RailSpacing.s8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(localization.stationName(
                    station.name, code: station.key.sourceCode,
                    region: Region(rawValue: station.key.regionCode)))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                if !qualifier.isEmpty {
                    StationQualifierCaption(text: StationLabel.displayQualifier(
                        qualifier, includeCountryCode: displaySettings?.showStationCountryCode ?? false))
                }
            }
            Spacer(minLength: RailSpacing.s8)
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(StationQualifierCopy.spoken(
            name: station.name, countryCode: country, qualifier: qualifier, localization: localization))
        .contextMenu {
            StationCopyShareMenuItems(full)
        }
    }

    /// Re-runs the synchronous draft builders after the region's registry settles.
    private func rebuildDraftsAfterSettle() {
        if !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            extractRawText()
        }
        if !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            preview()
        }
    }

    private func extractRawText() {
        guard let seed = initialTrains.first else { return }
        let region = Region.resolved(seed)
        guard let catalog = catalogs[region.code] else {
            failure = text("catalogUnavailable")
            return
        }
        let extracted = JourneyCompletion.rawDraft(
            text: rawText, catalog: catalog, regionCode: region.code, seed: seed)
        rawDraft = extracted
        rawSelections = Dictionary(uniqueKeysWithValues: extracted.stops.compactMap { stop in
            stop.automaticSelection.map { (stop.id, $0) }
        })
        invalidateRawConfirmation()
        failure = extracted.stops.count < 2 ? text("notEnoughStops") : nil
    }

    private func invalidateRawConfirmation() {
        inputRevision += 1
        rawWasConfirmed = false
        draftTrains = initialTrains
        proposed = nil
        response = ""
        previewResponse = ""
        refreshPrompt(reportFailure: false)
    }

    private func builtTrain(from rawDraft: JourneyCompletion.RawDraft) -> Train? {
        guard let seed = initialTrains.first else { return nil }
        let region = Region.resolved(seed)
        guard let catalog = catalogs[region.code] else { return nil }
        return rawDraft.train(seed: seed, selections: rawSelections, catalog: catalog)
    }

    private func confirmRawDraft(_ rawDraft: JourneyCompletion.RawDraft) {
        guard let train = builtTrain(from: rawDraft) else { return }
        draftTrains = [train]
        rawWasConfirmed = true
        proposed = nil
        response = ""
        refreshPrompt(reportFailure: true)
    }

    // MARK: - prompt and response

    private var promptSection: some View {
        Section {
            TextField(text("remarks"), text: ($remarks).railTraced("TextField"), axis: .vertical)
                .lineLimit(3...8)
                .disabled(isWorking)
                .accessibilityIdentifier("aiCompletionRemarks")
            Text(text("remarksInfo")).railText(.secondary)
            Toggle(text("keepRemarks"), isOn: ($keepsRemarks).railTraced("Toggle"))
                .disabled(isWorking || remarks.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("aiCompletionKeepRemarks")
            Text(text("instructions"))
            ShareLink(item: prompt) {
                Label(text("share"), systemImage: "square.and.arrow.up")
            }.railTraceTap("ShareLink").disabled(prompt.isEmpty)
            Button(text("open")) { RailTrace.mark("Button"); openURL(URL(string: "https://chatgpt.com/")!) }
            DisclosureGroup(text("prompt")) {
                Text(prompt).font(.caption.monospaced()).textSelection(.enabled)
            }
        }
    }

    private var responseSection: some View {
        Section {
            TextEditor(text: ($response).railTraced("TextEditor"))
                .focused($responseFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .font(.caption.monospaced())
                .frame(minHeight: RailSize.textEditorMinHeight)
                .accessibilityLabel(text("response"))
                .accessibilityIdentifier("aiCompletionResponse")
                .disabled(isWorking)
            Button(text("preview")) {
                RailTrace.mark("Button")
                // Reviewing changes ends JSON input. The keyboard's prediction
                // bar otherwise covers the last review row and its Apply action.
                responseFocused = false
                preview()
            }
            .disabled(isWorking || response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("aiCompletionPreview")
        } header: { Text(text("response")) }
    }

    private var reviewSection: some View {
        let reviewed = (proposed ?? draftTrains).map {
            keepsRemarks ? JourneyCompletion.addingRemarks(remarks, to: $0) : $0
        }
        return Section {
            Text(text("review"))
            ForEach(reviewed, id: \.id) { train in
                if let old = initialTrains.first(where: { $0.id == train.id }) {
                    VStack(alignment: .leading, spacing: RailSpacing.s4) {
                        Text(train.number.isEmpty ? "\(train.origin) → \(train.destination)" : train.number)
                            .font(.headline)
                        ForEach(changes(from: old, to: train)) { change in
                            Text(change.text).font(.callout)
                        }
                    }
                }
            }
            if !response.isEmpty {
                DisclosureGroup(text("sources")) {
                    Text(response).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            Button(text("apply")) {
                RailTrace.mark("Button")
                guard !allowsRawImport || rawDraft == nil || rawWasConfirmed else { return }
                onApply(reviewed)
                dismiss()
            }
            .disabled(isWorking || reviewed == initialTrains
                || (allowsRawImport && rawDraft != nil && !rawWasConfirmed))
            .accessibilityIdentifier("aiCompletionApply")
        } header: { Text(text("preview")) }
    }

    // MARK: - subscription

    private var subscriptionSection: some View {
        Section {
            Text(text("subscriptionInfo")).railText(.secondary)
            if auth.isSignedIn {
                LabeledContent(text("account"), value: auth.accountLabel ?? "ChatGPT")
                if let plan = auth.planLabel { LabeledContent(text("plan"), value: plan) }
                if !models.isEmpty {
                    Picker(text("model"), selection: ($selectedModel).railTraced("Picker")) {
                        ForEach(models) { model in Text(model.displayName).tag(model.id) }
                    }.disabled(isWorking)
                }
                Button(text("refreshModels")) { RailTrace.mark("Button"); run { try await loadModels() } }
                    .disabled(isWorking)
                Button {
                    RailTrace.mark("Button")
                    run {
                        let requestPrompt = try makePrompt()
                        let requestRevision = inputRevision
                        let result = try await currentService().complete(
                            prompt: requestPrompt, model: selectedModel)
                        try Task.checkCancellation()
                        guard requestRevision == inputRevision else { return }
                        response = result
                        preview()
                    }
                } label: { Label(text("complete"), systemImage: "sparkles") }
                    .disabled(isWorking || prompt.isEmpty || !models.contains { $0.id == selectedModel })
                    .accessibilityIdentifier("aiSubscriptionComplete")
                Button(text("signOut"), role: .destructive) {
                    RailTrace.mark("Button")
                    do { try auth.signOut(); models = []; selectedModel = "" }
                    catch { failure = error.localizedDescription }
                }.disabled(isWorking)
            } else {
                Button(text("signIn")) {
                    RailTrace.mark("Button")
                    run {
                        ownsLogin = true
                        defer { ownsLogin = false }
                        try await auth.login()
                        try Task.checkCancellation()
                        try await loadModels()
                    }
                }.disabled(isWorking)
                .accessibilityIdentifier("aiSubscriptionSignIn")
            }
            if let code = auth.userCode, auth.isSigningIn {
                Text(code).font(.title2.monospaced()).textSelection(.enabled)
                    .accessibilityIdentifier("aiSubscriptionCode")
                Text(text("deviceInstructions")).railText(.secondary)
                Button(text("authorize")) { RailTrace.mark("Button"); openURL(auth.loginURL) }
            }
            if isWorking {
                HStack {
                    ProgressView()
                    Text(text(auth.isSigningIn ? "waitingLogin" : "working"))
                }
                Button(text("cancelRequest")) {
                    RailTrace.mark("Button")
                    request.cancel()
                    if ownsLogin { auth.cancelLogin() }
                }
            }
        } header: { Text(text("subscription")) }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        if request.start(action, onFailure: { failure = $0 }) {
            failure = nil
        }
    }

    private func loadModels() async throws {
        let available = try await currentService().models()
        try Task.checkCancellation()
        models = available
        if !models.contains(where: { $0.id == selectedModel }) {
            selectedModel = models.first?.id ?? ""
        }
        if models.isEmpty { failure = text("noModels") }
    }

    private func prepareCatalogs() async {
        let regions = Set(initialTrains.flatMap(Region.regionsTouched))
        let result = await Task.detached(priority: .userInitiated) {
            var loaded: [String: EditorCatalog] = [:]
            var firstError: Swift.Error?
            for region in regions {
                do { loaded[region.code] = try loadCatalog(for: region) }
                catch { if firstError == nil { firstError = error } }
            }
            return (loaded, firstError?.localizedDescription)
        }.value
        guard !Task.isCancelled else { return }
        catalogs = result.0
        catalogsAreLoading = false
        if catalogs.isEmpty, let detail = result.1 { failure = detail }
        refreshPrompt(reportFailure: !allowsRawImport)
        if auth.isSignedIn { run { try await loadModels() } }
    }

    private func eligible(_ train: Train) -> Bool {
        let result = JourneyCompletion.requestEligibility(train: train, catalogs: catalogs)
        return result.isEligible && (callerEligibility?(result.train) ?? true)
    }

    private func makePrompt() throws -> String {
        try JourneyCompletion.prompt(
            trains: draftTrains,
            context: [rawWasConfirmed ? rawText : initialContext, remarks]
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .joined(separator: "\n\n"),
            eligible: eligible)
    }

    private func refreshPrompt(reportFailure: Bool) {
        do {
            prompt = try makePrompt()
            if failure == JourneyCompletion.Error.noEligibleTrains.localizedDescription { failure = nil }
        } catch {
            prompt = ""
            if reportFailure { failure = error.localizedDescription }
        }
    }

    private func preview() {
        previewResponse = response
        do {
            proposed = try JourneyCompletion.merge(response: response, into: draftTrains).map { train in
                // A reply with no additions is a no-op. Resolving names on an
                // unchanged input would otherwise create station-ID changes
                // and enable Apply even for {"trains":[]}.
                guard train != draftTrains.first(where: { $0.id == train.id }) else { return train }
                return JourneyCompletion.resolvingUniqueStationNames(in: train, catalogs: catalogs)
            }
            failure = nil
        } catch { proposed = nil; failure = text("invalid") + "\n" + error.localizedDescription }
    }

    private struct Change: Identifiable {
        let id: String
        let text: String
    }

    private func changes(from old: Train, to new: Train) -> [Change] {
        var rows: [Change] = []
        func add(_ label: String, _ before: String?, _ after: String?, id: String? = nil) {
            if before != after, let after, !after.isEmpty {
                rows.append(Change(id: id ?? label, text: label + ": " + after))
            }
        }
        add(text("date"), old.date, new.date)
        add(text("service"), old.number, new.number)
        add(text("english"), old.numberEn, new.numberEn)
        add(text("type"), old.trainType, new.trainType)
        add(text("vehicle"), old.vehicleType, new.vehicleType)
        add(text("company"), old.company, new.company)
        add(text("direction"), old.direction, new.direction)
        add(text("notes"), old.notes, new.notes)
        add(text("origin"), old.origin, new.origin)
        add(text("destination"), old.destination, new.destination)
        add(text("lines"), old.routePolicy?.preferredLineNames?.joined(separator: " · "),
            new.routePolicy?.preferredLineNames?.joined(separator: " · "))
        if old.routeSections != new.routeSections {
            for (index, section) in (new.routeSections ?? []).enumerated() {
                let from = section.from ?? new.stops.first(where: {
                    $0.n02StationCode != nil && $0.n02StationCode == section.fromN02StationCode
                })?.name ?? "?"
                let to = section.to ?? new.stops.first(where: {
                    $0.n02StationCode != nil && $0.n02StationCode == section.toN02StationCode
                })?.name ?? "?"
                let details = [section.operatorNames?.joined(separator: " · "),
                               section.lineNames?.joined(separator: " · "), section.number, section.name]
                    .compactMap { $0 }.filter { !$0.isEmpty }.map(JourneyTimeText.compact).joined(separator: " / ")
                rows.append(Change(id: "section-\(index)", text: "\(from) → \(to): \(details)"))
            }
        }
        if old.stops.count != new.stops.count {
            // Inserting a scheduled call shifts later indices. Show the full
            // proposed sequence so an unchanged original stop is not reported
            // as though the model had replaced it.
            for (index, stop) in new.stops.enumerated() {
                let clock = [stop.arrival, stop.departure]
                    .compactMap { $0 }.filter { !$0.isEmpty }.map(JourneyTimeText.compact).joined(separator: " / ")
                var value = clock.isEmpty ? stop.name : "\(stop.name) · \(clock)"
                if stop.n02StationCode?.isEmpty != false {
                    value += " · \(text("chooseStation"))"
                }
                rows.append(Change(
                    id: "stop-\(index)",
                    text: "\(text("station")) \(index + 1): \(value)"))
            }
        } else {
            for (index, stop) in new.stops.enumerated() {
                let before = old.stops[index]
                add(text("station"), before.name, stop.name, id: "stop-\(index)-name")
                add(stop.name + " · " + text("arrival"), before.arrival.map(JourneyTimeText.compact), stop.arrival.map(JourneyTimeText.compact), id: "stop-\(index)-arrival")
                add(stop.name + " · " + text("departure"), before.departure.map(JourneyTimeText.compact), stop.departure.map(JourneyTimeText.compact), id: "stop-\(index)-departure")
                add(stop.name + " · " + text("platform"), before.platformNumber.map(String.init), stop.platformNumber.map(String.init), id: "stop-\(index)-platform")
            }
        }
        return rows.isEmpty ? [Change(id: "unchanged", text: text("unchanged"))] : rows
    }
}
