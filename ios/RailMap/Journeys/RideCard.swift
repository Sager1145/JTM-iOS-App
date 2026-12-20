import RailCore
import RailPresentation
import SwiftUI

/// Bottom of the complete action hit targets, measured from the top of the
/// presented menu at scroll origin. The host owns any bottom safe area.
struct TripActionHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct TripHeaderHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct TripActionsInContent: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct TripActionMeasurement: ViewModifier {
    let atMinimum: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        // Measure the fixed viewport and the scrolling content independently.
        // A scroll offset must never change the resting height.
        ScrollViewReader { scroll in
            content.onChange(of: atMinimum) { _, lowered in
                guard lowered else { return }
                withAnimation(reduceMotion ? nil : RailMotion.gesture) {
                    scroll.scrollTo("tripContentOrigin", anchor: .top)
                }
            }
        }
        .backgroundPreferenceValue(TripActionsInContent.self) { bottom in
            if bottom > 0 {
                GeometryReader { viewport in
                    let top = viewport.frame(in: .named("tripMenuTop")).minY
                    Color.clear.preference(key: TripActionHeightKey.self,
                                           value: ceil((top + bottom) * scale) / scale)
                        .preference(key: TripHeaderHeightKey.self, value: top)
                }
            }
        }
    }
}

/// §5.2 / §7.2 — the selected journey, as the ride panel draws it.
///
/// This is the same journey the sidebar pushes into a navigation stack, but it
/// is not a pushed screen: it is the panel's single surface showing something
/// else. So it has to be legible at every height the panel can rest at, and
/// the way it gets there is the point.
///
/// **The header is one container at all three stages.** Compact and expanded do
/// not swap two different headers — the same `HStack`, holding the same
/// `VStack`, holding the same `Text(train.number)`, changes its alignment, its
/// spacing, its fonts and which of its children exist. That is what lets the
/// train number *travel* from the small line at the top of a collapsed card to
/// the title of an open one instead of cross-fading into a different view at a
/// different place (§4.4, §9.1). Replace the header per stage and the reader
/// loses the thread of what they tapped.
///
/// **The identity is the title in every state, and the state is a block below
/// it.** The resolver's `title` becomes "路线需要检查" or "已从地图隐藏" when
/// something has happened to the journey, and rendering that *as the card's
/// heading* would mean the reader who selected 踊り子1号 is looking at a card
/// whose biggest text is not 踊り子1号. §5.2's 状态放大 wants the state
/// amplified, not the identity replaced — so the title stays the train number
/// and `JourneyStateBlock` carries what the resolver decided.
///
/// **Nothing here decides which action is primary.** The single filled button,
/// the quiet verbs and the More menu all come from one `JourneyPresentation`
/// (§3.3, §11.2). A card that re-derived "is it hidden, is it playing, did the
/// route fail" from the train would be the fifth place in the app answering a
/// question that has one answer.
struct RideCard: View {
    let train: Train
    /// The resolved surface — see `JourneyPresentationResolver.selected`.
    var presentation: JourneyPresentation
    var dateChipTitle: String?
    var onClose: () -> Void
    var onPrimary: (JourneyPresentation.PrimaryAction) -> Void
    var onSecondary: (SecondaryAction) -> Void
    /// §5.3: confirm that this journey was ridden, or take it back.
    ///
    /// Passed through to ``RideDetailContent`` rather than resolved into a
    /// `SecondaryAction`, and the difference is deliberate. The resolver
    /// decides which ONE verb is primary for a journey (§11.2) out of hiding,
    /// playing and route repair; whether a record was ridden is not a verb
    /// competing with those — it is a field of the record, reported in the
    /// record's own cards next to Visibility, and confirmed from the card that
    /// explains why the mileage is not being counted.
    var onSetRidden: ((Bool) -> Void)?
    /// Trip event notes. The presenter belongs to the sheet that owns this
    /// card; the card only starts an add and lists what exists.
    var tripNoteFlow: TripNoteFlow?
    var previewGroup: JourneyGroup?
    var openGroups: (() -> Void)? = nil
    var changeMemberships: (([JourneyGroup]) -> Void)?
    var atMinimum = false
    @Environment(ItineraryStore.self) private var itineraries: ItineraryStore?

