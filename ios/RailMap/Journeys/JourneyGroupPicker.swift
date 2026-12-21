import RailCore
import SwiftUI

enum JourneyGroupCatalog {
    static func groups(in trains: [Train]) -> [JourneyGroup] {
        var seen = Set<String>()
        return trains.flatMap(\.journeyGroups)
            .filter { !$0.name.isEmpty && seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Group creation belongs to the draft: cancelling leaves the library intact.
struct JourneyGroupChoiceFields: View {
    @Binding var selection: [JourneyGroup]
    let groups: [JourneyGroup]
    @State private var drafts: [JourneyGroup] = []
    @Environment(AppLocalization.self) private var localization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let choices = groups + (selection + drafts).filter { item in !groups.contains { $0.id == item.id } }
        ForEach(choices) { group in
            let selected = selection.contains { $0.id == group.id }
            HStack {
                Button {
                    RailTrace.mark("Button")
                    withAnimation(RailMotion.animation(RailMotion.spring, reduceMotion: reduceMotion)) {
                        if selected {
                            if !group.name.isEmpty && !groups.contains(where: { $0.id == group.id }) { drafts.append(group) }
                            selection.removeAll { $0.id == group.id }
                        } else {
                            drafts.removeAll { $0.id == group.id }
                            selection.append(group)
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? RailPalette.accent : Color.secondary)
                            .railSymbolChange()
                            #if os(iOS) && !targetEnvironment(macCatalyst)
                            .symbolEffect(.bounce, value: reduceMotion ? false : selected)
                            .sensoryFeedback(.selection, trigger: selected)
                            #endif
                        if !selected || groups.contains(where: { $0.id == group.id }) { Text(group.name); Spacer() }
                    }
                    .frame(minHeight: RailSize.touch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                .accessibilityLabel(group.name.isEmpty ? localization.text("ios.journeyGroup.name") : group.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("journeyGroupPicker-\(group.id)")
                if selected && !groups.contains(where: { $0.id == group.id }) {
                    DraftGroupName(group: group, selection: $selection)
                }
            }
        }
        Button {
            RailTrace.mark("Button")
            withAnimation(RailMotion.animation(RailMotion.spring, reduceMotion: reduceMotion)) {
                selection.append(JourneyGroup(name: ""))
            }
        } label: {
            Label(localization.text("ios.journeyGroup.create"), systemImage: "folder.badge.plus")
        }
        .disabled(selection.contains { $0.name.isEmpty })
        .accessibilityIdentifier("createJourneyGroup")
    }
}

private struct DraftGroupName: View {
    let group: JourneyGroup
    @Binding var selection: [JourneyGroup]
    @Environment(AppLocalization.self) private var localization
    @State private var name = ""

    var body: some View {
        TextField(localization.text("ios.journeyGroup.name"), text: ($name).railTraced("TextField"))
            .onAppear { name = group.name }
            .onChange(of: name) { _, input in
                name = String(input.prefix(JourneyGroup.maxNameLength))
                let normalized = JourneyGroup.normalizedName(name)
                if let index = selection.firstIndex(where: { $0.id == group.id }),
                   selection[index].name != normalized {
                    selection[index].name = normalized
                }
            }
            .accessibilityIdentifier("journeyGroupName")
    }
}

struct JourneyGroupAssignmentView: View {
    let train: Train
    // Keep the draft field and the solo section stable as persistence
    // publishes the new group to the live catalog beneath this sheet.
    @State private var groups: [JourneyGroup]
    let editing: JourneyEditing
    @Environment(AppLocalization.self) private var localization
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closePanelSurface) private var closePanelSurface
    @State private var selection: [JourneyGroup]
    @State private var saving = false
    @State private var failed = false

    init(train: Train, groups: [JourneyGroup], editing: JourneyEditing) {
        self.train = train
        _groups = State(initialValue: groups)
        self.editing = editing
        _selection = State(initialValue: train.journeyGroups)
    }

    var body: some View {
        NavigationStack {
            RailMenuForm {
                Section {
                    JourneyGroupChoiceFields(selection: $selection, groups: groups)
                } footer: {
                    Text(localization.text("ios.journeyGroup.crossRegion"))
                }
                #if os(iOS) && !targetEnvironment(macCatalyst)
                if !groups.isEmpty {
                    Section(localization.text("ios.journeyGroup.solo")) {
                        ForEach(groups) { group in
                            let active = editing.itineraries.groupVisibility.solo == group.id
                            Button {
                                RailTrace.mark("Button")
                                editing.itineraries.groupVisibility.isolate(group.id)
                            } label: {
                                HStack {
                                    Image(systemName: active ? "scope" : "folder").railSymbolChange()
                                    Text(group.name)
                                    Spacer()
                                    if active { Image(systemName: "checkmark") }
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(Capsule().fill(RailPalette.accent.opacity(active ? 0.14 : 0)))
                            }
                            .buttonStyle(JTMButtonStyle())
                            .sensoryFeedback(.selection, trigger: active)
                            .accessibilityAddTraits(active ? .isSelected : [])
                            .accessibilityLabel(localization.text(active ? "ios.journeyGroup.restore" : "ios.journeyGroup.solo") + " " + group.name)
                            .accessibilityIdentifier("soloGroup-" + group.id)
                        }
                    }
                }
                #endif
                if failed {
                    RailStatusLabel(kind: .error, text: localization.countryText("ios.journey.saveFailedTitle", fallback: "Could not save this journey"))
                }
            }
            .navigationTitle(localization.text("ios.journeyGroup.title"))
            .railInlineNavigation()
            .toolbar {
                RailEditingToolbar(
                    cancelTitle: Text(localization.text("ios.cancel", fallback: "Cancel")),
                    cancelDisabled: saving,
                    onCancel: { close() },
                    confirmTitle: Text(localization.text("ios.save", fallback: "Save")),
                    confirmID: "saveJourneyGroup",
                    canConfirm: !(saving || selection.contains { $0.name.isEmpty }),
                    onConfirm: { save() })
            }
            .disabled(saving)
        }
        .scrollContentBackground(.hidden)
        .railMenuPresentationBackground()
        .railMenuPresentationCornerRadius()
        .interactiveDismissDisabled(saving)
        .panelNestedSurface(saving)
    }

    /// The panel closes through the workspace; a system sheet dismisses itself.
    private func close() {
        if let closePanelSurface { closePanelSurface() } else { dismiss() }
    }

    private func save() {
        guard var current = editing.itineraries.workingTrain(id: train.id) else {
            failed = true
            return
        }
        current.journeyGroups = selection
        #if DEBUG
        RailEvents.record(.group, "assignment requested")
        #endif
        let result = editing.replaceAndPersist(current, replacing: train.id)
        guard let persistence = result.persistence else { failed = true; return }
        saving = true
        Task { @MainActor in
            if await persistence.value.saved {
                #if DEBUG
                RailEvents.record(.group, "assignment saved")
                #endif
                close()
            } else {
                _ = result.rollback?()
                #if DEBUG
                RailEvents.record(.group, "assignment failed", .error)
                #endif
                failed = true
                saving = false
            }
        }
    }
}

/// A pending destination. A new group is only saved with the first committed trip.
struct JourneyGroupDestination {
    enum Choice: Hashable { case none, existing(String), create }
    var choice: Choice = .none
    var name = ""
    private let draftID = UUID().uuidString

    func group(in groups: [JourneyGroup]) -> JourneyGroup? {
        switch choice {
        case .none: return nil
        case .existing(let id): return groups.first { $0.id == id }
        case .create:
            let draft = JourneyGroup(id: draftID, name: name)
            guard !draft.name.isEmpty, !groups.contains(where: { $0.name == draft.name }) else { return nil }
            return draft
        }
    }

    func isValid(in groups: [JourneyGroup]) -> Bool {
        choice == .none || group(in: groups) != nil
    }
}

struct JourneyGroupDestinationFields: View {
    @Binding var destination: JourneyGroupDestination
    let groups: [JourneyGroup]
    @Environment(AppLocalization.self) private var localization

    var body: some View {
        HStack {
            Label(localization.text("ios.journeyGroup.destination"), systemImage: "folder")
            Spacer()
            Picker(localization.text("ios.journeyGroup.destination"), selection: ($destination.choice).railTraced("Picker")) {
                Text(localization.text("ios.journeyGroup.noAdditional")).tag(JourneyGroupDestination.Choice.none)
                ForEach(groups) { group in
                    Text(group.name).tag(JourneyGroupDestination.Choice.existing(group.id))
                }
                Label(localization.text("ios.journeyGroup.create"), systemImage: "folder.badge.plus")
                    .tag(JourneyGroupDestination.Choice.create)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .accessibilityIdentifier("tripDestinationGroup")
        }
        .frame(minHeight: RailSize.touch)
        if destination.choice == .create {
            TextField(localization.text("ios.journeyGroup.name"), text: ($destination.name).railTraced("TextField"))
                .textFieldStyle(.roundedBorder)
                .onChange(of: destination.name) { _, value in
                    destination.name = String(value.prefix(JourneyGroup.maxNameLength))
                }
                .accessibilityIdentifier("tripDestinationName")
            if !JourneyGroup.normalizedName(destination.name).isEmpty && !destination.isValid(in: groups) {
                Text(localization.text("ios.journeyGroup.duplicate")).font(.footnote).foregroundStyle(.red)
            }
        }
    }
}
