import RailCore
import RailPresentation
import SwiftUI

/// The journey detail and its exported image use the same marker and rail.
struct TripTimelineRail: View {
    let evidence: StopCallEvidence
    let terminal: Bool
    let overnight: Bool
    let markerColor: Color
    let segments: [Color]
    let ridden: Bool

    var body: some View {
        Color.clear
            .frame(width: 18)
            .overlay {
                if !segments.isEmpty {
                    connection(segments)
                        .opacity(ridden ? 1 : 0.2)
                }
            }
            .overlay(alignment: .top) {
                visitSymbol(evidence, terminal: terminal, overnight: overnight, color: markerColor)
                    .opacity(ridden ? 1 : 0.4)
                    .frame(width: 18, height: 18)
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func visitSymbol(_ evidence: StopCallEvidence, terminal: Bool, overnight: Bool, color: Color) -> some View {
        if overnight {
            Image(systemName: "moon.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.yellow)
                .frame(width: 17, height: 17)
                .background(Color(red: 0.11, green: 0.15, blue: 0.36), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white, lineWidth: 1))
        } else if evidence == .onRouteUnknown {
            Circle().fill(color).frame(width: 6, height: 6)
        } else if evidence == .recordedPass {
            Rectangle().fill(Color(white: 0.12))
                .overlay(Rectangle().strokeBorder(.white, lineWidth: 1))
                .frame(width: 8, height: 8)
                .rotationEffect(.degrees(45))
        } else {
            Circle().fill(.white)
                .overlay(Circle().strokeBorder(Color(white: 0.12), lineWidth: 1.6))
                .overlay {
                    if terminal { Circle().fill(Color(white: 0.12)).frame(width: 5, height: 5) }
                }
                .frame(width: terminal ? 15 : 12, height: terminal ? 15 : 12)
        }
    }

    /// Equal portions between marker centres. A visible junction is
    /// already an interval boundary, so its colour changes at the marker.
    private func connection(_ segments: [Color]) -> some View {
        let colors = segments.reduce(into: [Color]()) { result, color in
            if result.last != color { result.append(color) }
        }
        return VStack(spacing: 0) {
            ForEach(colors.indices, id: \.self) { index in
                Rectangle().fill(colors[index]).frame(maxHeight: .infinity)
            }
        }
        .frame(width: 3)
        .offset(y: 9)
        .accessibilityHidden(true)
    }
}

struct TripTimelineStyle: Sendable {
    typealias Line = (name: String, color: Color)
    let train: Train
    let region: String
    let badges: RouteBadgeIndex?
    let dark: Bool

    func intervals(_ sequence: RiddenLineSequence, visits: [TripTimelineVisit]) -> [[Line]] {
        let solvedIDs = Set(sequence.resolvedLineIDs).union(visits.compactMap { $0.outgoing?.lineID })
        // Expansion can add hundreds of consecutive visits on one line.
        // Resolve each unique line once for this language, palette and render.
        var styles: [RiddenLineSequence.Line: [(name: String, color: Color)]] = [:]
        return visits.dropLast().map { visit in
            if let line = visit.outgoing {
                if let cached = styles[line] { return cached }
                let resolved = timelineLines(([line], []), solvedIDs: solvedIDs)
                styles[line] = resolved
                return resolved
            }
            return timelineLines(sequence.stopInterval(visit.recordedIndex ?? -1), solvedIDs: solvedIDs)
        }
    }

    /// Each connecting straight line follows its run's railway palette, so a
    /// through service changes colour at its changeover station. A stop
    /// interval that runs through several lines (東横線 → みなとみらい線)
    /// displays each colour in travel order on a single stroke.
    private func timelineLines(
        _ runs: (runs: [RiddenLineSequence.Line], boundaries: [RiddenLineSequence.Boundary]),
        solvedIDs: Set<String>
    ) -> [(name: String, color: Color)] {
        return JourneyLineText.folded(runs, preserveOperatorChanges: true) {
            JourneyBranding.lineLabel($0, region: region, badges: badges)
        }.map { shown in
            let line = shown.line
            // A line id from a solved route is trusted; a recorded run's id
            // only when the package names it the same as the run.
            let trustedID = line.lineID.flatMap {
                solvedIDs.contains($0) || badges?.lineName(lineID: $0) == line.name ? $0 : nil
            }
            let colorHex = trustedID.flatMap { badges?.color(lineID: $0, dark: dark) }
                ?? line.operatorName.flatMap {
                    badges?.color(region: region, operatorName: $0, lineName: line.name, dark: dark)
                }
                ?? badges?.color(region: region, operatorName: nil, lineName: line.name, dark: dark)
            return (shown.name, colorHex.flatMap { Color(hex: $0) } ?? JourneyBranding.color(of: train))
        }
    }
}
