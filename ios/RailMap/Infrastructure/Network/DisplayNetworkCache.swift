import Foundation
import RailCore

/// Lightweight resident `CompactPackage` cache shared by the trip editor and station catalog.
actor DisplayNetworkCache {
    static let shared = DisplayNetworkCache()

    private var residentCountry: String?
    private var resident: CompactPackage?
    private var inFlight: [String: Task<CompactPackage, Error>] = [:]
    private nonisolated let publication = ResidentPublication()

    func package(country: String) async throws -> CompactPackage {
        if residentCountry == country, let resident { return resident }
        if let task = inFlight[country] { return try await task.value }
        let task = Task.detached(priority: .userInitiated) { () throws -> CompactPackage in
            guard let url = Bundle.main.url(
                forResource: Region.packageResource(country: country), withExtension: "json")
            else { throw MissingPackage(country: country) }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return try JSONDecoder().decode(CompactPackage.self, from: data)
        }
        inFlight[country] = task
        do {
            let loaded = try await task.value
            inFlight[country] = nil
            residentCountry = country
            resident = loaded
            publication.store(country: country, package: loaded)
            return loaded
        } catch {
            inFlight[country] = nil
            throw error
        }
    }

    nonisolated func residentPackage(country: String) -> CompactPackage? {
        publication.package(country: country)
    }

    func releaseForMemoryPressure() {
        residentCountry = nil
        resident = nil
        publication.clear()
    }

    struct MissingPackage: LocalizedError {
        let country: String
        var errorDescription: String? {
            "\(country)-2025.json is not in the app bundle."
        }
    }
}

private final class ResidentPublication: @unchecked Sendable {
    private let lock = NSLock()
    private var country: String?
    private var package: CompactPackage?

    func store(country: String, package: CompactPackage) {
        lock.lock()
        self.country = country
        self.package = package
        lock.unlock()
    }

    func clear() {
        lock.lock()
        country = nil
        package = nil
        lock.unlock()
    }

    func package(country: String) -> CompactPackage? {
        lock.lock()
        defer { lock.unlock() }
        guard self.country == country else { return nil }
        return package
    }
}
