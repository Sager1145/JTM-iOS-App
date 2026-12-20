import RailCore
import RailPresentation
import SwiftUI

/// The displayed string gates the animation so invisible rounding changes stay quiet.
/// A numeric value gives SwiftUI the direction without parsing a localized string.
private struct StatisticsNumberChange: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    let value: Double?

    private var transition: ContentTransition {
        guard !reduceMotion, text.contains(where: \.isNumber) else { return .opacity }
        if let value, value.isFinite { return .numericText(value: value) }
        return .numericText()
    }

    func body(content: Content) -> some View {
        content
            .contentTransition(transition)
            .animation(reduceMotion ? RailMotion.reduced : RailMotion.statisticsCounter, value: text)
    }
}

extension View {
    func statisticsNumber(_ text: String, value: Double? = nil) -> some View {
        modifier(StatisticsNumberChange(text: text, value: value))
    }
}

// MARK: - card chrome

extension View {
    /// One ordinary content card: §6.4's card radius on a system surface, one
    /// visual step above the panel so the group remains identifiable.
    ///
    /// The surface itself is spelled once, in ``PassportTone/plain``. The
    /// statistics screen now draws three tones of card (§6.1's Memory
    /// personality — see `PassportCardStyle.swift`), and two surfaces that
    /// agree only by coincidence are two that disagree after the next edit.
    /// Every non-statistics card in the Passport workspace keeps calling this
    /// name and keeps getting exactly the card it had.
    func statisticsCard() -> some View {
        passportCard(.plain)
    }
}

// MARK: - §7.8 ProgressSummary

/// What is being computed, how far it has got, and whether the reader has to
/// wait for it.
///
/// §13.2: this is only ever mounted once the work has been running for about
/// 400 ms, so a fast recompute does not flash a spinner. The caller owns that
/// delay because it also owns the answer this replaces.
struct StatisticsProgressSummary: View {
    @Environment(AppLocalization.self) private var localization
    let progress: MileageStatisticsStore.Progress

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s8) {
            HStack(spacing: RailSpacing.s8) {
                ProgressView().controlSize(.small)
                Text(localization.text("ios.stats.calculating"))
                    .railText(.cardTitle)
                Spacer(minLength: 0)
            }
            Text(localization.text(progress.stage.localizationKey))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let completed = progress.completed, let total = progress.total, total > 0 {
                ProgressView(value: Double(min(completed, total)), total: Double(total))
                Text(countLabel(completed: completed, total: total))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if progress.interactionContinues {
                Text(localization.text("ios.stats.keepUsing"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .statisticsCard()
        .accessibilityElement(children: .combine)
    }

    private func countLabel(completed: Int, total: Int) -> String {
        localization.text(
            "ios.stats.matchedOf",
            params: ["done": .number(Double(completed)), "total": .number(Double(total))])
    }
}

extension Color {
    static var statsCaption: Color { RailPalette.detail }
    static var statsSecondaryBlue: Color { RailPalette.accent.opacity(0.62) }
}

/// Compact report sections share a neutral paper surface. Only the ticket uses printed stock.
struct StatisticsPanel<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background {
                let shape = RoundedRectangle(cornerRadius: RailRadius.card, style: .continuous)
                shape.fill(RailPalette.panel)
                shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.32 : 0.08))
            }
    }
}

struct StatisticsTrack: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fraction: Double
    var color: Color = RailPalette.accent

    var body: some View {
        Capsule().fill(.secondary.opacity(0.16))
            .overlay(alignment: .leading) {
                let progress = fraction.isFinite ? min(1, max(0, fraction)) : 0
                Capsule().fill(color)
                    .animation(reduceMotion ? nil : RailMotion.chart) {
                        $0.scaleEffect(x: progress, y: 1, anchor: .leading)
                    }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
    }
}

struct StatisticsColumnChart: View {
    struct Column: Identifiable, Equatable {
        let id: Int
        let label: String
        let name: String
        let count: Int
        let spoken: String
    }

    @Environment(AppLocalization.self) private var localization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Int?
    let columns: [Column]
    #if targetEnvironment(macCatalyst)
    private let minimumColumnWidth: CGFloat = 24
    #else
    private let minimumColumnWidth = RailSize.touch
    #endif
    private let height: CGFloat = 112

