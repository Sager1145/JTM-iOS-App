import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// Search and manual completion share the trip editor’s navigation stack.
struct EditorFillDetailsSheet: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel
    /// The record as the editor opened it.
    let original: Train
    @State private var suggestions: [String] = []
    @State private var showsSuggestions = false

    var body: some View {
        RailMenuForm {
            if model.region == .jp {
                Section {
                    TextField(text("serviceName", fallback: "Service name"), text: (model.serviceBinding).railTraced("TextField"))
                        .accessibilityIdentifier("newTripLimitedExpressName")
                    DisclosureGroup(text("serviceSuggestions", fallback: "Service suggestions"),
                                    isExpanded: ($showsSuggestions).railTraced("DisclosureGroup")) {
                        ForEach(suggestions, id: \.self) { name in
                            Button(name) {
                                RailTrace.mark("Button")
                                model.serviceBinding.wrappedValue = name
                            }
                        }
                    }
                    .task(id: showsSuggestions
                          ? [model.limitedExpressName, model.serviceGuidance.key, model.serviceClass,
                             String(model.requiresService)] : []) {
                        guard showsSuggestions else { return }
                        let values = await model.serviceSuggestions()
                        guard !Task.isCancelled else { return }
                        suggestions = values
                    }
                    Button { RailTrace.mark("Button"); model.showsTimetablePicker = true } label: {
                        Label(text("timetableBrowse", fallback: "Browse timetables"), systemImage: "magnifyingglass")
                    }
                    .accessibilityIdentifier("newTripTimetableBrowse")
                } header: {
                    EditorSectionHeading(text("timetable", fallback: "Timetable"), "clock")
                }
                if model.origin != nil, model.destination != nil {
                    TimetableQuickMatchView(
                        train: model.timetableQuery,
                        serviceName: model.limitedExpressName) { trip in
                        model.applyTimetableTrip(trip)
                        model.showsFillDetails = false
                    }
                }
                if let package = model.package, !model.routeLineIDs.isEmpty {
                    LocalLineServicesSection(
                        package: package, lineIDs: model.routeLineIDs,
                        serviceDate: model.dayString(model.departure), trainType: Binding(
                            get: { model.trainType },
                            set: { model.apply(TripDraftModel.Patch(trainType: $0), source: .reader) }))
                }
            }
            Section {
                Button { RailTrace.mark("Button"); model.showsCompletion = true } label: {
                    Label(text("completeWithText", fallback: "ChatGPT or pasted text"),
                          systemImage: "sparkles")
                        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                }
                .accessibilityIdentifier("rideEditorAICompletion")
            } footer: {
                Text(text("completeWithTextNote",
                          fallback: "Review every proposed change before it is applied."))
            }
            // Whatever no source filled is entered by hand in the editor.
            let missing = model.missingDetails
            if !missing.isEmpty {
                Section {
                    Text(missingText(missing)).railText(.secondary)
                    Button(text("enterByHand", fallback: "Enter the rest by hand")) {
                        RailTrace.mark("Button")
                        model.showsFillDetails = false
                    }
                    .accessibilityIdentifier("newTripFillDetailsByHand")
                }
            }
        }
        .tripEntryForm()
        .navigationTitle(text("fillDetails", fallback: "Fill in trip details"))
        .railInlineNavigation()
        .navigationBarBackButtonHidden()
        .railSheetClose(
            Text(localization.text("ios.close", fallback: "Close")),
            identifier: "newTripFillDetailsDone"
        ) { model.showsFillDetails = false }
        .accessibilityIdentifier("newTripFillDetailsForm")
        .navigationDestination(isPresented: $model.showsCompletion) {
            JourneyCompletionView(
                trains: [model.currentResult(original: original) ?? model.draft],
                context: model.limitedExpressName.isEmpty ? ""
                    : "Limited express service name: \(model.limitedExpressName)",
                allowsRawImport: true,
                isPushed: true,
                onApply: { completed in
                    guard let completed = completed.first else { return }
                    model.adoptCompletedRecord(completed)
                    model.showsFillDetails = false
                })
        }
        .navigationDestination(isPresented: $model.showsTimetablePicker) {
            ServicePatternPickerView(
                region: model.region.code,
                rideDate: model.dayString(model.departure),
                initialLine: model.timetableLineHint,
                onSelectDate: { day in
                    if let day, let date = model.timetableDate(day, time: "00:00") {
                        model.setDay(date, isDeparture: true)
                    }
                },
                onSelectTrip: { model.applyTimetableTrip($0); model.showsFillDetails = false },
                onSelectDraft: { model.applyTimetableTrip($0); model.showsFillDetails = false }
            ) { pattern, reversed in
                model.applyPattern(pattern, reversed: reversed)
                model.showsFillDetails = false
            }
        }
    }
}
