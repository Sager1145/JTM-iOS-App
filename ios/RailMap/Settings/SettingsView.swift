import RailCore
import RailPresentation
import SwiftUI

/// The 設定 workspace.
///
/// Grouped by `JRM_FLIGHTY_UI_REFACTOR_SPEC.md` §5.9's question — *does this
/// change the map, the interface, or the data?* — which is why every control
/// on this screen answers "the map" or "the interface" and there is nothing
/// here that can edit a ride. The three rules that follow from it are visible
/// in the code:
///
/// - A display preference must not imply that it edits the reader's data, so
///   the two places a reader might suspect it (the panel's own footer and the
///   reset button) say outright that the exported JSON is untouched.
/// - An operation that changes data does not belong here. Importing, sample
///   loading and deletion live in the Data workspace and are not mirrored.
/// - Every toggle explains what it reaches WHERE IT STANDS. There is no single
///   help paragraph at the top explaining nine unrelated switches.
///
/// ## Which lookup a label uses
///
/// The web app resolves every static string through `tc()` — `applyStatic`
/// does it for all of them — so any catalog key is one `key.tw` away from
/// being country-specific without its call site changing. Catalog keys here go
/// through ``AppLocalization/countryText(_:params:fallback:)`` for the same
/// reason; only the iOS-only `ios.*` keys, which have no web catalog entry and
/// therefore no variants, use `text`.
struct SettingsView: View {
    @Environment(AppLocalization.self) private var localization
    @Environment(DisplaySettings.self) private var display
    @Binding var appearance: String
    @Bindable var network: RailNetworkStore
    @Bindable var controller: RailMapController
    @Bindable var library: RideLibrary
    /// §5.9's question answered "the map": these two decide where it opens and
    /// nothing else. Read at launch by `RailWorkspaceView.launchExtent`, which
    /// is their only consumer — an `@AppStorage` pair rather than a value
    /// passed down, because the two ends are a settings Form and a `.task` on
    /// the workspace root with the whole app in between.
    @AppStorage("launch-map-scope") private var launchScope = LaunchMapScope.auto.rawValue
    @AppStorage("launch-map-region") private var launchScopeRegion = Region.jp.rawValue
    @State private var confirmReset = false

    var body: some View {
        // The first screen holds what most readers change: language, theme,
        // how names are written and which map they see. Fine-tuning (nine
        // sliders) and troubleshooting read-outs are one level deeper, so the
        // common path is not buried under them. See docs/maintenance/ui-reorganization.md.
        RailMenuForm {
            generalSection
            journeyNameSection
            stationNameSection
            mapSection
            moreSection
            aboutSection
            resetSection
        }
        .formStyle(.grouped)
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle(localization.text("ios.settings", fallback: "Settings"))
        .railInlineNavigation()
        // The switch positions follow the interface language until the reader
        // pins them. `syncNameReadingDefaults` mutates observed state, so it
        // runs here and on change — never from `body`.
        .task { display.syncNameReadingDefaults(to: localization.language) }
        .onChange(of: localization.language) { _, language in
            display.syncNameReadingDefaults(to: language)
        }
    }

    // MARK: - Drill-down pages

    /// Map style: how the reader's rides are drawn. Visibility of each layer
    /// belongs to the map's own Layers sheet; sizing and emphasis live here.
    private var moreSection: some View {
        Section {
            NavigationLink {
                RailMenuForm {
                    rideLineSection
                    stationMarkerSection
                    selectionSection
                }
                .navigationTitle(localization.text("ios.mapStyle", fallback: "Map style"))
                .railInlineNavigation()
            } label: {
                Label(localization.text("ios.mapStyle", fallback: "Map style"),
                      systemImage: "paintbrush")
            }.railTraceTap("NavigationLink")
            .accessibilityIdentifier("settingsMapStyleLink")
        } footer: {
            Text(localization.text(
                "ios.note.mapStyle",
                fallback: "Line widths, station marker sizes and how the selected ride stands out."))
        }
    }

    private var aboutSection: some View {
        Section {
            NavigationLink {
                RailMenuForm {
                    LabeledContent(
                        localization.text("ios.version", fallback: "Version"),
                        value: Self.versionText)
                    LabeledContent(localization.text("ios.renderer", fallback: "Renderer")) {
                        Text(verbatim: "Apple Maps")
                    }
                    diagnosticsSection
                }
                .navigationTitle(localization.text("ios.diagnostics", fallback: "Diagnostics"))
                .railInlineNavigation()
            } label: {
                Label(localization.text("ios.diagnostics", fallback: "Diagnostics"),
                      systemImage: "stethoscope")
            }.railTraceTap("NavigationLink")
            .accessibilityIdentifier("settingsDiagnosticsLink")
        }
    }

