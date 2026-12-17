import Foundation
import Observation
import RailCore

/// Where the rides come from, and where the reader's own rides are kept.
///
/// The web app offers two things behind its 載入*示例資料 and 保存為我的資料
/// buttons: a set of sample itineraries to look at, and one store of your own
/// that survives a reload. This is both, and it draws the same distinction —
/// a sample is read-only reference material, your own store is the thing you
/// are building.
///
/// Persistence is a JSON file in Application Support, written in the canonical
/// spelling the web app's export produces. That is not laziness about
/// databases: it means the file you save here is the file the web app imports,
/// and vice versa. A SQLite schema of our own would be faster to query and
/// would immediately be a second format nobody else can read.
///
/// The files themselves are touched by ``RideStorage``, which is not the main
/// actor. What is left here is the state the screens read — whether there is a
/// saved store, when it was written, what went wrong — and the order the file
/// operations are asked for in.
@MainActor
@Observable
final class RideLibrary {

    /// A source the reader can load. The six samples mirror index.html's
    /// buttons exactly, including which region each belongs to — which now
    /// says where a sample's rides will appear on a map that draws every
    /// region at once, rather than which region has to be switched on first.
    struct Sample: Identifiable, Hashable {
        var id: String { resource }
        var resource: String
        var title: String
        var region: Region

        static let all: [Sample] = [
            .init(resource: "train-store", title: "日本 全部示例資料", region: .jp),
            .init(resource: "new-year-grand-loop", title: "跨年大回行程", region: .jp),
            .init(resource: "tokyo-limited-express-loop", title: "東京特急大回行程", region: .jp),
            .init(resource: "train-store-tw", title: "台灣示例資料", region: .tw),
            .init(resource: "train-store-hk", title: "香港示例資料", region: .hk),
            .init(resource: "train-store-mo", title: "澳門示例資料", region: .mo),
        ]

        static func forRegion(_ region: Region) -> [Sample] {
            all.filter { $0.region == region }
        }

        /// The catalog key index.html gives this sample's own button, so the
        /// list reads in the interface language instead of in Chinese for
        /// everybody. ``title`` stays as the untranslated fallback: it is read
        /// by another port's file, and a name is a poor thing to change under
        /// a caller who did not ask.
        var titleKey: String {
            switch resource {
            case "train-store": "btn.loadSampleAll"
            case "train-store-tw": "btn.loadSampleAllTw"
            case "train-store-hk": "btn.loadSampleAllHk"
            case "train-store-mo": "btn.loadSampleAllMo"
            case "new-year-grand-loop": "btn.loadNewYearGrandLoop"
            case "tokyo-limited-express-loop": "btn.loadTokyoLimitedExpressLoop"
            default: ""
            }
        }
    }

    /// Which samples have been loaded into the working set, so the data
    /// screen can say "loaded" beside one instead of offering six buttons
    /// that all look untouched.
    ///
    /// A note about the reader's own store, not a claim about its contents:
    /// rides loaded from a sample can be edited and deleted like any other,
    /// and this is cleared when everything is.
    private(set) var loadedSamples: Set<String>

    private static let loadedSamplesKey = "loaded-samples"

    /// Whether a saved store exists on disk, so the interface can offer
    /// "restore" only when there is something to restore.
    private(set) var hasSavedStore = false

    private(set) var lastSaveError: String?

    /// When the saved store was last written, so the data screen can say more
    /// than "saved" — a date is what tells a reader whether the copy on this
    /// device is the one they think it is.
    private(set) var savedStoreDate: Date?

    /// The one-deep undo behind every destructive data action.
    ///
    /// §5.8 asks that deleting everything explain what can be recovered, and
    /// §8.6 that a recovery path be offered in preference to a confirmation
    /// wall. Neither is possible without something to recover FROM, so the
    /// destructive actions write one of these first. It is deliberately one
    /// deep and deliberately not a version history: a second backup would
    /// raise the question of which one a reader is restoring, and the answer
    /// would have to be a list of dates nobody keeps track of.
    struct Backup: Equatable, Sendable, Codable {
        enum Reason: String, Codable, Sendable {
            case beforeImport
            case beforeDeleteAll
            case beforeReplace
            case beforeRemoveSamples

            var localizationKey: String {
                switch self {
                case .beforeImport: "data.backupReasonImport"
                case .beforeDeleteAll: "data.backupReasonDeleteAll"
                case .beforeReplace: "data.backupReasonReplace"
                case .beforeRemoveSamples: "data.backupReasonRemoveSamples"
                }
            }
        }

