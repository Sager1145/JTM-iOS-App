import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// The train: type, number or name, operator, and the timetable it was
/// matched to. Each value shows where it came from; an empty one offers the
/// reader's usual value on this route.
struct EditorServiceSection: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel
    /// History suggestions for this route (`historySuggestions(among:)`).
    let suggestions: [TripDraftModel.Field: String]

    let numberFocus: FocusState<Bool>.Binding

    var body: some View {
        Section {
            let typeTitle = text("trainType", fallback: "Train type")
            NavigationLink {
                TripChoiceList(title: typeTitle, values: model.trainTypeOptions, selection: Binding(
                    get: { model.typeChosen ? model.trainType : "" },
                    set: { model.apply(TripDraftModel.Patch(trainType: $0), source: .reader) }),
                    label: trainTypeLabel)
            } label: {
                EditorCompactRow(title: typeTitle, source: model.filledBy[.trainType]) {
                    Text(trainTypeLabel(model.typeChosen ? model.trainType : ""))
                        .foregroundStyle(model.typeChosen ? Color.primary : Color.secondary)
                }
            }.railTraceTap("NavigationLink")
            .accessibilityIdentifier("newTripTrainType")
            .id(EditorAnchor.service.rawValue)
            if !model.typeChosen, let suggested = suggestions[.trainType] {
                EditorSuggestionChip(value: trainTypeLabel(suggested), identifier: "newTripSuggestTrainType") {
                    model.apply(TripDraftModel.Patch(trainType: suggested), source: .reader)
                }
            }
            if model.requiresService || !model.serviceText.isEmpty {
                EditorCompactRow(title: text("serviceName", fallback: "Service name"),
                                 source: model.filledBy[.serviceName]) {
                    EditorInlineTextField(title: text("customService", fallback: "Enter a name"),
                                          text: model.serviceBinding)
                        .accessibilityIdentifier("newTripServiceName")
                }
                if model.region == .jp && model.requiresService {
                    NavigationLink {
                        ServiceNameChoices(model: model)
                    } label: {
                        Label(text("serviceSuggestions", fallback: "Service suggestions"),
                              systemImage: "list.bullet")
                    }.railTraceTap("NavigationLink")
                    .accessibilityIdentifier("newTripChooseService")
                }
            }
            if let message = model.mismatchMessage {
                RailStatusLabel(kind: .warning, text: localization.text("ios.newTrip." + message))
                if model.acknowledgedMismatch != model.mismatchIdentity {
                    Button(text("keepRoute", fallback: "Keep my selection")) {
                        RailTrace.mark("Button")
                        model.acknowledgedMismatch = model.mismatchIdentity
                    }
                    .accessibilityIdentifier("newTripKeepRoute")
                }
            } else if model.serviceGuidance.key == model.guidanceKey, model.serviceGuidance.ambiguous {
                Button(text("multipleServices", fallback: "Multiple trains match. Review timetables.")) {
                    RailTrace.mark("Button")
                    model.showsFillDetails = true
                }
            }
            EditorCompactRow(title: text("trainNumberShort", fallback: "Train"), source: model.filledBy[.number]) {
                EditorInlineTextField(
                    title: text("trainNumber", fallback: "Train number or name"),
                    text: model.readerBinding(.number, get: { model.trainNumber }, set: { model.trainNumber = $0 }))
                    .focused(numberFocus)
                    .accessibilityIdentifier("newTripNumber")
            }
            let companyTitle = text("company", fallback: "Company")
            let anyCompany = text("anyCompany", fallback: "Any company")
            NavigationLink {
                TripChoiceList(title: companyTitle, values: [""] + model.shownCompanyOptions,
                               selection: model.readerBinding(
                                .company, get: { model.companyName }, set: { model.companyName = $0 })) {
                    $0.isEmpty ? anyCompany : $0
                }
            } label: {
                EditorCompactRow(title: companyTitle, source: model.filledBy[.company]) {
                    Text(model.companyName.isEmpty ? anyCompany : model.companyName).foregroundStyle(.primary)
                }
            }.railTraceTap("NavigationLink")
            .accessibilityIdentifier("newTripCompany")
            if model.companyName.isEmpty, let suggested = suggestions[.company],
               model.companyOptions.contains(suggested) {
                EditorSuggestionChip(value: suggested, identifier: "newTripSuggestCompany") {
                    model.markTouched(.company)
                    model.companyName = suggested
                }
            }
            if model.timetableFailed {
                RailStatusLabel(kind: .error, text: text("timetableFailed", fallback: "This timetable could not be applied."))
            }
            if let timetableTrain = model.timetableTrain {
                timetableCard(timetableTrain)
            }
        } header: {
            EditorSectionHeading(text("service", fallback: "Service"), "tram")
        }
    }

    private func timetableCard(_ timetableTrain: Train) -> some View {
        HStack(alignment: .center, spacing: RailSpacing.s8) {
            Image(systemName: "clock.badge.checkmark")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                Text(model.limitedExpressName.isEmpty ? timetableTrain.number : model.limitedExpressName)
                    .font(.subheadline.weight(.semibold))
                Text("\(timetableTrain.origin) → \(timetableTrain.destination) · "
                     + text("stationCount", fallback: "{count} stations",
                            ["count": .string(String(timetableTrain.stops.count))]))
                    .railText(.tertiary)
                Text(model.timetableTimes(timetableTrain))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: RailSpacing.s4)
            Button(text("timetableRemove", fallback: "Remove"), action: { [perform = model.removeTimetable] in RailTrace.mark("Button"); perform() })
                .jtmBorderlessAction()
                .accessibilityIdentifier("newTripTimetableRemove")
        }
        // Keep the Remove button's own identifier reachable.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("newTripTimetableApplied")
    }
}