    /// The app version and build, read from the bundle.
    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    // MARK: - 1. Language

    /// No region picker.
    ///
    /// There used to be one here, and it decided everything: which package was
    /// drawn, which store was open, which statistics were computed. The map
    /// now draws all four networks at once and each ride names its own region,
    /// so the only region choice left in the app is the one on the statistics
    /// screen — where the categories and the coverage denominator genuinely
    /// belong to one network.
    private var generalSection: some View {
        @Bindable var localization = localization
        return Section {
            Picker(
                localization.countryText("lang.label", fallback: "Language"),
                selection: ($localization.language).railTraced("Picker")
            ) {
                // Language names are written in the language they name — the
                // one list on the screen that must NOT be translated.
                Text(verbatim: "繁體中文").tag(Localization.Language.zhHant)
                Text(verbatim: "简体中文").tag(Localization.Language.zhHans)
                Text(verbatim: "日本語").tag(Localization.Language.ja)
                Text(verbatim: "English").tag(Localization.Language.en)
            }
            .pickerStyle(.navigationLink)
            JTMSegments(localization.countryText("theme.label", fallback: "Theme"), selection: ($appearance).railTraced("JTMSegments"), choices: ["system", "light", "dark"]) { choice in
                choice == "system" ? localization.countryText("theme.system", fallback: "System") : choice == "light" ? localization.countryText("theme.light", fallback: "Light") : localization.countryText("theme.dark", fallback: "Dark")
            }
        } header: {
            Text(localization.text("ios.general", fallback: "General"))
        } footer: {
            Text(
                localization.text(
                    "ios.note.theme",
                    fallback:
                        "Line colours automatically use each operator's light or dark palette."))
        }
    }

    // MARK: - 1b. Station name readings

    private var journeyNameSection: some View {
        // One explanation pattern for the standalone notes on this screen: the
        // section footer (audit L17).
        Section {
            Toggle(
                localization.journeyText("ios.journey.showTranslations"),
                isOn: (Binding(
                    get: { display.showJourneyTranslations },
                    set: { display.showJourneyTranslations = $0; display.persist() })).railTraced("Toggle"))
            .accessibilityIdentifier("showJourneyTranslations")
        } header: {
            Text(localization.journeyText("ios.journey.cardNames"))
        } footer: {
            Text(localization.journeyText("ios.journey.showTranslationsNote"))
        }
    }

    /// The three independent reading toggles.
    ///
    /// They sit beside the language picker rather than under the map controls
    /// because that is what they are about: how a station's NAME is written,
    /// not how the map is drawn. Until one of them is touched they follow the
    /// interface language — the rule lives once, in
    /// `Localization.localeDefaultReadingPrefs`.
    @ViewBuilder
    private var stationNameSection: some View {
        Section {
            if !localization.localizesEveryStationName {
                SettingToggleRow(
                    title: localization.countryText(
                        "disp.nameReadingKana", fallback: "Station kana readings"),
                    note: localization.text(
                        "ios.note.readingKana",
                        fallback: "Adds the kana reading under a Japanese station name."),
                    isOn: (Binding(
                        get: { display.nameReadingKana },
                        set: { display.nameReadingKana = $0; pinNameReadings() })).railTraced("SettingToggleRow")
                )
                SettingToggleRow(
                    title: localization.countryText(
                        "disp.nameReadingRomaji", fallback: "Station romaji readings"),
                    note: localization.text(
                        "ios.note.readingRomaji",
                        fallback: "Adds the Hepburn romanisation under a station name."),
                    isOn: (Binding(
                        get: { display.nameReadingRomaji },
                        set: { display.nameReadingRomaji = $0; pinNameReadings() })).railTraced("SettingToggleRow")
                )
                SettingToggleRow(
                    title: localization.countryText(
                        "disp.nameReadingZh", fallback: "Station Chinese names"),
                    note: localization.text(
                        "ios.note.readingZh",
                        fallback:
                            "Adds the Chinese name under a station, where the reference table has one."
                    ),
                    isOn: (Binding(
                        get: { display.nameReadingZh },
                        set: { display.nameReadingZh = $0; pinNameReadings() })).railTraced("SettingToggleRow")
                )
            }
            SettingToggleRow(
                title: localization.text(
                    "ios.stationCountryCode", fallback: "Show country code in stops"),
                note: localization.text(
                    "ios.note.stationCountryCode",
                    fallback: "Includes the country code (such as JP) in station captions under Stops & Pass-throughs."),
                isOn: (Binding(
                    get: { display.showStationCountryCode },
                    set: { display.showStationCountryCode = $0; display.persist() })).railTraced("SettingToggleRow")
            )
            .accessibilityIdentifier("showStationCountryCode")
        } header: {
            Text(localization.text("ios.stationNames", fallback: "Station names"))
        } footer: {
            if localization.localizesEveryStationName {
                Text(
                    localization.text(
                        "ios.note.readingsLocalized",
                        fallback:
                            "This region's station names come straight from the operator's own official name in each language."
                    ))
            } else if !display.nameReadingsCustomized {
                Text(
                    localization.text(
                        "ios.note.readingsFollowLanguage",
                        fallback:
                            "Until you change one of these, all three follow the interface language."
                    ))
            }
        }
    }

