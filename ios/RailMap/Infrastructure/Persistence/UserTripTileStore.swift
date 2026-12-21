import CryptoKit
import Foundation
import Observation
import os
import RailCore

/// Append-only framed store for compiled-trip outcomes, so a warm launch
/// can skip recompiling trains whose outcome has not changed.
///
/// Format v1: an 8-byte magic header `JUTP1\0\0\0`, then frames of
/// `[u32 LE payloadLen][u32 LE check][payload]`, where `check` is the
/// first 4 bytes (little-endian) of `SHA256(payload)` and the payload is
/// a JSON ``Record``. Records are append-only; the latest `seq` per
/// train wins and a `tombstone` record removes the train. `load()`
/// stops at the first torn/bad frame — every record before it stays
/// valid — and the next `append` truncates the torn tail before
/// writing. `compactIfNeeded()` rewrites just the live records when the
/// file grows past the threshold.
///
/// The map and statistics workers commit through one writer lock. Readers
/// use the last committed snapshot while the next batch is being encoded.
final class UserTripTileStore: Observable, @unchecked Sendable {

    // Route details can appear before the map worker commits a duplicate.
    // Publish on the main actor after a successful batch, never from the writer lock.
    private let publication = ObservationRegistrar()
    private var committedRecords: [String: Record] {
        publication.access(self, keyPath: \.committedRecords)
        return snapshot()
    }

    private func didCommit() {
        Task { @MainActor in
            self.publication.withMutation(of: self, keyPath: \.committedRecords) {}
        }
    }

    @MainActor func observedRecord(for trainID: String) -> Record? {
        committedRecords[trainID]
    }

    /// One framed payload. `trip` is set for `kind == .trip`,
    /// `reason` for `kind == .diagnostic`.
    struct Record: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable {
            case trip
            case diagnostic
            case tombstone
        }