        var created: Date
        var trainCount: Int
        var reason: Reason
    }

    private(set) var backup: Backup?

    // MARK: - the order the files are touched in

    /// The tail of the queue every file operation joins.
    ///
    /// Moving the writes off the main actor introduces a hazard the
    /// synchronous version could not have: two saves in flight at once, the
    /// older one landing last and putting back the store the reader has
    /// already edited. An actor does not prevent that on its own — it runs one
    /// message at a time but promises nothing about which message it takes
    /// next — so each operation is made to wait for the one enqueued before
    /// it, and the chain is built here, on the main actor, in the order the
    /// app asked.
    ///
    /// That ordering is also what keeps "write the recovery copy, THEN delete
    /// everything" in that order across a suspension point, and what makes the
    /// read that ``ItineraryStore`` does after a restore see the restored file
    /// rather than the one it replaced.
    @ObservationIgnored private let storage: RideStorage
    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private let operations = RidePersistenceQueue()

    init(storage: RideStorage = .shared, preferences: UserDefaults = .standard) {
        self.storage = storage
        self.preferences = preferences
        loadedSamples = Set(preferences.stringArray(forKey: Self.loadedSamplesKey) ?? [])
    }
    /// Consecutive saves waiting behind the same operation may share one
    /// write. A read, backup, restore or delete seals the batch immediately.
    @MainActor
    private final class SaveBatch {
        var store: TrainStore
        var started = false
        var completion: Task<SaveResult, Never>?
        init(_ store: TrainStore) {
            self.store = store
        }
        func take() -> TrainStore {
            started = true
            return store
        }
    }
    private var pendingSave: SaveBatch?
    private var deletionRevision = 0
    @ObservationIgnored private var cachedSampleTripIDs: Set<String>?
    /// Bumped once per save that actually starts a new write (coalesced
    /// snapshot updates on an unstarted batch share the same sequence). A
    /// completion only sets or clears ``lastSaveError`` when its own sequence
    /// is still the latest one — an older save's completion landing after a
    /// newer one must not stomp the newer result, whichever way either went.
    private var saveSequence = 0

    /// Put one operation at the back of the queue.
    ///
    /// The returned task is how a caller waits for its own operation without
    /// waiting for anybody else's; discarding it is the fire-and-forget form,
    /// which is what the buttons that only publish an error afterwards use.
    @discardableResult
    private func enqueue<T: Sendable>(
        _ work: @escaping @Sendable (RideStorage) async throws -> T
    ) -> Task<T, Error> {
        pendingSave = nil
        let storage = storage
        return operations.enqueue { try await work(storage) }
    }

    // MARK: - reading

    /// A bundled sample.
    ///
    /// Deliberately not queued: the samples ship inside the app bundle and
    /// nothing in this app ever writes them, so there is no order to keep them
    /// in, and putting the largest read in the app behind a save would be a
    /// wait for nothing. It goes to the storage actor for the other reason —
    /// the Japanese sample is 1.2 MB of JSON, and decoding it where the map is
    /// drawn is a load that stops the app rather than one that takes a moment.
    func sample(_ resource: String) async throws -> TrainStore {
        try await storage.decodeSample(resource)
    }

    /// The id of every trip any bundled sample adds, including the older ids a
    /// sample's trips had on earlier builds (``SampleLegacyRideIDs``).
    ///
    /// What "Remove sample trips" matches against: the trips a sample put in
    /// the store are the ones carrying its ids, so nothing the reader added is
    /// ever in this set. A sample that cannot be read adds nothing to it.
    func allSampleTripIDs() async -> Set<String> {
        // The bundled resources never change, and the Japanese store alone is
        // about 200 trips, so the set is built once per launch.
        if let cachedSampleTripIDs { return cachedSampleTripIDs }
        var ids = Set<String>()
        var complete = true
        for entry in Sample.all {
            guard let incoming = try? await sample(entry.resource) else { complete = false; continue }
            let current = Set(incoming.trains.map(\.id))
            ids.formUnion(current)
            for (legacy, now) in SampleLegacyRideIDs.map(for: entry.resource) where current.contains(now) {
                ids.insert(legacy)
            }
        }
        // A sample that could not be read is retried next time, not cached.
        if complete { cachedSampleTripIDs = ids }
        return ids
    }

