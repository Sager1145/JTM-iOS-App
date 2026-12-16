import Foundation
import RailCore
import Testing
@testable import RailMap

/// `UserTripTileStore`: the append-only framed persistence for compiled
/// trip outcomes (format v1, `JUTP1\0\0\0` header). All stores live in
/// per-test temporary directories.
struct UserTripTileStoreTests {

    // MARK: - Helpers

    private func sampleTrip(id: Int32, rgb: UInt32) -> CompiledTrip {
        CompiledTrip(
            id: id, kind: 0, rgb: rgb,
            bounds: CompiledBounds(minX: 0, minY: 0, maxX: 100, maxY: 100),
            refs: [
                CompiledRef(sec: 7, startCm: 0, endCm: 1000, n02Line: 3, startStation: 1, endStation: -1),
                CompiledRef(sec: 7, startCm: 1000, endCm: 2000, n02Line: 3, startStation: -1, endStation: 2),
            ],
            stops: [
                CompiledStop(station: 1, role: 0, legInRef: -1, legOutRef: 0,
                             fallbackQx: Int32.min, fallbackQy: 0),
                CompiledStop(station: 2, role: 1, legInRef: 1, legOutRef: -1,
                             fallbackQx: 800, fallbackQy: 1600),
            ],
            passes: [
                CompiledPass(station: 9, sec: 7, cm: 500, n02Line: 3, fallbackQx: 10, fallbackQy: 20),
            ],
            gaps: [
                CompiledGap(ax: 1, ay: 2, bx: 3, by: 4),
            ])
    }

