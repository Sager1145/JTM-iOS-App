import Foundation
import RailCore
import Testing

/// Shared access to `port-fixtures/` and the shipped rail packages.
///
/// This exists so that each ported function can bring its own test file
/// instead of everyone editing one. Porting runs in parallel; a single test
/// file every contributor has to touch is a file every contributor has to
/// merge.
enum PortFixtures {

    /// Locates the repository root by walking up from this source file.
    ///
    /// Deliberately not an SPM resource bundle: the fixtures are shared with
    /// the JavaScript side and live at the repository root, which is the point
    /// — a copy inside the package would be a copy that can drift.
    static func repositoryRoot(from file: StaticString = #filePath) throws -> URL {
        var directory = URL(filePath: "\(file)").deletingLastPathComponent()
        for _ in 0..<8 {
            // Standalone app checkouts ship the rail data independently of
            // the optional JavaScript parity fixtures. data(_:) still requires them.
            let files = FileManager.default
            if files.fileExists(atPath: directory.appending(path: "port-fixtures").path)
                || (files.fileExists(atPath: directory.appending(path: "ios/RailKit/Package.swift").path)
                    && files.fileExists(atPath: directory.appending(path: "app/data/rail-history.json").path)) {
                return directory
            }
            directory = directory.deletingLastPathComponent()
        }
        throw CocoaError(.fileNoSuchFile)
    }

    static func supportedJunctions(at url: URL) throws -> PhysicalRailJunctionRegistry {
        // The source dataset also contains unsupported regions. Select the
        // shipped regions before decoding, as the loader rejects mixed input.
        var document = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let junctions = try #require(document["junctions"] as? [[String: Any]])
        document["junctions"] = junctions.filter {
            Localization.supportedCountries.contains($0["region"] as? String ?? "")
        }
        return try PhysicalRailJunctionRegistry(
            data: JSONSerialization.data(withJSONObject: document))
    }

    static func data(_ name: String) throws -> Data {
        let url = try repositoryRoot().appending(path: "port-fixtures/\(name)")
        guard FileManager.default.fileExists(atPath: url.path) else {
            Issue.record(
                """
                port-fixtures/\(name) is missing. Generate it with:
                  cd app && node scripts/build/build-port-fixtures.mjs
                """
            )
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try JSONDecoder().decode(type, from: data(name))
    }

    /// One country's compact package, cached — several suites read the same
    /// ones and Japan is 9 MB.
    static func package(country: String) throws -> CompactPackage {
        cacheLock.lock()
        let cached = cache[country]
        cacheLock.unlock()
        if let cached { return cached }
        let url = try repositoryRoot()
            .appending(path: "app/public/rail/\(country)-2025.json")
        let loaded = try CompactPackage.load(contentsOf: url)
        cacheLock.lock()
        cache[country] = loaded
        cacheLock.unlock()
        return loaded
    }

    /// Every region the app currently ships.
    ///
    /// Keep this as the single test-side inventory so a newly shipped package
    /// cannot remain invisible to suites that promise whole-package parity.
    static let countries = ["mo", "hk", "tw", "jp"]

    /// Locked, not bare `nonisolated(unsafe)`.
    ///
    /// Swift Testing runs suites in parallel, so several arrive here at once,
    /// and an unguarded `Dictionary` is a genuine data race — it segfaulted
    /// `swift test` outright once enough suites read packages.
    ///
    /// `NSLock` rather than `Mutex`, which needs macOS 15 / iOS 18: the
    /// package deploys to iOS 17, and raising the floor for a test helper
    /// would raise it for `RailCore` too.
    ///
    /// The lock is not held across the decode. Two threads racing on a miss
    /// both decode and one wins — that wastes a little work and is correct,
    /// where holding it would serialise every suite behind a 9 MB parse.
    nonisolated(unsafe) private static var cache: [String: CompactPackage] = [:]
    private static let cacheLock = NSLock()
}

extension Double {
    /// Distance in units in the last place — the unit a port disagreement is
    /// honestly measured in. See `FixtureParityTests.distances` for why a
    /// relative epsilon is the wrong tool.
    func ulpDistance(to other: Double) -> Int64 {
        if bitPattern == other.bitPattern { return 0 }
        return abs(Int64(bitPattern: bitPattern) - Int64(bitPattern: other.bitPattern))
    }
}
