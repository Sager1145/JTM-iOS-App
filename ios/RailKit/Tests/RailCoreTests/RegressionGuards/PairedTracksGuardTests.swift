import Foundation
import Testing
@testable import RailCore

/// Regression guard: `japan-paired-tracks.json` is the reviewed list that lets a
/// source path hand over between a line and its paired track. It must stay
/// consistent with the `paired_alignment` rows the package declares, and a real
/// branch must never be listed as a paired track.
@Suite(.serialized)
struct RegressionGuardPairedTracks {
    private static func loadPackage() throws -> CompactPackage {
        let root = try PortFixtures.repositoryRoot()
        return try CompactPackage.load(
            contentsOf: root.appending(path: "app/public/rail/jp-2025.json"))
    }

    private static func rows(_ package: CompactPackage) -> [String: CompactPackage.Line] {
        Dictionary(package.lines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    @Test("The bundled catalog validates against jp-2025 without dropping an entry")
    func bundledValidates() throws {
        let package = try Self.loadPackage()
        let rows = Self.rows(package)
        let notPairs = Set(PairedTracks.Catalog.bundled.notPairs.map(\.lineID))
        for pair in PairedTracks.Catalog.bundled.pairs {
            let reason = PairedTracks.Catalog.rejection(of: pair, rows: rows, notPairs: notPairs)
            #expect(reason == nil, "\(pair.pairedLineID) is not backed by jp-2025: \(reason ?? "")")
        }
        let validated = PairedTracks.Catalog.bundled.validated(against: package)
        #expect(validated.pairs.count == PairedTracks.Catalog.bundled.pairs.count)
    }

    @Test("Every paired_alignment row in the package has a catalog entry")
    func everyPairedRowIsCatalogued() throws {
        let package = try Self.loadPackage()
        let paired = package.lines.filter { $0.alignmentRole == "paired_alignment" }
        #expect(!paired.isEmpty)
        for row in paired {
            #expect(PairedTracks.Catalog.bundled.pair(forRow: row.id) != nil,
                "\(row.id) (paired track of \(row.alignmentOf ?? "?")) is declared paired_alignment in jp-2025 but has no entry in japan-paired-tracks.json. Add it to japan-paired-tracks.json with a source.")
        }
    }

    private static func injected(
        pairedID: String, parentID: String, rows: [String: CompactPackage.Line],
        up: String? = nil, down: String? = nil
    ) throws -> PairedTracks.Pair {
        let paired = try #require(rows[pairedID])
        let parent = try #require(rows[parentID])
        let first = try #require(paired.stations.first), last = try #require(paired.stations.last)
        return .init(pairedLineID: pairedID, parentLineID: parentID, line: parent.name,
            operator: parent.operator, from: .init(name: first.name, code: first.id),
            to: .init(name: last.name, code: last.id), upTrack: up, downTrack: down, sharedTrack: nil,
            pairStatus: .confirmed, directionStatus: .confirmed, sources: [], note: nil)
    }

    @Test("Injected 函館線-2 and 上越線-2 entries are rejected")
    func branchesAreRejected() throws {
        let package = try Self.loadPackage()
        let rows = Self.rows(package)
        let branches = [("jp-北海道旅客鉄道-函館線-2", "jp-北海道旅客鉄道-函館線"),
                        ("jp-東日本旅客鉄道-上越線-2", "jp-東日本旅客鉄道-上越線")]
        for (branchID, parentID) in branches {
            let pair = try Self.injected(pairedID: branchID, parentID: parentID, rows: rows)
            let injectedCatalog = PairedTracks.Catalog(pairs: [pair], notPairs: [])
            #expect(injectedCatalog.validated(against: package).pairs.isEmpty,
                "\(branchID) is a real branch and must not validate as a paired track")
            let listed = PairedTracks.Catalog(pairs: [pair], notPairs: PairedTracks.Catalog.bundled.notPairs)
            #expect(listed.validated(against: package).pairs.isEmpty)
            #expect(PairedTracks.Catalog.bundled.notPairs.contains { $0.lineID == branchID },
                "\(branchID) should be listed under notPairs in japan-paired-tracks.json")
        }
    }

    @Test("An entry whose direction disagrees with the package is rejected")
    func disagreeingDirectionIsRejected() throws {
        let package = try Self.loadPackage()
        let rows = Self.rows(package)
        let real = try #require(PairedTracks.Catalog.bundled.pair(forRow: "jp-九州旅客鉄道-日豊線-p1"))
        #expect(real.upTrack == real.pairedLineID, "package says 日豊線-p1 is up")
        let flipped = PairedTracks.Pair(
            pairedLineID: real.pairedLineID, parentLineID: real.parentLineID, line: real.line,
            operator: real.operator, from: real.from, to: real.to,
            upTrack: real.downTrack, downTrack: real.upTrack, sharedTrack: real.sharedTrack,
            pairStatus: real.pairStatus, directionStatus: real.directionStatus, sources: real.sources,
            note: real.note)
        let catalog = PairedTracks.Catalog(pairs: [flipped])
        #expect(catalog.validated(against: package).pairs.isEmpty)
        _ = rows
    }

    @Test("Validation depends on catalog content, never on a stale cache")
    func validationIsNotCached() throws {
        let package = try Self.loadPackage()
        let real = try #require(PairedTracks.Catalog.bundled.pair(forRow: "jp-九州旅客鉄道-日豊線-p1"))
        let good = PairedTracks.Catalog(pairs: [real])
        let flipped = PairedTracks.Pair(
            pairedLineID: real.pairedLineID, parentLineID: real.parentLineID, line: real.line,
            operator: real.operator, from: real.from, to: real.to,
            upTrack: real.downTrack, downTrack: real.upTrack, sharedTrack: real.sharedTrack,
            pairStatus: real.pairStatus, directionStatus: real.directionStatus, sources: real.sources,
            note: real.note)
        #expect(good.validated(against: package).pairs.count == 1)
        #expect(PairedTracks.Catalog(pairs: [flipped]).validated(against: package).pairs.isEmpty)
        #expect(good.validated(against: package).pairs.count == 1)
    }

    @Test("A paired row whose parent has extra stations needs the parent as sharedTrack")
    func extraStationsNeedSharedTrack() throws {
        let package = try Self.loadPackage()
        let real = try #require(PairedTracks.Catalog.bundled.pair(forRow: "jp-北海道旅客鉄道-函館線-p1"))
        #expect(real.sharedTrack == real.parentLineID)
        let unshared = PairedTracks.Pair(
            pairedLineID: real.pairedLineID, parentLineID: real.parentLineID, line: real.line,
            operator: real.operator, from: real.from, to: real.to, upTrack: real.upTrack,
            downTrack: real.downTrack, sharedTrack: nil, pairStatus: real.pairStatus,
            directionStatus: real.directionStatus, sources: real.sources, note: real.note)
        #expect(PairedTracks.Catalog(pairs: [unshared]).validated(against: package).pairs.isEmpty)
    }

    @Test("Confirmed catalog directions equal the direction the package derives")
    func directionsMatchPackage() throws {
        let package = try Self.loadPackage()
        let rows = Self.rows(package)
        for pair in PairedTracks.Catalog.bundled.pairs where pair.directionStatus == .confirmed {
            let paired = try #require(rows[pair.pairedLineID])
            let parent = try #require(rows[pair.parentLineID])
            func opposite(_ d: PairedTracks.Direction) -> PairedTracks.Direction { d == .up ? .down : .up }
            var onPaired = paired.alignmentDirection.flatMap(PairedTracks.Direction.init(rawValue:))
            if onPaired == nil, let stated = parent.alignmentPairs.first(where: { $0.with == pair.pairedLineID })?
                .direction, let d = PairedTracks.Direction(rawValue: stated) { onPaired = opposite(d) }
            let direction = try #require(onPaired,
                "\(pair.pairedLineID) is directionStatus confirmed but the package states no direction")
            let catalog = PairedTracks.Catalog(pairs: [pair])
            #expect(catalog.track(for: direction, pair: pair) == pair.pairedLineID,
                "\(pair.pairedLineID): package says the paired row is \(direction.rawValue), catalog disagrees")
            #expect(catalog.track(for: opposite(direction), pair: pair) != pair.pairedLineID)
            // The parent's own allowed direction, from RailwayDirection, must name the other track.
            let ids = parent.stations.map(\.id)
            if let a = ids.firstIndex(of: pair.from.code), let b = ids.firstIndex(of: pair.to.code),
               let order = parent.stationOrderDirection.flatMap(PairedTracks.Direction.init(rawValue:)) {
                let allowed = RailwayDirection.allowedDirections(for: parent, intervalIndex: min(a, b))
                if allowed.count == 1 {
                    let parentDirection = allowed[0] == 1 ? order : opposite(order)
                    #expect(parentDirection == opposite(direction),
                        "\(pair.pairedLineID): RailwayDirection gives the parent \(parentDirection.rawValue) but the paired row is \(direction.rawValue)")
                }
            }
        }
    }

    @Test("notPairs rows declare no alignmentOf")
    func notPairsHaveNoAlignment() throws {
        let rows = Self.rows(try Self.loadPackage())
        for entry in PairedTracks.Catalog.bundled.notPairs {
            let row = try #require(rows[entry.lineID], "\(entry.lineID) is not a package row")
            #expect(row.alignmentOf == nil, "\(entry.lineID) declares alignmentOf but is listed in notPairs")
        }
    }

    // MARK: T8 — real branches near a pair behave the same with and without the catalog
}