        var seq: UInt64
        var kind: Kind
        var trainID: String
        var fingerprint: String
        var country: String
        var trip: CompiledTrip?
        var reason: String?
    }

    /// Single shared append-only store instance for the running app, shared by
    /// `MetalRailHost`, `PackStatisticsEngine`, and route status checks so the
    /// in-memory index is loaded once and never re-scanned redundantly.
    static let shared = UserTripTileStore(url: defaultURL)

    /// Production location, mirroring `RideStorage.directory()`:
    /// `ApplicationSupport/Rides/user-trips.tilepack`.
    static var defaultURL: URL {
#if DEBUG
        if let value = DevStorage.launchID, let id = UUID(uuidString: value) {
            return URL.applicationSupportDirectory
                .appending(path: "UITestStores/\(id.uuidString)/Rides/user-trips.tilepack")
        }
#endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL.temporaryDirectory
        return base.appending(path: "Rides", directoryHint: .isDirectory)
            .appending(path: "user-trips.tilepack")
    }

    private struct CachedFingerprint: Sendable {
        let train: Train
        let routeDigest: String
        let fingerprint: String
    }

    private nonisolated static let fingerprintCache = OSAllocatedUnfairLock<[String: CachedFingerprint]>(initialState: [:])

    nonisolated static func stableFingerprint(train: Train, routeDigest: String) -> String {
        // Notes are rendered from the live journey and never enter PackTripSolver.
        // Keep both the in-memory key and persisted digest stable across note edits.
        var input = train
        input.tripNotes = nil
        let train = input
        if let hit = fingerprintCache.withLock({ $0[train.id] }),
           hit.routeDigest == routeDigest, hit.train == train {
            return hit.fingerprint
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(train) else { return UUID().uuidString }
        var hash = SHA256()
        hash.update(data: Data(routeDigest.utf8))
        hash.update(data: data)
        let hex = hash.finalize().map { String(format: "%02x", $0) }.joined()
        fingerprintCache.withLock { cache in
            if cache.count >= 4096 { cache.removeAll(keepingCapacity: true) }
            cache[train.id] = CachedFingerprint(train: train, routeDigest: routeDigest, fingerprint: hex)
        }
        return hex
    }

    private static let magic: [UInt8] = [0x4A, 0x55, 0x54, 0x50, 0x31, 0x00, 0x00, 0x00] // JUTP1\0\0\0

    private let url: URL
    /// Compaction floor in bytes: compaction runs when the file exceeds
    /// `max(compactionThresholdBytes, 4 × liveBytes)`. Injectable so
    /// tests can force compaction on a small file; production keeps the
    /// 1 MiB default.
    private let compactionThresholdBytes: Int

    private let lock = NSLock()
    private var index: [String: Record] = [:]
    // Exact lengths already known while validating or writing the frames.
    private var liveFrameSizes: [String: Int] = [:]
    // Readers see only committed batches and never wait behind encoding or fsync.
    private let published = OSAllocatedUnfairLock<[String: Record]?>(initialState: nil)

    private var nextSeq: UInt64 = 1
    /// Bytes from the start of the file through the end of the last
    /// valid frame (the header alone when there are no frames).
    private var validLength = 0
    private var hasValidHeader = false
    private var loaded = false

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    private let decoder = JSONDecoder()

    init(url: URL, compactionThresholdBytes: Int = 1_048_576) {
        self.url = url
        self.compactionThresholdBytes = compactionThresholdBytes
    }

    // MARK: - Load

    /// Returns the in-memory live index, scanning disk at most once per process.
    func snapshot() -> [String: Record] {
        (try? loadIfNeeded()) ?? [:]
    }

    func loadIfNeeded() throws -> [String: Record] {
        if let snapshot = published.withLock({ $0 }) { return snapshot }
        lock.lock()
        defer { lock.unlock() }
        if !loaded { try scanLocked() }
        return index
    }

    /// Scans the file, stopping at the first torn/bad frame, and
    /// returns the live index (latest record per train, tombstones
    /// removed). A missing file yields an empty index.
    @discardableResult
    func load() throws -> [String: Record] {
        lock.lock()
        defer { lock.unlock() }
        try scanLocked()
        return index
    }

    /// Scan the file into `index`/`validLength`. Caller holds `lock`.
    private func scanLocked() throws {
        index = [:]
        liveFrameSizes.removeAll(keepingCapacity: true)
        loaded = false
        defer {
            if loaded { published.withLock { $0 = index } }
        }
        nextSeq = 1
        validLength = 0
        hasValidHeader = false

        guard FileManager.default.fileExists(atPath: url.path) else {
            loaded = true
            return
        }
        let data = try Data(contentsOf: url)
        guard data.count >= Self.magic.count,
              [UInt8](data.prefix(Self.magic.count)) == Self.magic
        else {
            // Garbage where the header should be: no valid records.
            loaded = true
            return
        }
        hasValidHeader = true
        var offset = Self.magic.count
        validLength = offset
        while offset < data.count {
            let remaining = data.count - offset
            guard remaining >= 8 else { break } // torn frame header
            let payloadLen = Self.le32(data, at: offset)
            let check = Self.le32(data, at: offset + 4)
            guard payloadLen <= remaining - 8 else { break } // truncated payload
            let payload = data.subdata(in: (offset + 8)..<(offset + 8 + payloadLen))
            guard Self.check(for: payload) == check else { break } // corrupted frame
            guard let record = try? decoder.decode(Record.self, from: payload) else { break }
            apply(record, bytes: 8 + payloadLen)
            offset += 8 + payloadLen
            validLength = offset
        }
        loaded = true
    }

    private func apply(_ record: Record, bytes: Int) {
        nextSeq = max(nextSeq, record.seq &+ 1)
        if let current = index[record.trainID], current.seq > record.seq { return }
        if record.kind == .tombstone {
            index.removeValue(forKey: record.trainID)
            liveFrameSizes.removeValue(forKey: record.trainID)
        } else {
            index[record.trainID] = record
            liveFrameSizes[record.trainID] = bytes
        }
    }

    // MARK: - Append

    /// Input for ``appendBatch(_:)`` so a compile session can persist many
    /// outcomes in a single write + fsync instead of one fsync per trip.
    struct BatchEntry: Sendable {
        var kind: Record.Kind
        var trainID: String
        var fingerprint: String
        var country: String
        var trip: CompiledTrip?
        var reason: String?
    }

    /// Appends one frame at the end of the valid prefix (truncating a
    /// torn tail seen at load), fsyncs, and updates the in-memory
    /// index. Returns the stored record with its assigned `seq`.
    @discardableResult
    func append(
        kind: Record.Kind, trainID: String, fingerprint: String, country: String,
        trip: CompiledTrip? = nil, reason: String? = nil
    ) throws -> Record {
        let records = try appendBatch([
            BatchEntry(
                kind: kind, trainID: trainID, fingerprint: fingerprint,
                country: country, trip: trip, reason: reason)
        ])
        return records[0]
    }

    /// Appends a batch of frames in one file open, one write, and one
    /// `synchronize()` call, preserving identical `JUTP1` framing,
    /// torn-tail repair, and monotonic `seq` assignment.
    @discardableResult
    func appendBatch(
        _ entries: [BatchEntry], skipUnchanged: Bool = false, ifCurrent: () -> Bool = { true }
    ) throws -> [Record] {
        guard !entries.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        if !loaded { try scanLocked() }

        guard ifCurrent() else { return [] }
        guard skipUnchanged else { return try appendLocked(entries) }
        // Automatic compiles from the map and Stats can start with the same
        // empty snapshot. Compare again under the writer lock before encoding.
        let changes = entries.filter { entry in
            guard let prior = index[entry.trainID] else { return true }
            return prior.fingerprint != entry.fingerprint || prior.kind != entry.kind
                || prior.country != entry.country || prior.reason != entry.reason || prior.trip != entry.trip
        }
        return changes.isEmpty ? [] : try appendLocked(changes)
    }

    private func appendLocked(_ entries: [BatchEntry]) throws -> [Record] {
        var records: [Record] = []
        records.reserveCapacity(entries.count)
        var payload = Data()
        var frameSizes = [Int]()
        frameSizes.reserveCapacity(entries.count)
        var seq = nextSeq
        for entry in entries {
            let record = Record(
                seq: seq, kind: entry.kind, trainID: entry.trainID,
                fingerprint: entry.fingerprint, country: entry.country,
                trip: entry.trip, reason: entry.reason)
            let encoded = try frame(for: record)
            frameSizes.append(encoded.count)
            payload.append(encoded)
            records.append(record)
            seq &+= 1
        }

        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if !hasValidHeader {
            // Missing file or garbage header: start the file over.
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.write(contentsOf: Data(Self.magic))
            try handle.write(contentsOf: payload)
            try handle.synchronize()
            hasValidHeader = true
            validLength = Self.magic.count
        } else {
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.write(contentsOf: Data(Self.magic))
                try handle.synchronize()
                validLength = Self.magic.count
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            // Repair a torn tail before appending.
            try handle.truncate(atOffset: UInt64(validLength))
            try handle.seekToEnd()
            try handle.write(contentsOf: payload)
            try handle.synchronize()
        }
        validLength += payload.count
        nextSeq = seq
        loaded = true
        for (record, bytes) in zip(records, frameSizes) { apply(record, bytes: bytes) }
        published.withLock { $0 = index }
        didCommit()
        return records
    }

    /// Explicit tombstone-on-delete for one train: appends a `.tombstone`
    /// frame carrying the live record's own fingerprint and country, so
    /// the caller needs only the definitive trainID (see the handoff §21
    /// for why no host caller can supply that ID yet). Returns `nil`
    /// without appending when no live record exists — never persisted,
    /// or already tombstoned — so repeat deletes write no frame and
    /// consume no `seq`.
    @discardableResult
    func appendTombstone(trainID: String, ifDeleted: () -> Bool = { true }) throws -> Record? {
        lock.lock()
        defer { lock.unlock() }
        if !loaded { try scanLocked() }
        guard ifDeleted(), let live = index[trainID] else { return nil }
        return try appendLocked([BatchEntry(
            kind: .tombstone, trainID: trainID, fingerprint: live.fingerprint,
            country: live.country, trip: nil, reason: nil)]).first
    }

    // MARK: - Lookup

    func record(for trainID: String) -> Record? { snapshot()[trainID] }

    /// Live records (tombstones excluded), sorted by sequence.
    func liveRecords() -> [Record] {
        snapshot().values.sorted { $0.seq < $1.seq }
    }

    /// Removes all persisted compiled trips on disk and resets the in-memory index.
    func removeAll() throws {
        lock.lock()
        defer { lock.unlock() }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        index.removeAll()
        liveFrameSizes.removeAll()
        nextSeq = 1
        validLength = 0
        hasValidHeader = false
        loaded = true
        published.withLock { $0 = [:] }
        didCommit()
    }

    // MARK: - Compaction

    /// When the file exceeds `max(compactionThresholdBytes,
    /// 4 × liveBytes)`, rewrites the live records (original `seq`s) to
    /// a temp file in the same directory, fsyncs, atomically replaces
    /// the store file, and refreshes the byte counts. Returns whether a
    /// rewrite happened.
    @discardableResult
    func compactIfNeeded() throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if !loaded { try scanLocked() }
        guard FileManager.default.fileExists(atPath: url.path) else { return false }

        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let fileBytes = (attributes[.size] as? NSNumber)?.intValue ?? 0
        guard fileBytes > compactionThresholdBytes,
              fileBytes > 4 * liveFrameSizes.values.reduce(0, +) else { return false }
        let live = index.values.sorted { $0.seq < $1.seq }

        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tempURL = directory
            .appending(path: ".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        var sizes = [String: Int]()
        do {
            FileManager.default.createFile(atPath: tempURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tempURL)
            try handle.write(contentsOf: Data(Self.magic))
            for record in live {
                let encoded = try frame(for: record)
                try handle.write(contentsOf: encoded)
                sizes[record.trainID] = encoded.count
            }
            try handle.synchronize()
            try handle.close()
            try FileManager.default.replaceItem(
                at: url, withItemAt: tempURL,
                backupItemName: nil, options: [], resultingItemURL: nil
            )
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }

        // The live values and nextSeq did not change during the locked rewrite.
        liveFrameSizes = sizes
        validLength = Self.magic.count + sizes.values.reduce(0, +)
        hasValidHeader = true
        return true
    }

    // MARK: - Framing

    private func frame(for record: Record) throws -> Data {
        let payload = try encoder.encode(record)
        guard payload.count <= Int(UInt32.max) else {
            throw NSError(domain: "UserTripTileStore", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "record payload exceeds u32 frame length",
            ])
        }
        var frame = Data(capacity: 8 + payload.count)
        frame.appendLE32(UInt32(payload.count))
        frame.appendLE32(Self.check(for: payload))
        frame.append(payload)
        return frame
    }

    private static func check(for payload: Data) -> UInt32 {
        let bytes = [UInt8](SHA256.hash(data: payload))
        return UInt32(bytes[0])
            | UInt32(bytes[1]) << 8
            | UInt32(bytes[2]) << 16
            | UInt32(bytes[3]) << 24
    }

    private static func le32(_ data: Data, at offset: Int) -> Int {
        let b0 = UInt32(data[offset])
        let b1 = UInt32(data[offset + 1])
        let b2 = UInt32(data[offset + 2])
        let b3 = UInt32(data[offset + 3])
        return Int(b0 | b1 << 8 | b2 << 16 | b3 << 24)
    }
}

private extension Data {
    mutating func appendLE32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