    @Environment(AppLocalization.self) private var localization
    @Environment(DisplaySettings.self) private var display: DisplaySettings?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(PanelMorph.self) private var morph: PanelMorph?
    /// Pass 3: the card's Share opens the one composer the workspace owns.
    @Environment(\.openShare) private var openShare
    @Environment(\.tripExpansion) private var tripExpansion
    @State private var shareRequest: ShareRequest?

    private var stage: SheetStage { morph?.stage ?? .expanded }
    /// Where the sheet is between its compact and half stops, 0…1.
    ///
    /// The same number `PanelHeader` interpolates against, and it is here for
    /// the same reason: §9.5.5 point 6 — the bound `PresentationDetent` only
    /// changes once the sheet has SETTLED, so a header keyed off `stage` alone
    /// changes a beat after the finger and does it in one step. This card used
    /// to do exactly that, which meant one drag moved two headers on two
    /// different clocks: the panel's title tracked the finger while the
    /// journey's did not.
    private var expansionProgress: CGFloat { morph?.expansion ?? 1 }
    @ScaledMetric(relativeTo: .subheadline) private var compactNumberSize: CGFloat = 15
    /// The collapsed height of the two rows that belong to one stop only.
    @ScaledMetric(relativeTo: .subheadline) private var dateChipHeight: CGFloat = 27
    @ScaledMetric(relativeTo: .caption) private var identityLineHeight: CGFloat = 17
    @ScaledMetric(relativeTo: .caption2) private var badgeHeight: CGFloat = 20

    private var isCompact: Bool { stage == .compact }

    /// Whether the identity header scrolls WITH the card instead of standing
    /// above it.
    ///
    /// Normally it is fixed, and that is right: it is the answer to "which
    /// journey is this", and a reader who has scrolled to the stop list should
    /// not have lost the name of the service they are reading about.
    ///
    /// It stops being right in one window. A landscape phone is 402 points
    /// tall, and at an accessibility text size the panel column carries TWO
    /// fixed headers — `PanelHeader` above and this one — whose combined
    /// height exceeds it. `tabPage`'s `VStack` cannot shrink either of them, so
    /// it overflowed and was clipped at BOTH ends: the date's year row and the
    /// panel title went off the top while the actions went under the tab bar,
    /// and nothing the reader could do reached either.
    ///
    /// So in that one case the second fixed header becomes scrolling content.
    /// `PanelHeader` stays put — it answers "where am I" and carries the
    /// global entries (§16 wayfinding) — and everything about the JOURNEY
    /// joins the scroll it already had. One scroll container, not two: a
    /// wrapper around `tabPage` would have nested this card's own `ScrollView`
    /// inside another, which trades a clipped header for two competing
    /// scrolls.
    ///
    /// Deliberately keyed on `verticalSizeClass` rather than on a measured
    /// height: it is exactly the "short window" the trait exists to name, and
    /// it is `.regular` on an iPhone in portrait and on every iPad, which is
    /// why those keep the fixed header at every text size.
    private var scrollsHeader: Bool {
        dynamicTypeSize.isAccessibilitySize
            && verticalSizeClass == .compact
            && !isCompact
    }