/// Uses the editor stack, leaving the custom name editable in the form.
private struct ServiceNameChoices: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Environment(\.dismiss) private var dismiss
    let model: TripDraftModel
    @State private var query = ""
    @State private var matches: [EditorServiceGuidance.Option] = []
    @State private var finished = ""

    var body: some View {
        let options = query.isEmpty ? model.serviceGuidance.options : matches
        RailMenuList {
            if model.serviceGuidance.key != model.guidanceKey || (!query.isEmpty && finished != query) {
                ProgressView()
            } else {
                ForEach([true, false], id: \.self) { servesBoth in
                    let group = options.filter { $0.servesBoth == servesBoth }
                    if !group.isEmpty {
                        Section(servesBoth ? text("servesBoth", fallback: "Calls at both stations")
                                : text("serviceSuggestions", fallback: "Service suggestions")) {
                            ForEach(group, id: \.name) { option in
                                Button {
                                    RailTrace.mark("Button")
                                    model.serviceBinding.wrappedValue = option.name
                                    dismiss()
                                } label: {
                                    HStack {
                                        Text(option.name).foregroundStyle(.primary)
                                        Spacer()
                                        if let label = option.aliases.first(where: { $0.first?.isUppercase == true }) {
                                            Text(label).foregroundStyle(.secondary)
                                        }
                                        if model.serviceText == option.name { Image(systemName: "checkmark") }
                                    }
                                    .frame(minHeight: RailSize.touch)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                                .accessibilityIdentifier("newTripService-" + option.name)
                            }
                        }
                    }
                }
            }
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    RailTrace.mark("Button")
                    model.serviceBinding.wrappedValue = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    dismiss()
                } label: {
                    Label(query, systemImage: "plus.circle")
                }
                .accessibilityIdentifier("newTripCustomService")
            }
        }
        .task(id: [query, model.serviceGuidance.key]) {
            let source = model.serviceGuidance.options
            let input = query
            guard !input.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            let filtered = await Task.detached(priority: .userInitiated) {
                let search = SearchFold.PreparedQuery(input)
                return source.filter { search.matches(fields: [$0.name] + $0.aliases) }
            }.value
            guard !Task.isCancelled else { return }
            matches = filtered
            finished = input
        }
        .railPageSearch(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text(text("serviceName", fallback: "Service name")))
        .navigationTitle(text("serviceName", fallback: "Service name"))
        .railInlineNavigation()
    }
}
