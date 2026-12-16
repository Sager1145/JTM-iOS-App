import Foundation

/// Owns one lazily built `SearchIndex` per region. Builds run once, off the
/// caller's thread, and concurrent callers share the same build. Hold one
/// engine for the app (the loader knows how to read a region's catalog).
///
/// Cancellation: `query` runs on a detached task and propagates the caller's
/// cancellation, so a controller that cancels its previous task per keystroke
/// stops the stale scan early.
public final class SearchEngine: @unchecked Sendable {
    public typealias Loader = @Sendable (_ regionCode: String) throws -> SearchIndex

    private let loader: Loader
    private let lock = NSLock()
    private enum Entry {
        case building(Task<SearchIndex, Error>)
        case ready(SearchIndex)
    }
    private var entries: [String: Entry] = [:]

    public init(loader: @escaping Loader) {
        self.loader = loader
    }

    /// The region's index, building it on first use.
    public func index(regionCode: String) async throws -> SearchIndex {
        while true {
            let entry = lock.withLock {
                if let entry = entries[regionCode] { return entry }
                let loader = loader
                let entry = Entry.building(Task.detached(priority: .userInitiated) { try loader(regionCode) })
                entries[regionCode] = entry
                return entry
            }
            switch entry {
            case .ready(let index):
                return index
            case .building(let task):
                let result = await task.result
                // A cancelled loader may still succeed. Only its current
                // owner may publish it or remove a failed build.
                let current = lock.withLock {
                    guard case .building(let active) = entries[regionCode], active == task else { return false }
                    switch result {
                    case .success(let index): entries[regionCode] = .ready(index)
                    case .failure: entries[regionCode] = nil
                    }
                    return true
                }
                if current { return try result.get() }
                if case .failure(let error) = result, !task.isCancelled { throw error }
                try Task.checkCancellation()
                // Another waiter published first, or the index was invalidated.
            }
        }
    }

    public func cachedIndex(regionCode: String) -> SearchIndex? {
        lock.withLock {
            guard case .ready(let index) = entries[regionCode] else { return nil }
            return index
        }
    }

    public func invalidate(regionCode: String) {
        let removed = lock.withLock { entries.removeValue(forKey: regionCode) }
        if case .building(let task) = removed { task.cancel() }
    }

    /// Query the context's region. Runs off the caller's thread; honours cancellation.
    public func query(_ text: String, scope: SearchScope = .all, context: SearchContext) async throws -> SearchResponse {
        let index = try await index(regionCode: context.regionCode)
        try Task.checkCancellation()
        let worker = Task.detached(priority: .userInitiated) {
            index.query(text, scope: scope, context: context)
        }
        let response = await withTaskCancellationHandler {
            await worker.value
        } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        return response
    }
}