    var body: some View {
        if let best = columns.max(by: { $0.count < $1.count }), best.count > 0 {
            let selected = columns.first { $0.id == selection }
            let focused = selected ?? best
            let headline = selected?.count ?? columns.reduce(0) { $0 + $1.count }
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(headline.formatted())
                        .statisticsNumber(headline.formatted(), value: Double(headline))
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                    Text(localization.text(headline == 1 ? "ios.stats.singleJourney" : "ios.stats.metric.count").lowercased())
                        .font(.subheadline).foregroundStyle(Color.statsCaption)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(selected == nil ? "\(best.name) · \(best.count.formatted())" : focused.name).font(.headline)
                        if focused.count == best.count {
                            Text(localization.text("ios.stats.peak"))
                                .font(.caption.weight(.medium)).foregroundStyle(Color.statsCaption)
                        } else {
                            Text("\(best.name) · \(best.count.formatted())")
                                .font(.caption).foregroundStyle(Color.statsCaption)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                ScrollView(.horizontal) {
                    plot(best: best, focused: focused)
                        .containerRelativeFrame(.horizontal) { width, _ in
                            max(width, CGFloat(columns.count) * minimumColumnWidth)
                        }
                        .padding(.bottom, RailSpacing.s4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .contentMargins(.bottom, 0, for: .scrollContent)
            }
            .onChange(of: columns) { selection = nil }
        }
    }

    private func plot(best: Column, focused: Column) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(columns) { column in
                let active = column.id == focused.id
                let ratio = CGFloat(column.count) / CGFloat(best.count)
                Button {
                    RailTrace.mark("Button")
                    selection = selection == column.id ? nil : column.id
                } label: {
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill((active ? RailPalette.accent : Color.statsSecondaryBlue).gradient)
                            .opacity(column.count == 0 ? 0 : active ? 1 : 0.92)
                            .frame(maxWidth: 30)
                            .frame(height: height)
                            .animation(reduceMotion ? nil : RailMotion.chart) {
                                $0.scaleEffect(x: 1, y: max(2 / height, ratio), anchor: .bottom)
                            }
                            .animation(RailMotion.replace, value: active)
                            .overlay(alignment: .top) {
                                if column.count > 0 {
                                    Text(column.count.formatted())
                                        .statisticsNumber(column.count.formatted(), value: Double(column.count))
                                        .font(.caption2.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(active ? Color.primary : .statsCaption)
                                        .lineLimit(1).minimumScaleFactor(0.75)
                                        .animation(reduceMotion ? nil : RailMotion.chart) {
                                            $0.offset(y: height - max(2, height * ratio) - 17)
                                        }
                                }
                            }
                            .padding(.horizontal, 3)
                            .frame(maxWidth: .infinity, minHeight: height + 20, alignment: .bottom)
                        Text(column.label)
                            .font(.caption.weight(active ? .bold : .regular))
                            .contentTransition(reduceMotion ? .opacity : .interpolate)
                            .railAnimation(RailMotion.selection, value: active, reduceMotion: reduceMotion)
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
                            .foregroundStyle(active ? Color.primary : .statsCaption)
                    }
                    .frame(minWidth: minimumColumnWidth, maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                .accessibilityLabel(Text(column.name))
                .accessibilityValue(Text(column.spoken))
                .accessibilityAddTraits(active ? [.isSelected] : [])
                .accessibilityIdentifier("statisticsRhythmColumn-\(column.id)")
            }
        }
        .background(alignment: .top) {
            VStack(spacing: 0) {
                Divider()
                Spacer()
                Divider()
                Spacer()
                Divider()
            }
            .frame(height: height).padding(.top, 20)
        }
    }
}

struct StatisticsRankedList: View {
    @Environment(AppLocalization.self) private var localization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    let rows: [PassportStatistics.Tally]
    let byDistance: Bool
    let showDistance: Bool
    let label: (PassportStatistics.Tally) -> String
    private let limit = 8

    var body: some View {
        let ordered = byDistance ? rows.sorted { a, b in
            if a.km != b.km { return a.km > b.km }
            if a.count != b.count { return a.count > b.count }
            return StatisticsFormat.linesPrecede(a.id, b.id)
        } : rows
        let peak = ordered.first.map(magnitude) ?? 0
        LazyVStack(spacing: 16) {
            ForEach(Array(ordered.prefix(expanded ? ordered.count : limit).enumerated()), id: \.element.id) { index, row in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(String(format: "%02d", index + 1))
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .monospacedDigit().foregroundStyle(index == 0 ? RailPalette.accent : .statsCaption)
                    VStack(spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(label(row)).font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            let count = StatisticsFormat.rideCount(row.count, localization: localization)
                            let km = "\(StatisticsFormat.km(row.km)) km"
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(byDistance ? km : count).font(.subheadline.weight(.semibold))
                                    .statisticsNumber(byDistance ? km : count, value: magnitude(row))
                                if showDistance {
                                    Text(byDistance ? count : km).font(.caption).foregroundStyle(Color.statsCaption)
                                        .statisticsNumber(byDistance ? count : km,
                                                          value: byDistance ? Double(row.count) : row.km)
                                }
                            }
                            .monospacedDigit().fixedSize()
                        }
                        StatisticsTrack(fraction: peak > 0 ? magnitude(row) / peak : 0,
                                        color: index == 0 ? RailPalette.accent : .statsSecondaryBlue)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        if rows.count > limit {
            Button {
                RailTrace.mark("Button")
                withAnimation(RailMotion.animation(RailMotion.enter, reduceMotion: reduceMotion)) {
                    expanded.toggle()
                }
            } label: {
                Label(expanded ? localization.text("ios.stats.showLess") :
                        localization.text("ios.stats.showMore", params: ["n": .number(Double(rows.count - limit))]),
                      systemImage: expanded ? "chevron.up" : "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: RailSize.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
            .accessibilityIdentifier("statisticsExpandRanking")
        }
    }

    private func magnitude(_ row: PassportStatistics.Tally) -> Double {
        byDistance ? row.km : Double(row.count)
    }
}
