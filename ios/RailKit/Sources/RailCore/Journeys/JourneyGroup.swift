import Foundation

/// A user-named collection of journeys, independent of their rail regions.
/// Each train carries its assignment so exports need no additional root keys.
public struct JourneyGroup: Codable, Equatable, Sendable, Identifiable {
    public static let maxNameLength = 12

    public var id: String
    public var name: String {
        didSet { name = Self.normalizedName(name) }
    }

    public init(id: String = UUID().uuidString, name: String) {
        self.id = id
        self.name = Self.normalizedName(name)
    }

    /// Trim and collapse whitespace, then limit by extended grapheme clusters.
    /// Emoji and combining marks remain whole characters.
    public static func normalizedName(_ name: String) -> String {
        String(name.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ").prefix(maxNameLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum CodingKeys: String, CodingKey { case id, name }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name))
    }
}

/// Group switches are independent of the per-ride switch. A shared ride stays
/// on the map while at least one of its groups is on. Solo also excludes
/// ungrouped rides and can be released without forgetting the prior switches.
public struct JourneyGroupVisibility: Codable, Equatable, Sendable {
    public private(set) var hidden: Set<String> = []
    public private(set) var solo: String?
    public init() {}
    public var active: Bool { solo != nil || !hidden.isEmpty }

    public func shows(_ id: String) -> Bool {
        if let solo { return solo == id }
        return !hidden.contains(id)
    }

    public func includes(_ train: Train) -> Bool {
        guard train.visible != false else { return false }
        if let solo { return train.belongs(to: solo) }
        guard !hidden.isEmpty else { return true }
        let groups = train.journeyGroups
        return groups.isEmpty || groups.contains { !hidden.contains($0.id) }
    }

    public mutating func isolate(_ id: String) {
        solo = solo == id ? nil : id
    }

    public mutating func toggle(_ id: String, all: [JourneyGroup]) {
        if let solo {
            hidden = Set(all.map(\.id)).subtracting([solo])
            self.solo = nil
        }
        if !hidden.insert(id).inserted { hidden.remove(id) }
    }

    public mutating func retain(_ ids: Set<String>) {
        hidden.formIntersection(ids)
        if let solo, !ids.contains(solo) { self.solo = nil }
    }
}

/// Temporary map scope for building a group. Only the open card contributes
/// a non-member. No group ID means the user is still entering the name.
/// The saved visibility switches are deliberately left untouched.
public struct JourneyGroupPreview: Equatable, Sendable {
    public let groupID: String?
    public let cardID: String?

    public init(groupID: String?, cardID: String? = nil) {
        self.groupID = groupID
        self.cardID = cardID
    }

    public func includes(_ train: Train) -> Bool {
        train.id == cardID || (groupID.map { train.belongs(to: $0) } ?? false)
    }
}