    /// The first explicit choice pins all three toggles: from then on they keep
    /// the reader's answer instead of tracking the interface language, exactly
    /// as `nameReadingsCustomized` does in the web app.
    private func pinNameReadings() {
        display.nameReadingsCustomized = true
        display.persist()
        localization.setNameReadings(display.nameReadingPrefs)
    }

    // MARK: - 2b. Where the map opens

    /// 啟動地圖範圍 — the opening view, when the reader would rather say than
    /// have it inferred.
    ///
    /// Left alone, the app infers it: the country of the first journey still
    /// ahead, or of the first one in the log. That is a guess about somebody's
    /// plans, and it is wrong for at least two readers — one who keeps rides
    /// in four countries and always wants the same one, and one who wants to
    /// see the lot. Both are one control away now, and neither has to be
    /// argued about inside the inference.
    ///
    /// The country picker appears only under 國家地區. A picker for a value
    /// nothing is reading is a control that looks broken — and the value
    /// survives the trip out to 全球 and back regardless, which is why it is
    /// a preference of its own (see ``LaunchMapScope/region``).
    @ViewBuilder
    private var mapSection: some View {
        Section {
            Picker(
                localization.text("ios.launchScope", fallback: "Opening view"),
                selection: ($launchScope).railTraced("Picker")
            ) {
                ForEach(LaunchMapScope.allCases) { scope in
                    Text(localization.text(scope.localizationKey, fallback: scope.fallbackName))
                        .tag(scope.rawValue)
                }
            }
            .pickerStyle(.navigationLink)
            if LaunchMapScope(rawValue: launchScope) == .region {
                Picker(
                    localization.countryText("country.label", fallback: "Region"),
                    selection: ($launchScopeRegion).railTraced("Picker")
                ) {
                    // The interface's own order — smallest network first, the
                    // same list the statistics scope offers.
                    ForEach(Region.enabledOrdered) { region in
                        Text(
                            localization.text(
                                region.localizationKey, fallback: region.fallbackName)
                        )
                        .tag(region.rawValue)
                    }
                }
                .pickerStyle(.navigationLink)
            }
        } header: {
            Text(localization.text("ios.mapContent", fallback: "Map"))
        } footer: {
            // Network era moved to the map's Layers sheet with the other
            // choices about what is drawn (audit B3); this screen keeps the
            // opening view. The rail-network switch is the map's own train
            // button and is not repeated here.
            VStack(alignment: .leading, spacing: RailSpacing.s4) {
                Text(localization.text(
                    "ios.note.launchScope",
                    fallback: "Where the map is framed when the app opens. Automatic uses the country of your first upcoming journey, or of the first journey in your log; with no journeys, it shows East Asia."))
                Text(localization.text(
                    "ios.note.mapSettingsElsewhere",
                    fallback: "Show or hide the rail network with the train button on the map. Network era, date options and layer switches are in the map's Layers panel."))
            }
        }
    }

    // MARK: - 3b. The ride's own lines

    private var rideLineSection: some View {
        @Bindable var display = display
        return Section(localization.countryText("map.routes", fallback: "Train routes")) {
            DisplaySliderRow(
                title: localization.countryText("disp.routeWidthScale", fallback: "Line width"),
                note: localization.text(
                    "ios.note.routeWidth", fallback: "Scales your ride's route line."),
                value: ($display.routeWidthScale).railTraced("DisplaySliderRow"),
                range: 0.2...3,
                step: 0.1,
                format: { displayDecimal($0, places: 1) + "×" },
                onCommit: { display.persist() }
            )
            DisplaySliderRow(
                title: localization.countryText(
                    "disp.riddenOpacity", fallback: "Ridden segment opacity"),
                note: localization.text(
                    "ios.note.riddenOpacity", fallback: "Opacity of the segments recorded as ridden."
                ),
                value: ($display.riddenOpacity).railTraced("DisplaySliderRow"),
                range: 0...1,
                step: 0.05,
                format: { displayDecimal($0, places: 2) },
                onCommit: { display.persist() }
            )
        }
    }

