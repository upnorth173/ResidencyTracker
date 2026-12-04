import Foundation
import SwiftData

// Every shape the store has had, so SwiftData can migrate any existing store step by step.
// Rules for future changes (CloudKit sync requires them): only add properties, keep them
// optional or defaulted, never rename or delete, and add a new schema version for each release
// that changes the model. Old versions must stay exactly as shipped.

/// The first release: entries without day keys.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [ResidencyTracker.self] }

    @Model
    final class ResidencyTracker {
        var id: String?
        var date: Date?
        var locationName: String?
        var latitude: Double?
        var longitude: Double?
        var isPending: Bool?
        var status: String?

        init() {}
    }
}

/// Added the recorded day key.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [ResidencyTracker.self] }

    @Model
    final class ResidencyTracker {
        var id: String?
        var date: Date?
        var locationName: String?
        var latitude: Double?
        var longitude: Double?
        var isPending: Bool?
        var status: String?
        var dayKey: String?

        init() {}
    }
}

/// Added the audit trail, stable location codes, and supporting evidence.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] { [ResidencyTracker.self, Evidence.self] }

    @Model
    final class ResidencyTracker: Identifiable {
        var id: String?
        var date: Date?
        var locationName: String?
        var latitude: Double?
        var longitude: Double?
        var isPending: Bool?
        var status: String?
        /// Calendar day ("yyyy-MM-dd") in the time zone where the entry was recorded.
        /// Older entries have none and fall back to `date`.
        var dayKey: String?

        /// How the entry was created (`EntrySource` raw value). Nil for entries made before this was tracked.
        var source: String?
        /// When the entry was first saved, which can differ from `date` for manual or restored entries.
        var createdAt: Date?
        /// Set whenever the entry is changed after it was created.
        var modifiedAt: Date?
        /// The location originally recorded, kept the first time an edit changes it.
        var originalLocationName: String?
        /// Time zone the entry was recorded in, so times print as they were seen on the day.
        var timeZoneIdentifier: String?
        /// Language-independent identity of the location: "US-CA" for a state, "FR" for a country.
        /// Days are grouped by this, so a name recorded in another language still counts together.
        var locationCode: String?

        init(
            date: Date,
            locationName: String = Constants.locating,
            latitude: Double,
            longitude: Double,
            isPending: Bool = false,
            status: String = Constants.verified,
            dayKey: String? = nil,
            source: EntrySource? = nil,
            timeZoneIdentifier: String? = TimeZone.current.identifier
        ) {
            self.id = UUID().uuidString
            self.date = date
            self.locationName = locationName
            self.latitude = latitude
            self.longitude = longitude
            self.isPending = isPending
            self.status = status
            self.dayKey = dayKey ?? DayKey.make(for: date)
            self.source = source?.rawValue
            self.createdAt = Date()
            self.timeZoneIdentifier = timeZoneIdentifier
            self.locationCode = LocationKey.code(forName: locationName)
        }
    }

    /// A receipt, boarding pass, photo or note supporting where you were on a day.
    /// Linked by day key rather than a relationship, so it survives entries being edited or merged.
    @Model
    final class Evidence: Identifiable {
        var id: String?
        var dayKey: String?
        var title: String?
        var note: String?
        var fileName: String?
        /// Uniform type identifier of `data`, e.g. "public.jpeg".
        var contentType: String?
        @Attribute(.externalStorage) var data: Data?
        var createdAt: Date?

        init(dayKey: String, title: String, note: String? = nil, fileName: String? = nil, contentType: String? = nil, data: Data? = nil) {
            self.id = UUID().uuidString
            self.dayKey = dayKey
            self.title = title
            self.note = note
            self.fileName = fileName
            self.contentType = contentType
            self.data = data
            self.createdAt = Date()
        }
    }
}

enum ResidencyMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self] }

    // Additive changes only, so lightweight migration covers every step (and stays CloudKit-compatible).
    // Location codes are backfilled at startup instead, so entries arriving from other devices get them too.
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self)
        ]
    }
}

typealias ResidencyTracker = SchemaV3.ResidencyTracker
typealias Evidence = SchemaV3.Evidence

enum ModelStore {
    /// Opens the store with the migration plan. If the store's shape isn't one the plan knows
    /// (e.g. a development build), falls back to automatic migration rather than refusing to open.
    static func makeContainer(url: URL? = nil, cloudKit: Bool = true) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV3.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: cloudKit ? .automatic : .none)
        } else {
            configuration = ModelConfiguration(schema: schema, cloudKitDatabase: cloudKit ? .automatic : .none)
        }

        do {
            return try ModelContainer(for: schema, migrationPlan: ResidencyMigrationPlan.self, configurations: [configuration])
        } catch {
            FileLogger.shared.log("Store: Versioned migration failed (\(error)); using automatic migration.")
            return try ModelContainer(for: schema, configurations: [configuration])
        }
    }

    /// An empty in-memory store, for tests and UI testing.
    static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV3.self)
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
    }
}
