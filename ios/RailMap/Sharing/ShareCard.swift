import RailCore
import RailPresentation
import SwiftUI

// MARK: - shape and look

/// Minimum card dimensions. Long journey exports grow vertically and scale to fit.
enum ShareCardAspect: String, CaseIterable, Identifiable {
    case story, portrait, square
    var id: String { rawValue }

    var size: CGSize {
        switch self {
        case .story: CGSize(width: 360, height: 640)
        case .portrait: CGSize(width: 360, height: 450)
        case .square: CGSize(width: 360, height: 360)
        }
    }

    var localizationKey: String { "ios.share.aspect." + rawValue }

    /// How tall the route map is on this shape.
    var mapHeight: CGFloat {
        switch self {
        case .story: 210
        case .portrait: 130
        case .square: 96
        }
    }

    static let exportScale: CGFloat = 3
}

enum ShareStopsMode: String, CaseIterable, Identifiable {
    case endpoints, key, all
    var id: String { rawValue }
    var localizationKey: String { "ios.share.stops." + rawValue }
}

// MARK: - content

/// Everything a card prints, already formatted. Built once per scope and
/// option change by ``ShareCardBuilder``; the view only lays it out.
struct ShareCardContent: Equatable {
    struct Fact: Identifiable, Equatable {
        let id: String
        let value: String
        let label: String
    }

    struct Row: Identifiable, Equatable {
        let id: String
        let leading: String
        let title: String
        let trailing: String?
        let emphasised: Bool
        var station: Station?
    }

    struct Station: Equatable {
        let evidence: StopCallEvidence
        let overnight: Bool
        let segments: [Color]
        let captions: [TripTimelineStyle.Line]
        let ridden: Bool

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.evidence == rhs.evidence && lhs.overnight == rhs.overnight
                && lhs.segments == rhs.segments && lhs.ridden == rhs.ridden
                && lhs.captions.elementsEqual(rhs.captions) { $0.name == $1.name && $0.color == $1.color }
        }

        var height: CGFloat { 36 + 15 * CGFloat(captions.count) }
    }

    struct Bar: Identifiable, Equatable {
        let id: String
        let label: String
        let value: String
        let fraction: Double
    }

    enum Body: Equatable {
        case journey(origin: String, departure: String?, destination: String, arrival: String?)
        case list
        case statistics(hero: String, heroUnit: String, heroCaption: String,
                        months: [Bar], busiestMonth: String?, operators: [Bar])
    }

    var accentHex: String?
    var eyebrow: String
    var title: String
    var subtitle: String?
    var body: Body
    var facts: [Fact]
    var rows: [Row]
    var rowsHeading: String?
    /// Every line the card stands for, for VoiceOver and the share text.
    var spokenText: String

    var isJourney: Bool {
        if case .journey = body { return true }
        return false
    }

    func timelineColumns(square: Bool) -> [ArraySlice<Row>] {
        guard square, !rows.isEmpty else { return [rows[...]] }
        let height = rows.reduce(CGFloat.zero) { $0 + ($1.station?.height ?? 0) }
        // Balance the width of the timeline against its height. A single
        // column still gets the full width for most short journeys.
        let count = max(1, Int((height / 360).squareRoot().rounded()))
        let length = (rows.count + count - 1) / count
        return stride(from: 0, to: rows.count, by: length).map {
            rows[$0..<min($0 + length, rows.count)]
        }
    }

    // Portrait and story allow a scrolling timeline. Square always exports
    // a 1:1 image, with the same rows arranged in reading-order columns.
    func canvas(_ aspect: ShareCardAspect, showsMap: Bool) -> CGSize {
        guard isJourney, aspect != .square else { return aspect.size }
        let stationHeight = rows.reduce(CGFloat.zero) { $0 + ($1.station?.height ?? 0) }
        let mapHeight = showsMap ? aspect.mapHeight + 12 : 0
        return CGSize(width: aspect.size.width,
                      height: max(aspect.size.height, 176 + mapHeight + stationHeight))
    }
}

// MARK: - the card