    // MARK: - 3c. Station markers

    private var stationMarkerSection: some View {
        @Bindable var display = display
        return Section(localization.text("ios.stationMarkers", fallback: "Station markers")) {
            DisplaySliderRow(
                title: localization.countryText(
                    "disp.terminalRadius", fallback: "Selected origin/destination size"),
                note: localization.text(
                    "ios.note.terminalRadius",
                    fallback: "The full-size dots shown for the selected ride's origin and destination."
                ),
                value: ($display.terminalRadius).railTraced("DisplaySliderRow"),
                range: 3...20,
                step: 1,
                format: displayPoints,
                onCommit: { display.persist() }
            )
            DisplaySliderRow(
                title: localization.countryText("disp.stopRadius", fallback: "Stop center-dot size"),
                note: localization.text(
                    "ios.note.stopRadius",
                    fallback: "The small route-coloured centre inside an intermediate stop's dot."),
                value: ($display.stopRadius).railTraced("DisplaySliderRow"),
                range: 2...16,
                step: 1,
                // The stored number is the web app's legacy slider value; what
                // it sets is that number times `stopCentreSliderScale`, so the
                // read-out shows the radius rather than the slider position.
                format: { displayPoints($0 * DisplaySettings.stopCentreSliderScale) },
                onCommit: { display.persist() }
            )
            DisplaySliderRow(
                title: localization.countryText(
                    "disp.passRadius", fallback: "Stop / pass-through outer size"),
                note: localization.text(
                    "ios.note.passRadius",
                    fallback: "The outer circle for intermediate calls and pass-throughs."),
                value: ($display.passRadius).railTraced("DisplaySliderRow"),
                range: 1...12,
                step: 1,
                format: displayPoints,
                onCommit: { display.persist() }
            )
            DisplaySliderRow(
                title: localization.countryText(
                    "disp.markerStrokeScale", fallback: "Marker border width"),
                note: localization.text(
                    "ios.note.markerStroke", fallback: "The border width of every ride marker."),
                value: ($display.markerStrokeScale).railTraced("DisplaySliderRow"),
                range: 0.5...3,
                step: 0.1,
                format: { displayDecimal($0, places: 1) + "×" },
                onCommit: { display.persist() }
            )
        }
    }

    // MARK: - 4. Selection and focus

    private var selectionSection: some View {
        @Bindable var display = display
        return Section(localization.text("ios.selectionFocus", fallback: "Selection & focus")) {
            DisplaySliderRow(
                title: localization.countryText("disp.focusBoost", fallback: "Selection zoom boost"),
                note: localization.text(
                    "ios.note.focusBoost",
                    fallback: "How much thicker the selected ride is drawn."),
                value: ($display.focusBoost).railTraced("DisplaySliderRow"),
                range: 0...6,
                step: 1,
                format: { "+" + displayDecimal($0, places: 0) },
                onCommit: { display.persist() }
            )
            DisplaySliderRow(
                title: localization.countryText("disp.dimOpacity", fallback: "Off-date dimming"),
                note: localization.text(
                    "ios.note.dimOpacity",
                    fallback: "Rides that are not on the selected date fade to this opacity."),
                value: ($display.dimOpacity).railTraced("DisplaySliderRow"),
                range: 0...1,
                step: 0.02,
                format: { displayDecimal($0, places: 2) },
                onCommit: { display.persist() }
            )
            SettingToggleRow(
                title: localization.countryText(
                    "disp.fullCrossDay", fallback: "Show full cross-day runs"),
                note: localization.text(
                    "ios.note.fullCrossDay",
                    fallback:
                        "Off draws the half of an overnight ride that runs on the other calendar day as a dashed line."
                ),
                isOn: (Binding(
                    get: { display.showFullCrossDay },
                    set: { display.showFullCrossDay = $0; display.persist() }
                )).railTraced("SettingToggleRow")
            )
        }
    }

    // MARK: - 5. Reset