    /// Read after all earlier writes have landed.
    func savedStore() async throws -> TrainStore {
        try await enqueue { try await $0.decodeStore() }.value
    }

    func refreshSavedState() async {
        guard let state = try? await enqueue({ await $0.savedState() }).value else { return }
        hasSavedStore = state.hasStore
        savedStoreDate = state.storeDate
        backup = state.backup
    }

    // MARK: - writing

    /// A queued write's own outcome, independent of later global error state.
    struct SaveResult: Sendable {
        let saved: Bool
        let error: String?
    }

    /// Saves as the reader's own store for this country.
    ///
    /// The bytes come from `StoreOperations.exportTrainStore`, which is the
    /// web app's own 匯出 JSON ported and checked against it — **not** from
    /// `JSONEncoder`.
    ///
    /// That distinction is the whole point of saving a JSON file rather than
    /// using a database. `JSONEncoder` has no setting that emits insertion
    /// order, and insertion order *is* the format: with `.sortedKeys` this
    /// wrote a third spelling, neither of the two the web app produces, so the
    /// file was interchangeable with nothing. The first version of this file
    /// did exactly that.
    ///
    /// Written atomically: a store half-written because the app was killed
    /// mid-save is worse than no store, because the reader would not find out
    /// until the next launch.
    ///
    /// Returns before the file exists. Consecutive saves that have not started
    /// serialize their latest snapshot once. Every intervening file operation
    /// seals that snapshot, preserving read/backup/restore/delete ordering.
    ///
    /// The returned task finishes once the outcome has been published, which
    /// is what a caller that has to *report* the save waits for: the import
    /// summary says whether it landed, and ``lastSaveError`` answers that only
    /// after the write it is being asked about. Everything else discards the
    /// task and leaves the reporting to the data screen's error card.
    /// The returned SaveResult describes THIS save, including its own error
    /// even when a later write has replaced lastSaveError. A coalesced save
    /// still gets the batch's actual outcome, since it is the same
    /// bytes and the same write. What this buys a caller like `ImportFlow`
    /// is a result it can read straight off the value returned to it,
    /// instead of reading ``lastSaveError`` afterward and hoping no later
    /// save has already overwritten it — `sequence == saveSequence` guards
    /// that shared property, but this return value needs no such guard.
    @discardableResult
    func saveResult(_ store: TrainStore) -> Task<SaveResult, Never> {
        if let batch = pendingSave, !batch.started,
            let completion = batch.completion
        {
            batch.store = store
            return completion
        }
        let batch = SaveBatch(store)
        #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
        RailEvents.record(.persistence, "save started")
        #endif
        let revision = deletionRevision
        saveSequence += 1
        let sequence = saveSequence
        let write = enqueue { storage in
            let snapshot = await batch.take()
            return try await storage.writeStore(snapshot)
        }
        let completion = Task {
            do {
                let date = try await write.value
                guard deletionRevision == revision else {
                    #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
                    RailEvents.record(.persistence, "write superseded", .warning)
                    #endif
                    return SaveResult(saved: false,
                        error: "This saved snapshot was superseded by deleting saved journeys.")
                }
                savedStoreDate = date
                hasSavedStore = true
                if sequence == saveSequence { lastSaveError = nil }
                #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
                RailEvents.record(.persistence, "saved")
                #endif
                return SaveResult(saved: true, error: nil)
            } catch {
                let message = error.localizedDescription
                if deletionRevision == revision, sequence == saveSequence { lastSaveError = message }
                #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
                RailEvents.record(.persistence, "save failed", .error)
                #endif
                return SaveResult(saved: false, error: message)
            }
        }
        batch.completion = completion
        pendingSave = batch
        return completion
    }