    private func tempRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "user-trip-tile-store-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func fileSize(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.intValue ?? 0
    }

    // MARK: - Round trip

    @Test func appendThreeTripsReloadPreservesPayloadsAndSeqs() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let trips = [sampleTrip(id: 1, rgb: 0xAA0001), sampleTrip(id: 2, rgb: 0xAA0002), sampleTrip(id: 3, rgb: 0xAA0003)]

        let store = UserTripTileStore(url: url)
        var seqs: [UInt64] = []
        for (index, trip) in trips.enumerated() {
            let record = try store.append(
                kind: .trip, trainID: "train-\(index + 1)",
                fingerprint: "fp-\(index + 1)", country: "jp", trip: trip)
            seqs.append(record.seq)
        }
        #expect(seqs[0] < seqs[1] && seqs[1] < seqs[2])

        let reloaded = UserTripTileStore(url: url)
        let index = try reloaded.load()
        #expect(index.count == 3)
        for (offset, trip) in trips.enumerated() {
            let record = index["train-\(offset + 1)"]
            #expect(record?.trip == trip)
            #expect(record?.fingerprint == "fp-\(offset + 1)")
            #expect(record?.country == "jp")
            #expect(record?.kind == .trip)
            #expect(record?.seq == seqs[offset])
        }
        #expect(reloaded.liveRecords().map(\.seq) == seqs.sorted())
    }

    // MARK: - Supersede / tombstone

    @Test func supersedeLatestWinsAndTombstoneRemoves() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)

        _ = try store.append(kind: .trip, trainID: "t1", fingerprint: "old", country: "jp",
                             trip: sampleTrip(id: 1, rgb: 0x111111))
        let latest = try store.append(kind: .trip, trainID: "t1", fingerprint: "new", country: "jp",
                                      trip: sampleTrip(id: 2, rgb: 0x222222))
        #expect(store.record(for: "t1")?.fingerprint == "new")
        #expect(store.record(for: "t1")?.trip?.rgb == 0x222222)
        #expect(store.record(for: "t1")?.seq == latest.seq)

        _ = try store.append(kind: .tombstone, trainID: "t1", fingerprint: "new", country: "jp")
        #expect(store.record(for: "t1") == nil)
        #expect(store.liveRecords().isEmpty)

        let reloaded = UserTripTileStore(url: url)
        #expect(try reloaded.load().isEmpty)
    }

    // MARK: - Explicit tombstone-on-delete API

    @Test func readersSeeCommittedBatchDuringWriteAndAfterReset() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)
        let trip = sampleTrip(id: 1, rgb: 0x123456)
        let first = try store.append(kind: .trip, trainID: "t", fingerprint: "v1", country: "jp", trip: trip)
        let entry = UserTripTileStore.BatchEntry(kind: .trip, trainID: "t", fingerprint: "v2",
                                                 country: "jp", trip: trip, reason: nil)
        // The writer holds the file lock when it checks that the batch is current.
        var prior: UserTripTileStore.Record?
        _ = try store.appendBatch([entry]) {
            prior = store.record(for: "t")
            return true
        }
        #expect(prior == first)
        #expect(store.record(for: "t")?.fingerprint == "v2")
        try store.removeAll()
        #expect(store.snapshot().isEmpty)
        _ = try store.appendBatch([entry])
        #expect(try UserTripTileStore(url: url).load() == store.snapshot())
    }

    @Test func overlappingMapAndStatsWritesShareOneFrame() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)
        var entry = UserTripTileStore.BatchEntry(kind: .trip, trainID: "t", fingerprint: "v1",
            country: "jp", trip: sampleTrip(id: 1, rgb: 0x123456), reason: nil)
        let initial = try store.appendBatch([entry], skipUnchanged: true)
        let size = try fileSize(url)
        #expect(try store.appendBatch([entry], skipUnchanged: true).isEmpty)
        #expect(try fileSize(url) == size)
        #expect(store.record(for: "t") == initial.first)
        entry.trip = sampleTrip(id: 1, rgb: 0xABCDEF)
        #expect(try store.appendBatch([entry], skipUnchanged: true).count == 1)
        #expect(try store.appendBatch([entry]).count == 1)
        #expect(try UserTripTileStore(url: url).load() == store.snapshot())
    }

    @Test func supersededWritesNeverChangeTheLog() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)
        let trip = sampleTrip(id: 1, rgb: 0x123456)
        let first = try store.append(kind: .trip, trainID: "t", fingerprint: "new", country: "jp", trip: trip)
        let stale = UserTripTileStore.BatchEntry(kind: .trip, trainID: "t", fingerprint: "old",
                                                 country: "jp", trip: trip, reason: nil)
        #expect(try store.appendTombstone(trainID: "t", ifDeleted: { false }) == nil)
        #expect(store.record(for: "t") == first)
        _ = try store.appendTombstone(trainID: "t")
        let size = try fileSize(url)
        #expect(try store.appendBatch([stale], ifCurrent: { false }).isEmpty)
        #expect(try fileSize(url) == size)
        #expect(try UserTripTileStore(url: url).load().isEmpty)
    }

    @Test func appendTombstoneRemovesLiveRecordAndPersists() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)
        _ = try store.append(kind: .trip, trainID: "t1", fingerprint: "fp-t1", country: "jp",
                             trip: sampleTrip(id: 1, rgb: 0x111111))
        _ = try store.append(kind: .trip, trainID: "t2", fingerprint: "fp-t2", country: "tw",
                             trip: sampleTrip(id: 2, rgb: 0x222222))

        let tombstone = try store.appendTombstone(trainID: "t1")
        #expect(tombstone?.kind == .tombstone)
        #expect(tombstone?.trainID == "t1")
        // The tombstone carries the live record's own identity fields.
        #expect(tombstone?.fingerprint == "fp-t1")
        #expect(tombstone?.country == "jp")
        #expect(tombstone?.trip == nil)
        #expect(store.record(for: "t1") == nil)
        #expect(store.record(for: "t2")?.fingerprint == "fp-t2")

        let reloaded = UserTripTileStore(url: url)
        #expect(try reloaded.load().mapValues(\.fingerprint) == ["t2": "fp-t2"])
    }

    @Test func appendTombstoneWithoutLiveRecordIsNoOp() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)
        _ = try store.append(kind: .trip, trainID: "t1", fingerprint: "fp-t1", country: "jp",
                             trip: sampleTrip(id: 1, rgb: 0x111111))
        let sizeBefore = try fileSize(url)

        // Never persisted: no frame appended, no seq consumed.
        #expect(try store.appendTombstone(trainID: "unknown") == nil)
        #expect(try fileSize(url) == sizeBefore)

        let tombstone = try store.appendTombstone(trainID: "t1")
        #expect(tombstone != nil)
        let sizeAfterTombstone = try fileSize(url)
        #expect(sizeAfterTombstone > sizeBefore)

        // Already tombstoned: a repeat delete is likewise a no-op.
        #expect(try store.appendTombstone(trainID: "t1") == nil)
        #expect(try fileSize(url) == sizeAfterTombstone)
    }

    @Test func appendTombstoneBeforeLoadScansAndReappendRevives() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let writer = UserTripTileStore(url: url)
        _ = try writer.append(kind: .trip, trainID: "t1", fingerprint: "fp-old", country: "jp",
                              trip: sampleTrip(id: 1, rgb: 1))

        // A fresh instance that never loaded still finds the live record.
        let fresh = UserTripTileStore(url: url)
        #expect(try fresh.appendTombstone(trainID: "t1")?.kind == .tombstone)

        // Re-adding the same trainID after a tombstone makes it live again.
        _ = try fresh.append(kind: .trip, trainID: "t1", fingerprint: "fp-new", country: "jp",
                             trip: sampleTrip(id: 2, rgb: 2))
        let reloaded = UserTripTileStore(url: url)
        #expect(try reloaded.load()["t1"]?.fingerprint == "fp-new")
    }

    // MARK: - Torn tail

    @Test func truncatedSecondFrameLoadsFirstOnlyAndNextAppendRepairs() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)
        _ = try store.append(kind: .trip, trainID: "t1", fingerprint: "fp1", country: "jp",
                             trip: sampleTrip(id: 1, rgb: 1))
        _ = try store.append(kind: .trip, trainID: "t2", fingerprint: "fp2", country: "jp",
                             trip: sampleTrip(id: 2, rgb: 2))

        // Cut the file mid-second-frame.
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncateFile(atOffset: UInt64(try fileSize(url) - 5))
        try handle.close()

        let torn = UserTripTileStore(url: url)
        let index = try torn.load()
        #expect(index.count == 1)
        #expect(index["t1"] != nil)
        #expect(index["t2"] == nil)

        _ = try torn.append(kind: .trip, trainID: "t3", fingerprint: "fp3", country: "jp",
                            trip: sampleTrip(id: 3, rgb: 3))
        let repaired = UserTripTileStore(url: url)
        let clean = try repaired.load()
        #expect(clean.count == 2)
        #expect(clean["t1"] != nil)
        #expect(clean["t3"] != nil)
        #expect(clean["t2"] == nil)
    }

    @Test func garbageTailKeepsValidPrefixAndNextAppendRepairs() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)
        _ = try store.append(kind: .trip, trainID: "t1", fingerprint: "fp1", country: "jp",
                             trip: sampleTrip(id: 1, rgb: 1))
        _ = try store.append(kind: .trip, trainID: "t2", fingerprint: "fp2", country: "jp",
                             trip: sampleTrip(id: 2, rgb: 2))

        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("garbage-garbage".utf8))
        try handle.synchronize()
        try handle.close()

        let loaded = UserTripTileStore(url: url)
        let index = try loaded.load()
        #expect(index.count == 2)

        _ = try loaded.append(kind: .trip, trainID: "t3", fingerprint: "fp3", country: "jp",
                              trip: sampleTrip(id: 3, rgb: 3))
        let repaired = UserTripTileStore(url: url)
        #expect(try repaired.load().count == 3)
        #expect(repaired.record(for: "t3") != nil)
    }

    @Test func missingFileAndGarbageAfterHeaderLoadEmpty() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")

        // Missing file: empty index, no error.
        let missing = UserTripTileStore(url: url)
        #expect(try missing.load().isEmpty)

        // Garbage right after the magic header: zero valid records.
        var data = Data([0x4A, 0x55, 0x54, 0x50, 0x31, 0x00, 0x00, 0x00]) // JUTP1\0\0\0
        data.append(Data(repeating: 0xFF, count: 64))
        try data.write(to: url)
        let garbage = UserTripTileStore(url: url)
        #expect(try garbage.load().isEmpty)

        // Appending over the garbage starts a clean file.
        _ = try garbage.append(kind: .trip, trainID: "t1", fingerprint: "fp1", country: "jp",
                               trip: sampleTrip(id: 1, rgb: 1))
        let reloaded = UserTripTileStore(url: url)
        #expect(try reloaded.load()["t1"] != nil)
    }

    // MARK: - Diagnostics

    @Test func diagnosticRecordRoundTrips() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        let store = UserTripTileStore(url: url)
        _ = try store.append(kind: .diagnostic, trainID: "t9", fingerprint: "fp9", country: "tw",
                             reason: "unresolvedStation:XYZ")

        let reloaded = UserTripTileStore(url: url)
        let record = try reloaded.load()["t9"]
        #expect(record?.kind == .diagnostic)
        #expect(record?.reason == "unresolvedStation:XYZ")
        #expect(record?.trip == nil)
        #expect(record?.country == "tw")
    }

    // MARK: - Compaction

    @Test func compactionRewritesLiveRecordsAndShrinksFile() throws {
        let root = try tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "user-trips.tilepack")
        // 1-byte floor: the 4x-live rule alone decides.
        let store = UserTripTileStore(url: url, compactionThresholdBytes: 1)

        // One live train, superseded many times, plus a tombstoned one.
        for iteration in 0..<20 {
            _ = try store.append(kind: .trip, trainID: "live", fingerprint: "fp-\(iteration)",
                                 country: "jp", trip: sampleTrip(id: 1, rgb: UInt32(iteration)))
        }
        _ = try store.append(kind: .trip, trainID: "dead", fingerprint: "fp-dead", country: "jp",
                             trip: sampleTrip(id: 2, rgb: 99))
        _ = try store.append(kind: .tombstone, trainID: "dead", fingerprint: "fp-dead", country: "jp")

        let liveBefore = store.liveRecords()
        #expect(liveBefore.count == 1)
        #expect(store.record(for: "live")?.fingerprint == "fp-19")
        let sizeBefore = try fileSize(url)

        #expect(try store.compactIfNeeded() == true)
        #expect(store.liveRecords() == liveBefore)
        #expect(try fileSize(url) < sizeBefore)

        let reloaded = UserTripTileStore(url: url)
        #expect(try reloaded.load().values.sorted { $0.seq < $1.seq } == liveBefore)

        // Already compact: a second pass is a no-op.
        #expect(try store.compactIfNeeded() == false)
    }

    // MARK: - Fingerprint

    @Test func stableFingerprintIsDeterministicAndSensitive() {
        var train = Train(id: "trip", number: "1", origin: "Tokyo", destination: "Ueno",
                          stops: [Stop(name: "Tokyo", n02StationCode: "TKYO"),
                                  Stop(name: "Ueno", n02StationCode: "UENO")], region: "jp")
        let first = UserTripTileStore.stableFingerprint(train: train, routeDigest: "route")
        #expect(first == UserTripTileStore.stableFingerprint(train: train, routeDigest: "route"))
        #expect(first.count == 64)
        #expect(first != UserTripTileStore.stableFingerprint(train: train, routeDigest: "rerouted"))
        train.stops[0].n02StationCode = "OTHER"
        #expect(first != UserTripTileStore.stableFingerprint(train: train, routeDigest: "route"))
    }

    // MARK: - Codable

    @Test func compiledTripCodableRoundTripWithAllTables() throws {
        let trip = sampleTrip(id: 7, rgb: 0xD9364F)
        let data = try JSONEncoder().encode(trip)
        #expect(try JSONDecoder().decode(CompiledTrip.self, from: data) == trip)

        let outcome: CompiledTripOutcome = .trip(trip)
        let outcomeData = try JSONEncoder().encode(outcome)
        #expect(try JSONDecoder().decode(CompiledTripOutcome.self, from: outcomeData) == outcome)

        let diagnostic: CompiledTripOutcome = .diagnostic(
            CompiledTripDiagnostic(trainID: "t1", reason: "noSections"))
        let diagnosticData = try JSONEncoder().encode(diagnostic)
        #expect(try JSONDecoder().decode(CompiledTripOutcome.self, from: diagnosticData) == diagnostic)
    }
}
