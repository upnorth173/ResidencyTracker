import Foundation

/// A small summary of the current year's day counts, written by the app to the shared App Group
/// container and read by the widget and Shortcuts, so neither has to open the SwiftData store.
nonisolated struct ResidencySnapshot: Codable, Sendable, Equatable {
    struct Location: Codable, Sendable, Hashable {
        let name: String
        let days: Int
        let requiredDays: Int
        let periodLabel: String
        let statusText: String
        let isMet: Bool
        let isStayLimit: Bool
        /// Language-independent location key ("US-CA", "FR"), or the group name for groups.
        /// Optional so snapshots written before it existed still decode.
        var key: String? = nil

        var progress: Double {
            requiredDays > 0 ? min(Double(days) / Double(requiredDays), 1) : 0
        }
    }

    let generatedAt: Date
    let year: Int
    /// Most days first.
    let locations: [Location]
    let missingDays: Int

    static let appGroupIdentifier = "group.com.brucekall.ResidencyTracker"

    static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
            .appendingPathComponent("ResidencySnapshot.json")
    }

    static func load(from url: URL? = fileURL) -> ResidencySnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ResidencySnapshot.self, from: data)
    }

    func save(to url: URL? = ResidencySnapshot.fileURL) throws {
        guard let url else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    func location(named name: String) -> Location? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return locations.first { $0.name.lowercased() == key }
    }

    /// Finds a location by key, falling back to its name for snapshots without keys.
    func location(withKey key: String, name: String) -> Location? {
        locations.first { $0.key == key } ?? location(named: name)
    }

    static let placeholder = ResidencySnapshot(
        generatedAt: Date(),
        year: Calendar.current.component(.year, from: Date()),
        locations: [
            Location(name: "California", days: 142, requiredDays: 183, periodLabel: "2026", statusText: "41 days to go", isMet: false, isStayLimit: false),
            Location(name: "Nevada", days: 37, requiredDays: 183, periodLabel: "2026", statusText: "146 days to go", isMet: false, isStayLimit: false)
        ],
        missingDays: 0
    )
}