    /// Writes the recovery copy a destructive action can be undone from.
    ///
    /// Same canonical bytes as ``saveResult(_:)`` — a backup that cannot be
    /// re-imported by the web app is not a backup of this store, it is a
    /// second format.
    ///
    /// The destructive action that follows must be queued behind this one AND
    /// must not run at all if this fails — a destructive step that ran
    /// without a landed recovery copy would be exactly the data loss the
    /// backup exists to prevent. Failure is reported by throwing; the
    /// recovery card continues to describe the previous complete generation
    /// when a new snapshot did not land.
    func snapshotBackup(_ store: TrainStore, reason: Backup.Reason) async throws {
        let meta = Backup(
            created: Date(), trainCount: store.trains.count, reason: reason)
        // Still enqueued on the same serial queue, so it stays ordered ahead
        // of any destructive write the caller issues after it lands.
        let write = enqueue { try await $0.writeBackup(store, meta: meta) }
        do {
            try await write.value
            backup = meta
        } catch {
            #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
            RailEvents.record(.persistence, "backup failed", .error)
            #endif
            // Failed publication retains the previous complete generation
            // (or the supported legacy pair). Re-read its metadata so the
            // recovery card describes the bytes restoreBackup will read.
            if let recovered = try? await enqueue({ await $0.recoverableBackup() }).value {
                backup = recovered
            } else {
                backup = nil
            }
            lastSaveError = error.localizedDescription
            throw error
        }
    }

    /// Puts the backup back as the reader's own store, and returns the one
    /// being restored so a caller can say what it was.
    ///
    /// The backup is consumed: leaving it in place after a restore would offer
    /// a "restore" button that now restores what is already on screen, which
    /// reads as a second undo that does nothing.
    ///
    /// The copy is queued rather than written here, so that it cannot overtake
    /// a save still in flight and be undone by it a moment later. It is then
    /// awaited rather than left running, so that a recovery copy that could not
    /// be read, decoded or written still reaches the caller's `catch` and is
    /// reported where the reader asked for the restore.
    @discardableResult
    func restoreBackup() async throws -> Backup {
        guard let restoring = backup else { throw LibraryError.missingBackup }
        let restore = enqueue { try await $0.restoreBackup() }
        backup = nil
        lastSaveError = nil
        let outcome = await restore.result
        // Read back rather than assumed: a restore that did not land leaves
        // the recovery copy where it was, and the screen has to offer it again
        // instead of claiming it was consumed.
        await refreshSavedState()
        if case .failure(let error) = outcome { throw error }
        return restoring
    }

    func discardBackup() {
        enqueue { await $0.discardBackup() }
        backup = nil
    }

    func deleteSavedStore() async throws {
        deletionRevision += 1
        let revision = deletionRevision
        let sequence = saveSequence
        do {
            try await enqueue { try await $0.removeStore() }.value
            #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
            RailEvents.record(.persistence, "store cleared")
            #endif
        } catch {
            #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
            RailEvents.record(.persistence, "delete failed", .error)
            #endif
            await refreshSavedState()
            if deletionRevision == revision, saveSequence == sequence {
                lastSaveError = error.localizedDescription
            }
            throw error
        }
        await refreshSavedState()
        if deletionRevision == revision, saveSequence == sequence {
            lastSaveError = nil
            forgetLoadedSamples()
        }
    }

    /// Remember that a sample's rides are in the working set.
    ///
    /// Persisted, because the claim it makes — "these rides are already here" —
    /// outlives the launch that loaded them, and a checkmark that disappeared
    /// overnight would invite loading the same 201 journeys again.
    func noteSampleLoaded(_ resource: String) {
        loadedSamples.insert(resource)
        persistLoadedSamples()
    }

    func forgetLoadedSamples() {
        loadedSamples.removeAll()
        persistLoadedSamples()
    }

    private func persistLoadedSamples() {
        preferences.set(Array(loadedSamples).sorted(), forKey: Self.loadedSamplesKey)
    }

    /// Fold any per-region stores left by an earlier version into the merged
    /// one, once.
    ///
    /// Runs before the first read and does nothing when there is nothing to
    /// do. The legacy files are left on disk rather than deleted: the merge is
    /// the kind of one-way step that is worth being able to check afterwards,
    /// and five small JSON files are a cheap receipt. A subsequent launch sees
    /// the merged file and skips this entirely.
    func migrateLegacyStores() async {
        do {
            if let written = try await enqueue({ try await $0.foldLegacyStores() }).value {
                savedStoreDate = written
                hasSavedStore = true
            }
        } catch {
            #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
            RailEvents.record(.persistence, "migration failed", .error)
            #endif
            lastSaveError = error.localizedDescription
        }
    }

    enum LibraryError: LocalizedError {
        case missingSample(String)
        case missingBackup

        var errorDescription: String? {
            switch self {
            case .missingSample(let name):
                """
                \(name).json is not in the app bundle. Run ios/copy-rail-packages.sh — \
                the samples are read from app/data rather than committed twice.
                """
            case .missingBackup:
                "There is no recovery copy on this device to restore from."
            }
        }
    }
}