/// The one share renderer. Preview and export draw this same view, so they
/// cannot disagree. Text uses fixed sizes: it is a picture, not reading UI.
struct ShareCardView: View {
    let content: ShareCardContent
    let aspect: ShareCardAspect
    let mapImage: UIImage?
    let footer: String
    let showsMap: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color {
        content.accentHex.flatMap { UIColor(railHex: $0) }.map(Color.init) ?? Color(.railDefaultTrip)
    }
    private var paper: Color { colorScheme == .dark ? Color(white: 0.09) : .white }
    private var ink: Color { colorScheme == .dark ? .white : Color(red: 0.08, green: 0.1, blue: 0.13) }
    private var muted: Color { ink.opacity(0.58) }
    private var well: Color { ink.opacity(colorScheme == .dark ? 0.09 : 0.05) }

    var body: some View {
        if content.isJourney {
            journeyCard
        } else {
            standardCard
        }
    }

    private var journeyCard: some View {
        let size = content.canvas(aspect, showsMap: showsMap)
        let columns = content.timelineColumns(square: aspect == .square)
        let height = columns.map { rows in
            rows.reduce(CGFloat.zero) { $0 + ($1.station?.height ?? 0) }
        }.max() ?? 0
        // Keep each row at its natural height, then uniformly scale the
        // complete timeline and footer into the requested square.
        let side = max(size.width, CGFloat(columns.count) * 360,
                       164 + (showsMap ? aspect.mapHeight + 12 : 0) + height)
        let layout = aspect == .square ? CGSize(width: side, height: side) : size
        return VStack(alignment: .leading, spacing: 0) {
            accent.frame(height: 6)
            // Recover at least 12 pt across the three gaps for a two-stop square.
            // Longer timelines still grow by the full height of each station.
            VStack(alignment: .leading, spacing: aspect == .square ? 8 : 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(content.eyebrow).foregroundStyle(accent)
                        Spacer(minLength: 6)
                        if let date = content.subtitle { Text(date).foregroundStyle(muted) }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    Text(content.title)
                        .font(.system(size: 23, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.55)
                }
                if showsMap {
                    map.frame(height: aspect.mapHeight)
                }
                HStack(alignment: .top, spacing: 16) {
                    ForEach(columns.indices, id: \.self) { index in
                        VStack(spacing: 0) {
                            ForEach(columns[index]) { row in
                                if let station = row.station { stationRow(row, station) }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    ForEach(content.facts) { fact in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.value).font(.system(size: 16, weight: .bold)).monospacedDigit()
                            Text(fact.label).font(.system(size: 10, weight: .medium)).foregroundStyle(muted)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 10)
                .overlay(alignment: .top) { Rectangle().fill(ink.opacity(0.13)).frame(height: 1) }
            }
            .padding(.horizontal, 22).padding(.vertical, 14)
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        .scaleEffect(size.width / layout.width)
        .frame(width: size.width, height: size.height)
        .background(paper)
        .foregroundStyle(ink)
    }

    private func stationRow(_ row: ShareCardContent.Row, _ station: ShareCardContent.Station) -> some View {
        HStack(alignment: .top, spacing: 9) {
            TripTimelineRail(evidence: station.evidence, terminal: row.emphasised, overnight: station.overnight,
                             markerColor: station.segments.first ?? accent, segments: station.segments,
                             ridden: station.ridden)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.title)
                    .font(.system(size: row.emphasised ? 16 : 14, weight: row.emphasised ? .bold : .semibold))
                    .foregroundStyle(station.evidence == .stop ? ink : muted)
                    .frame(height: 18)
                ForEach(station.captions.indices, id: \.self) { index in
                    let line = station.captions[index]
                    HStack(spacing: 5) {
                        Rectangle().fill(line.color).frame(width: 15, height: 3)
                        Text(line.name).font(.system(size: 11, weight: .medium)).foregroundStyle(muted)
                    }.frame(height: 15)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.55)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 1) {
                if !row.leading.isEmpty {
                    Text(row.leading).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .frame(height: 18)
                }
                if let platform = row.trailing {
                    Text(platform).font(.system(size: 10, weight: .medium)).foregroundStyle(muted)
                }
            }.lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(height: station.height, alignment: .top)
    }

    private var standardCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            accent.frame(height: 8)
            VStack(alignment: .leading, spacing: aspect == .square ? 10 : 14) {
                header
                hero
                if !content.facts.isEmpty { factsRow }
                if showsMap { map }
                // The flexible part: whatever room is left, filled with as
                // much detail as fits whole — never a row cut at the edge.
                Group {
                    if case .statistics(_, _, _, let months, let busiest, let operators) = content.body {
                        ViewThatFits(in: .vertical) {
                            statisticsDetail(months: months, busiest: busiest, operators: operators)
                            statisticsDetail(months: months, busiest: busiest, operators: [])
                            Color.clear.frame(height: 0)
                        }
                    } else if !content.rows.isEmpty {
                        ViewThatFits(in: .vertical) {
                            rowsList(limit: 14)
                            rowsList(limit: 10)
                            rowsList(limit: 7)
                            rowsList(limit: 5)
                            rowsList(limit: 3)
                            rowsList(limit: 1)
                            Color.clear.frame(height: 0)
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                footerRow
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 16)
        }
        .frame(width: aspect.size.width, height: aspect.size.height, alignment: .topLeading)
        .background(paper)
        .foregroundStyle(ink)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(content.eyebrow.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(accent)
                .lineLimit(1)
            Text(content.title)
                .font(.system(size: aspect == .square ? 22 : 26, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let subtitle = content.subtitle {
                Text(subtitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    @ViewBuilder private var hero: some View {
        switch content.body {
        case .journey: EmptyView()
        case let .statistics(hero, unit, caption, _, _, _):
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(hero)
                        .font(.system(size: aspect == .square ? 44 : 54, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(unit)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(muted)
                }
                Text(caption)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(muted)
            }
        case .list:
            EmptyView()
        }
    }

    private var factsRow: some View {
        // Three across, or a 2 × 2 grid for four.
        let count = content.facts.count == 4 ? 2 : max(1, min(content.facts.count, 3))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: count)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(content.facts) { fact in
                VStack(alignment: .leading, spacing: 2) {
                    Text(fact.value)
                        .font(.system(size: 19, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(fact.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private var map: some View {
        ZStack {
            well
            if let mapImage {
                Image(uiImage: mapImage)
                    .resizable()
                    // A multi-column square is wider than the map snapshot.
                    // Keep both endpoints rather than cropping its top and bottom.
                    .aspectRatio(contentMode: aspect == .square ? .fit : .fill)
            } else {
                Image(systemName: "map")
                    .font(.system(size: 24))
                    .foregroundStyle(muted)
            }
        }
        .frame(height: aspect.mapHeight)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private func statisticsDetail(months: [ShareCardContent.Bar], busiest: String?,
                                  operators: [ShareCardContent.Bar]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
        if !months.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(content.rowsHeading ?? "")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(muted)
                    Spacer()
                    if let busiest {
                        Text(busiest)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                }
                // One hue; height is the only encoding, and the month is
                // printed under every bar. No legend needed.
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(months) { month in
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(month.fraction > 0 ? accent : well)
                                .frame(height: max(3, 54 * month.fraction))
                            Text(month.label)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(muted)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 70, alignment: .bottom)
            }
        }
        if !operators.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(operators) { bar in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(bar.label).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Spacer()
                            Text(bar.value).font(.system(size: 13, weight: .semibold))
                                .monospacedDigit().foregroundStyle(muted)
                        }
                        GeometryReader { proxy in
                            Capsule().fill(well)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(accent)
                                        .frame(width: proxy.size.width * min(max(bar.fraction, 0), 1))
                                }
                        }
                        .frame(height: 5)
                    }
                }
            }
        }
        }
    }

    private func rowsList(limit: Int) -> some View {
        let shown = Array(content.rows.prefix(limit))
        let more = content.rows.count - shown.count
        return VStack(alignment: .leading, spacing: 6) {
            if let heading = content.rowsHeading, !isStatistics {
                Text(heading)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(muted)
            }
            ForEach(shown) { row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(row.leading)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(row.emphasised ? accent : muted)
                        .frame(width: 58, alignment: .leading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(row.title)
                        .font(.system(size: 13, weight: row.emphasised ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    if let trailing = row.trailing {
                        Text(trailing)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(muted)
                            .lineLimit(1)
                    }
                }
            }
            if more > 0 {
                Text("+\(more)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(muted)
            }
        }
    }

    private var isStatistics: Bool {
        if case .statistics = content.body { return true }
        return false
    }

    private var footerRow: some View {
        HStack {
            Image(systemName: "tram.fill").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent)
            Text("Japan Train Map").font(.system(size: 11, weight: .semibold))
            Spacer()
            Text(footer).font(.system(size: 11, weight: .medium)).foregroundStyle(muted)
                .lineLimit(1)
        }
    }
}