    private var resetSection: some View {
        Section {
            Button(
                localization.text("ios.resetDefaults", fallback: "Reset to defaults"),
                role: .destructive
            ) {
                RailTrace.mark("Button")
                confirmReset = true
            }
            .accessibilityIdentifier("settingsResetButton")
        } footer: {
            // Lists what `DisplaySettings.reset()` changes; the unit test
            // `SampleTripsAndResetTests` pins that list to the function.
            Text(
                localization.text(
                    "ios.note.reset",
                    fallback:
                        "Resets map style, network era, name readings and translations. Language, theme and opening view are kept. Your trips and exported data are untouched."
                ))
        }
        .confirmationDialog(
            localization.text("ios.resetDefaults.confirmTitle", fallback: "Reset display settings?"),
            isPresented: $confirmReset,
            titleVisibility: .visible
        ) {
            Button(
                localization.text("ios.resetDefaults.confirm", fallback: "Reset"),
                role: .destructive
            ) {
                RailTrace.mark("Button")
                display.reset()
                // `reset` clears `nameReadingsCustomized`, which puts the three
                // reading toggles back to tracking the interface language —
                // `nil` is how the engine spells that.
                localization.setNameReadings(nil)
                display.syncNameReadingDefaults(to: localization.language)
            }
            .accessibilityIdentifier("settingsResetConfirm")
        } message: {
            Text(localization.text("ios.note.reset"))
        }
    }

    // MARK: - Diagnostics

    private var diagnosticsSection: some View {
        Section(localization.text("ios.diagnostics", fallback: "Diagnostics")) {
            LabeledContent(
                localization.text("ios.displayNetwork", fallback: "Display network"),
                value: localization.text(
                    "ios.displayNetworkValue",
                    params: [
                        "loaded": .number(Double(network.activeRegionCount)),
                        "requested": .number(Double(network.requestedRegionCount)),
                        "kb": .number(Double(network.activeNetworkBytes) / 1024),
                    ],
                    fallback:
                        "\(network.activeRegionCount)/\(network.requestedRegionCount) · "
                        + "\(network.activeNetworkBytes / 1024) KB"))
            if let failure = controller.selectedStationFailure {
                RailStatusLabel(kind: .error, text: failure)
            }
            if let failure = network.networkFailure {
                RailStatusLabel(kind: .error, text: failure)
            }
            if let failure = localization.readingsFailure {
                RailStatusLabel(kind: .error, text: failure)
            }
            networkStatus
        }
    }

    /// Pass 3: which packages loaded, which failed and the Retry button
    /// live in Data Library's availability section, the one home for package
    /// state. This page keeps only the read-out that section does not show.
    @ViewBuilder
    private var networkStatus: some View {
        if case .loaded(_, _, let elapsed) = network.state {
            LabeledContent(
                localization.text("ios.decodeTime", fallback: "Decode time"),
                value: "\(elapsed.milliseconds) ms")
        }
    }
}

// MARK: - Read-outs

/// `toFixed(n)`, the web app's slider read-out format.
///
/// File-scope rather than a member of the view: conforming to `View` isolates
/// the whole type to the main actor, and a `@MainActor` static function cannot
/// be handed to a plain `(Double) -> String` parameter.
private func displayDecimal(_ value: Double, places: Int) -> String {
    String(format: "%.\(places)f", value)
}

/// The web app's read-out says `px`. This one says `pt`, because that is what
/// the number is here — a point size the display scales, not a device pixel.
private func displayPoints(_ value: Double) -> String {
    displayDecimal(value, places: value == value.rounded() ? 0 : 1) + " pt"
}

/// A slider with its label above and its explanation below.
///
/// The label does not share a fixed-width row with the slider: at accessibility
/// text sizes a 180 pt slider beside a wrapped label is how a control ends up
/// two points wide (§10.1 — space is found by re-laying out, never by shrinking
/// type). `ViewThatFits` drops the read-out onto its own line when the title no
/// longer leaves room for it.
private struct DisplaySliderRow: View {
    let title: String
    var note: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String
    var onCommit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: RailSpacing.s12) {
                    Text(title)
                    Spacer(minLength: 8)
                    readout
                }
                VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                    Text(title)
                    readout
                }
            }
            Slider(value: $value, in: range, step: step) { editing in
                if !editing { onCommit() }
            }
            .accessibilityLabel(title)
            .accessibilityValue(format(value))
            if let note {
                Text(note)
                    .railText(.secondary)
            }
        }
        .padding(.vertical, RailSpacing.rowVertical)
    }

    private var readout: some View {
        Text(format(value))
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }
}

/// A toggle that carries its own explanation, so no part of this screen needs
/// a general help paragraph to be understood (§5.9).
private struct SettingToggleRow: View {
    let title: String
    let note: String
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            Toggle(title, isOn: $isOn)
            Text(note)
                .railText(.secondary)
        }
        .padding(.vertical, RailSpacing.rowVertical)
    }
}