    /// The morph's driver.
    ///
    /// Reduce Motion collapses the continuous value back to its two named
    /// ends, and the modifier at the bottom of `body` turns that step into
    /// §9.4's short in-place replacement. Identical to `PanelHeader`'s rule on
    /// purpose: two headers morphing on two clocks during one drag is worse
    /// than either rule applied consistently.
    @ViewBuilder private var serviceTitle: some View {
        let name = JourneyTitle.cardName(localization.journeyDisplayTrain(train), showsTranslation: display?.showJourneyTranslations == true)
        if isCompact {
            Text(verbatim: name.primary)
        } else {
            VStack(alignment: .leading, spacing: RailSpacing.s2) {
                JourneyServiceFields(train: train)
                if name.original != nil {
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    Text(verbatim: name.primary).tripElement(.translation).font(.subheadline)
                    #else
                    Text(verbatim: name.primary).font(.subheadline).tripDetailFade(tripExpansion)
                    #endif
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var routeTiming: RouteTimingView {
        RouteTimingView(
            origin: train.origin, destination: train.destination,
            departure: departureTime, arrival: arrivalTime,
            originPlatform: train.stops.first?.platformNumber,
            destinationPlatform: train.stops.last?.platformNumber,
            originCode: train.originStationCode, destinationCode: train.destinationStationCode,
            region: Region.resolved(train))
    }

    private var progress: CGFloat {
        let live = min(max(expansionProgress, 0), 1)
        return reduceMotion ? (stage == .compact ? 0 : 1) : live
    }

    private func interpolated(_ compact: CGFloat, _ expanded: CGFloat) -> CGFloat {
        compact + (expanded - compact) * progress
    }

    // The card mask reveals the final scroll hierarchy in both directions.
    private var mountsDetailBody: Bool {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        true
        #else
        tripExpansion.detailsReady
        #endif
    }

    var body: some View {
        VStack(spacing: 0) {
            if !scrollsHeader {
                header
                    .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                    .padding(.bottom, interpolated(12, 8)) // ui-token-ok: animated geometry
            }

            Group {
                if !isCompact && !scrollsHeader && !mountsDetailBody {
                    #if !os(iOS) || targetEnvironment(macCatalyst)
                    // Match the first row of the scroll view without creating
                    // its UIKit scroll host and lazy layout on the tap frame.
                    routeTiming
                        .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                        .padding(.top, RailSpacing.s4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .tripDetailFade(tripExpansion)
                    #endif
                } else if !isCompact {
                    ScrollView {
                        // Keep the actions measurable even in a short viewport.
                        // RideDetailContent owns the lazy timeline below them.
                        VStack(alignment: .leading, spacing: WorkspaceMenuMetrics.contentSpacing) {
                            if scrollsHeader {
                                // No bottom padding of its own here: the stack's
                                // own shared spacing is what separates it from
                                // the route below, and adding both would open a
                                // gap this card does not have anywhere else.
                                header
                                    .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                            }

                            routeTiming
                                .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)

                            if mountsDetailBody {
                                // §5.5: when the route needs a decision, the reason and
                                // the affected interval come BEFORE the actions.
                                if JourneyStateBlock.isPresent(presentation) {
                                    JourneyStateBlock(presentation: presentation)
                                        .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                                        #if os(iOS) && !targetEnvironment(macCatalyst)
                                        .compositingGroup()
                                        .tripDetailFade(tripExpansion)
                                        #endif
                                }

                                QuietActionGroup(
                                    presentation: presentation,
                                    arrangesJourneyControlsInOneRow: true,
                                    addNote: tripNoteFlow.map { flow in { flow.beginAdd(train: train) } },
                                    openGroups: openGroups,
                                    perform: onPrimary,
                                    performSecondary: onSecondary
                                )
                                .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                                .frame(minHeight: WorkspaceMenuMetrics.touchSide)
                                #if os(iOS) && !targetEnvironment(macCatalyst)
                                .compositingGroup()
                                .tripDetailFade(tripExpansion)
                                #endif
                                .background {
                                    GeometryReader { actions in
                                        Color.clear.preference(
                                            key: TripActionsInContent.self,
                                            value: actions.frame(in: .named("tripScrollContent")).maxY)
                                    }
                                }

                                #if !os(iOS) || targetEnvironment(macCatalyst)
                                if let itineraries, let changeMemberships {
                                    if let previewGroup {
                                        let member = train.belongs(to: previewGroup.id)
                                        Button {
                                            RailTrace.mark("Button")
                                            toggleMembership(previewGroup, update: changeMemberships)
                                        } label: {
                                            Label(localization.text(
                                                member ? "ios.journeyGroup.removeNamed" : "ios.journeyGroup.addNamed",
                                                params: ["group": .string(previewGroup.name)]),
                                                  systemImage: member ? "minus.circle" : "plus.circle")
                                        }
                                        .buttonStyle(.railSecondary)
                                        .accessibilityIdentifier("groupPreviewToggle")
                                        .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                                    }
                                    Menu {
                                        ForEach(itineraries.orderedJourneyGroups) { group in
                                            let member = train.belongs(to: group.id)
                                            Button {
                                                RailTrace.mark("Button")
                                                toggleMembership(group, update: changeMemberships)
                                            } label: {
                                                Label(group.name, systemImage: member ? "checkmark" : "folder")
                                            }
                                        }
                                        Button { RailTrace.mark("Button"); onSecondary(.edit) } label: {
                                            Label(localization.text("ios.journeyGroup.create"), systemImage: "folder.badge.plus")
                                        }
                                    } label: {
                                        HStack(spacing: RailSpacing.s8) {
                                            Image(systemName: "folder")
                                            Text(train.journeyGroups.isEmpty ? localization.text("ios.journeyGroup.none")
                                                 : train.journeyGroups.map(\.name).joined(separator: " · "))
                                                .multilineTextAlignment(.leading).foregroundStyle(.primary)
                                            Spacer()
                                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                                        }
                                        .font(.subheadline)
                                        .frame(minHeight: RailSize.touch)
                                        .contentShape(Rectangle())
                                    }.railTraceTap("Menu")
                                    .jtmBorderlessAction()
                                    .menuIndicator(.hidden)
                                    .accessibilityIdentifier("rideGroups")
                                    .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                                }

                                #endif
                                // The stop timeline and the service metadata — L3 and
                                // L4 (§3.1), below the Hero that answers L1 and L2.
                                //
                                // `onRebuild` is deliberately NOT forwarded, and this
                                // is the one place it matters: `RideDetailContent`
                                // draws its own §5.5 route-state card, and handing it
                                // a rebuild action would put a second button for the
                                // same task on a surface whose Hero already carries it
                                // as the one filled action (§3.1: 同一表面最多出现一个
                                // 填充强调的主按钮). The card stays as the explanation
                                // it is; the Hero above owns the verb. The pushed
                                // detail screen still gets the action, because there
                                // the card IS the surface.
                                RideDetailContent(
                                    train: train,
                                    includesIdentity: false,
                                    includesStationPair: false,
                                    surface: AnyShapeStyle(Color.primary.opacity(0.05)),
                                    scrolls: false,
                                    onSetRidden: onSetRidden,
                                    tripNoteFlow: tripNoteFlow,
                                    actionButtonHeight: SheetIconButton<Image>.visualSide
                                )
                                #if os(iOS) && !targetEnvironment(macCatalyst)
                                .tripDetailFade(tripExpansion)
                                #endif
                            }
                        }
                        .padding(.top, RailSpacing.s4)
                        .coordinateSpace(name: "tripScrollContent")
                        .id("tripContentOrigin")
                        #if !os(iOS) || targetEnvironment(macCatalyst)
                        .tripDetailFade(tripExpansion)
                        #endif
                    }
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    .modifier(TripBodyReveal(expansion: tripExpansion))
                    #endif
                    .modifier(TripActionMeasurement(atMinimum: atMinimum))
                // No bottom content margin here, and that is the fix rather
                // than an omission: the panel reaches under the system tab
                // bar, and SwiftUI already insets this scroll view's content
                // by that strip as bottom safe area. The `104` that used to be
                // on this line was a second copy of it — `.contentMargins`
                // composes with the safe area instead of replacing it — which
                // ended the card 200 points above the window rather than 83.
                // See `UtilityDestination.swift`'s note.
                    .transition(RailMotion.disclosure(reduceMotion: reduceMotion))
                }
            }
            // This animation belongs only to mounting the detail body. Keeping
            // it on this subgroup prevents the same transaction from animating
            // the header's font, padding and reserved heights under Reduce
            // Motion. The header remains 1:1 normally and changes immediately
            // between named states when motion is reduced.
            // Through the helper rather than as a hand-written ternary. The two
            // spell the same swap, and the helper is the one that keeps
            // spelling it when the Reduce Motion stand-in changes — which is
            // the entire reason `RailMotion.animation(_:reduceMotion:)` exists.
            .animation(
                RailMotion.animation(RailMotion.enter, reduceMotion: reduceMotion),
                value: isCompact)
        }
        // The one thing in this card that CANNOT be interpolated: the body is
        // mounted or it is not, and mounting the whole detail stack at the
        // collapsed stop to fade it would cost the map the frames the collapsed
        // stop exists to give it.
        //
        // So it is a threshold, and this is what makes its `.transition`
        // actually run — a transition is inert without an animated transaction
        // around the insertion. Keyed on `isCompact` rather than on the live
        // height, which is what keeps it from touching the header: the header's
        // interpolated values change on frames where `isCompact` did not, and
        // `animation(_:value:)` only animates the transaction that changed the
        // value it was given.
        .fullScreenCover(item: $shareRequest) { request in
            openShare?.composer(request)
        }
        .transaction { transaction in
            if reduceMotion {
                // Do not inherit the system sheet's movement transaction. The
                // body subgroup above still supplies its own opacity-only fade.
                transaction.animation = nil
            }
        }
    }

    private func toggleMembership(_ group: JourneyGroup, update: ([JourneyGroup]) -> Void) {
        var groups = train.journeyGroups
        if train.belongs(to: group.id) { groups.removeAll { $0.id == group.id } }
        else { groups.append(group) }
        update(groups)
    }

    // MARK: - the header, morphing

    /// One header at every stop, interpolated — never two headers swapped.
    ///
    /// Every number below is a function of ``progress``, so the train number
    /// GROWS from the collapsed line into the open card's title instead of
    /// cross-fading into a different view at a different place (§4.4, §9.1).
    /// The two rows that belong to one stop only — the date chip and the
    /// station pair below — fade and collapse their height on the same clock,
    /// the way `PanelHeader` handles its subtitle.
    ///
    /// There is deliberately NO animation on any of this. The value is already
    /// tracking the reader's finger; putting a spring on it would add lag to a
    /// gesture that is already 1:1, which is the opposite of what §9.3 asks.
    private var header: some View {
        // `.top` at every stop rather than `.center` when collapsed. An
        // alignment cannot be interpolated, so it was the one thing in this
        // row that still jumped mid-drag; the buttons take a small
        // interpolated top inset instead, which reads as centred against the
        // short collapsed block and as top-aligned against the tall open one.
        RideIdentityHeaderLayout(progress: progress, spacing: RailSpacing.s8) {
            // The journey's own mark, the same square the list row and the
            // detail screen draw it in — this card is what a tapped row opens
            // into, and the mark is the thing that says it is still the same
            // journey. Its side is interpolated like everything else here, so
            // it grows with the number beside it rather than stepping when the
            // sheet settles.
            RouteLogoSquare(train: train, side: interpolated(36, 46)).tripElement(.logo)

            // The filing date stays below the service title in the column
            // beside the logo, matching the journey list's identity header.
            ZStack(alignment: .leading) {
                // The resolver supplies the date as metadata rather than a control.
                if let date = dateChipTitle {
                    dateChip(date)
                        .opacity(progress)
                        // Reserved height only while the row is collapsing.
                        // Fully open it sizes itself, for exactly the reason
                        // `PanelHeader`'s subtitle does: `dateChipHeight` is a
                        // scaled estimate of ONE line, and at an accessibility
                        // size this chip holds two — clipping the second is the
                        // same loss the wrap was added to prevent.
                        .frame(
                            height: progress >= 1 ? nil : dateChipHeight * progress,
                            alignment: .top)
                        .clipped()
                        .accessibilityHidden(progress < 0.5)
                        #if os(iOS) && !targetEnvironment(macCatalyst)
                        // Move the measured chip outside its local clipping frame.
                        .tripElement(.date)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        #else
                        .tripDetailFade(tripExpansion)
                        #endif
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                serviceTitle
                    .accessibilityIdentifier("selectedJourney-\(train.id)")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .contentTransition(.identity)
                    .lineLimit(progress > 0.5 ? nil : 1)
                    .fixedSize(horizontal: false, vertical: progress > 0.5)

                // Collapsed, the journey has to say what it is in one line: the
                // pair of stations and the time it left. The reason the panel
                // is collapsed is that the reader wants the map, not that they
                // stopped caring which journey is on it. Open, `RouteTiming`
                // below says the same thing properly, so this one gives its
                // height back rather than repeating it.
                VStack(alignment: .leading, spacing: RailSpacing.s4) {
                    HStack(spacing: RailSpacing.s4) {
                        Text(localization.originName(of: train))
                        Image(systemName: "arrow.right")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                        Text(localization.destinationName(of: train))
                        if let time = departureTime {
                            Text("·")
                            Text(JourneyTimeText.compact(time.shown)).monospacedDigit()
                        }
                    }
                    .railText(.tertiary)
                    .lineLimit(1)

                    // Collapsed, the state still has to be visible: a journey
                    // whose route failed must not look identical to one that
                    // drew (§3.1 — colour second, text first).
                    if let badge = presentation.heroStatus {
                        JourneyStatusBadge(status: badge, compact: true)
                    }
                }
                // Only the compact identity needs separation from the title.
                // At the expanded stop its height and its spacing both become
                // zero, so it leaves no invisible gap below the heading.
                .padding(.top, interpolated(2, 0)) // ui-token-ok: animated geometry
                .opacity(1 - progress)
                .frame(height: collapsedIdentityHeight * (1 - progress), alignment: .top)
                .clipped()
                .accessibilityHidden(progress > 0.5)
            }

            HStack(spacing: 2) {
                if openShare != nil {
                    SheetIconButton(
                        systemImage: "square.and.arrow.up",
                        accessibilityLabel: Text(localization.text("ios.journeyShare.title")),
                        action: { shareRequest = ShareRequest(scope: .journey, journey: train) }
                    )
                    .accessibilityIdentifier("journeyShareButton")
                }
                // Compact offers the one action the resolver chose; open offers
                // the whole group below. The close button is in the same place
                // in both.
                if isCompact, let primary = presentation.primaryAction {
                    let appearance = primary.appearance(localization)
                    SheetIconButton(
                        systemImage: appearance.systemImage,
                        accessibilityLabel: Text(appearance.label),
                        action: { onPrimary(primary) }
                    )
                }

                SheetIconButton(
                    systemImage: "xmark",
                    accessibilityLabel: Text(
                        localization.journeyText(
                            "ios.journey.backToList", fallback: "Back to the list")),
                    action: onClose
                )
                .accessibilityIdentifier("journeyBackToList")
            }
            .padding(.top, actionsTopInset)
            .tripHeaderActions(tripExpansion)
        }
        .accessibilityElement(children: .contain)
    }

    /// The height the collapsed identity block gives back as the card opens.
    ///
    /// Derived from the two scaled metrics rather than measured from the live
    /// view: a height read back from a view this same number is scaling is a
    /// layout loop, and it would settle at zero.
    private var collapsedIdentityHeight: CGFloat {
        presentation.heroStatus == nil
            ? identityLineHeight
            : identityLineHeight + 4 + badgeHeight
    }

    /// Where the trailing buttons sit against the collapsed text block.
    ///
    /// An alignment cannot be interpolated, so the row is `.top` at every stop
    /// and this is what keeps the collapsed form READING as centred: half the
    /// difference between the text block and the 40-point button, going to
    /// zero as the card opens and the block grows past it.
    private var actionsTopInset: CGFloat {
        let block = compactNumberSize * 1.2 + 2 + collapsedIdentityHeight
        return max(0, (block - WorkspaceMenuMetrics.buttonSide) / 2) * (1 - progress)
    }

    private func dateChip(_ date: String) -> some View {
        // §3.2's eyebrow: the date this journey is filed under, and nothing
        // else.
        //
        // It used to be a Button that entered that day's list (§5.2), and that
        // was the last route by which choosing ONE line chose a DAY. Its cost
        // was the shape of the interaction rather than the tap: the control
        // appeared the moment a line was picked, sat at the top of the card
        // wearing the accent, and answered by scoping the whole log to that
        // date AND dropping the selection — so the reader who touched it had
        // gone from "this journey" to "this day", and getting back to the
        // journey they were already looking at took another pick. One click on
        // a line now means one thing. The date bar in the panel header is
        // where a day is asked for, and it is one press either way.
        //
        // Drawn as plain text rather than as a tinted capsule now, because a
        // capsule in the accent colour is a promise that it can be pressed.
        // The leading chevron went the same way and for the same reason: it
        // outlived the Button it belonged to, and a back-chevron in front of a
        // date is a stronger promise than the capsule ever was — a capsule
        // only says "press me", while a chevron says where pressing goes.
        // What is left is what §3.2 asked for, a line of metadata: the day
        // this journey is filed under. The title carries the service type.
        chipContent
            #if !os(iOS) || targetEnvironment(macCatalyst)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            #endif
            // Use the text's own line height so the layout's 5 pt gap matches
            // the list card's title/date stack.
            // The whole date, spoken, whichever way it is drawn — a reader
            // hearing this must not be given the wrapped halves as two
            // fragments.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(date))
    }

    @ViewBuilder
    private var chipContent: some View {
        let date = dateChipTitle ?? ""
        // At an accessibility size the date WRAPS rather than losing anything.
        //
        // The year is part of the record's identity — 「12-31」 is ambiguous the
        // moment the reader has two years of journeys — so it is not the thing
        // that gives way. What gives way is the single line: the year goes
        // above, the month and day below, and the train type drops because it
        // is already the first word of the title directly underneath.
        HStack(spacing: RailSpacing.s4) {
            if dynamicTypeSize.isAccessibilitySize, let split = Self.splitDate(date) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(split.year).monospacedDigit()
                    Text(split.monthDay).monospacedDigit()
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(date).monospacedDigit().lineLimit(1)
            }
        }
    }

    /// `2025-12-31` as its year and the rest of it.
    ///
    /// `nil` for anything that is not a leading four-digit year followed by a
    /// separator — the two date sentinels, and any spelling a future package
    /// introduces — so an unrecognised string is drawn whole on one line
    /// rather than split at a guess.
    private static func splitDate(_ date: String) -> (year: String, monthDay: String)? {
        guard date.count > 5 else { return nil }
        let year = String(date.prefix(4))
        guard year.allSatisfy(\.isNumber) else { return nil }
        let rest = date.dropFirst(5)
        guard !rest.isEmpty else { return nil }
        return (year, String(rest))
    }

    // MARK: - times

    private var departureTime: StopTimingStatus.TimeDisplay? { RideCardTimeText.departureDisplay(train.stops) }

    /// The last call's arrival. `25:10` stays `25:10` — §7.3 keeps a 24+ hour
    /// business time as written rather than rolling it into the next date.
    private var arrivalTime: StopTimingStatus.TimeDisplay? { RideCardTimeText.arrivalDisplay(train.stops) }
}

/// The clocks a trip card prints, resolved from the boarding and alighting
/// stops.
///
/// Each side shows its effective clock: the recorded actual one when there is
/// one, else the scheduled one. When both exist and differ the scheduled clock
/// rides along (struck through) with the signed offset. A side with neither is
/// `nil` - never a placeholder such as `00:00` - and the views drop that side's
/// text instead of leaving a gap.
enum RideCardTimeText {
    static func departureDisplay(_ stops: [Stop]) -> StopTimingStatus.TimeDisplay? {
        stops.boardingStopIndex.flatMap { departureDisplay(of: stops[$0]) }
    }

    static func arrivalDisplay(_ stops: [Stop]) -> StopTimingStatus.TimeDisplay? {
        stops.alightingStopIndex.flatMap { arrivalDisplay(of: stops[$0]) }
    }

    /// One given stop's departure side: actual, else scheduled.
    static func departureDisplay(of stop: Stop) -> StopTimingStatus.TimeDisplay? {
        StopTimingStatus.timeDisplay(
            scheduled: firstNonEmpty(stop.departure, stop.arrival),
            actual: firstNonEmpty(stop.actualDeparture, stop.actualArrival))
    }

    /// One given stop's arrival side: actual, else scheduled.
    static func arrivalDisplay(of stop: Stop) -> StopTimingStatus.TimeDisplay? {
        StopTimingStatus.timeDisplay(
            scheduled: firstNonEmpty(stop.arrival, stop.departure),
            actual: firstNonEmpty(stop.actualArrival, stop.actualDeparture))
    }

    static func departure(_ stops: [Stop]) -> String? { departureDisplay(stops).map { JourneyTimeText.compact($0.shown) } }

    static func arrival(_ stops: [Stop]) -> String? { arrivalDisplay(stops).map { JourneyTimeText.compact($0.shown) } }

    static func departure(of stop: Stop) -> String? { departureDisplay(of: stop).map { JourneyTimeText.compact($0.shown) } }

    static func arrival(of stop: Stop) -> String? { arrivalDisplay(of: stop).map { JourneyTimeText.compact($0.shown) } }

    /// The effective clock of one stop: actual if recorded, else scheduled.
    static func effective(scheduled: String?, actual: String?) -> String? {
        firstNonEmpty(actual, scheduled)
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        values.lazy.compactMap { $0 }.first { !$0.isEmpty }
    }
}

/// Positions the selected journey's identity as one continuously moving
/// header rather than swapping compact and expanded variants.
///
/// The title stays beside the logo at every detent. The date unfolds below
/// the title as the sheet opens. Progress animates the same views throughout
/// the drag instead of swapping layouts at a detent boundary.
private struct RideIdentityHeaderLayout: Layout {
    var progress: CGFloat
    var spacing: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private var clampedProgress: CGFloat { min(max(progress, 0), 1) }

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        metrics(proposedWidth: proposal.width, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()
    ) {
        let metrics = metrics(proposedWidth: bounds.width, subviews: subviews)
        guard subviews.count == 4 else { return }

        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: .unspecified)
        subviews[1].place(
            at: CGPoint(
                x: bounds.minX + metrics.metadataX,
                y: bounds.minY + metrics.metadataY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: metrics.metadataWidth, height: nil))
        subviews[2].place(
            at: CGPoint(
                x: bounds.minX + metrics.identityX,
                y: bounds.minY + metrics.identityY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: metrics.identityWidth, height: nil))
        subviews[3].place(
            at: CGPoint(
                x: bounds.maxX - metrics.actions.width,
                y: bounds.minY),
            anchor: .topLeading,
            proposal: .unspecified)
    }

    private func metrics(proposedWidth: CGFloat?, subviews: Subviews) -> Metrics {
        guard subviews.count == 4 else {
            return Metrics(size: .zero)
        }

        let progress = clampedProgress
        let logo = subviews[0].sizeThatFits(.unspecified)
        let actions = subviews[3].sizeThatFits(.unspecified)
        // With a known panel width, measuring the unwrapped labels first
        // duplicates both text layouts on every drag update.
        let width: CGFloat
        if let proposedWidth, proposedWidth.isFinite {
            width = max(1, proposedWidth)
        } else {
            let title = subviews[2].sizeThatFits(.unspecified)
            let date = subviews[1].sizeThatFits(.unspecified)
            width = max(1, logo.width + 2 * spacing + max(title.width, date.width) + actions.width)
        }

        let metadataX = logo.width + spacing
        let metadataWidth = max(
            1, width - metadataX - actions.width - spacing)
        let metadata = subviews[1].sizeThatFits(
            ProposedViewSize(width: metadataWidth, height: nil))

        let identityX = metadataX
        let identityWidth = metadataWidth
        let identity = subviews[2].sizeThatFits(
            ProposedViewSize(width: identityWidth, height: nil))

        let identityY: CGFloat = 0
        let metadataY = identity.height + 5 * progress
        let identityColumnHeight =
            identity.height + (metadata.height > 0 ? 5 * progress + metadata.height : 0)
        let height = max(logo.height, actions.height, identityColumnHeight)

        return Metrics(
            size: CGSize(width: width, height: height),
            actions: actions,
            metadataX: metadataX,
            metadataY: metadataY,
            metadataWidth: metadataWidth,
            identityX: identityX,
            identityY: identityY,
            identityWidth: identityWidth)
    }

    private struct Metrics {
        var size: CGSize
        var actions: CGSize = .zero
        var metadataX: CGFloat = 0
        var metadataY: CGFloat = 0
        var metadataWidth: CGFloat = 0
        var identityX: CGFloat = 0
        var identityY: CGFloat = 0
        var identityWidth: CGFloat = 0
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
/// The shared route can start above the scroll viewport. Let the outer card
/// own the moving boundary and restore normal clipping as the route lands.
private struct TripBodyReveal: ViewModifier {
    @Environment(\.railOnDockSurface) private var docked
    let expansion: TripExpansion

    func body(content: Content) -> some View {
        if case .card(let motion) = expansion {
            let active = motion.phase == .expanded
            GeometryReader { proxy in
                let viewportTop = proxy.frame(in: .global).minY
                let row = motion.snapshot.frames[.row]
                let distance = min(0, (row?.minY ?? viewportTop) - viewportTop)
                // Start the secondary content below the traveling clocks.
                // The same offset keeps platform badges clear of their station.
                let travel = max(0, (row?.maxY ?? viewportTop) - viewportTop)
                content
                    .environment(\.tripDetailTravel, travel)
                    .scrollClipDisabled()
                    .clipShape(BodyClip(distance: distance, inset: docked ? 0 : proxy.safeAreaInsets.bottom,
                                        progress: motion.progress))
                    // The outer card hides its accessibility tree while inactive.
                    // Keep the UIKit scroll host mounted and discoverable.
                    .allowsHitTesting(active)
            }
        } else {
            content
        }
    }

    /// Clip only the leading edge of the scroll viewport. Preserve the
    /// system's underlap at the home indicator and its final scroll inset.
    private nonisolated struct BodyClip: Shape {
        let distance: CGFloat
        let inset: CGFloat
        var progress: CGFloat
        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let t = min(1, max(0, progress))
            let top = rect.minY + distance * (1 - t)
            return Path(CGRect(x: rect.minX, y: top, width: rect.width, height: rect.maxY + inset - top))
        }
    }
}
#endif
