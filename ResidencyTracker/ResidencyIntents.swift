import AppIntents
import Foundation

/// A state or country, identified by its name (stable across launches and devices).
struct LocationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Location"
    static let defaultQuery = LocationEntityQuery()

    let id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)")
    }
}

struct LocationEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [LocationEntity] {
        identifiers.map(LocationEntity.init(id:))
    }

    /// Locations with days this year, most first.
    func suggestedEntities() async throws -> [LocationEntity] {
        (ResidencySnapshot.load()?.locations ?? []).map { LocationEntity(id: $0.name) }
    }

    func entities(matching string: String) async throws -> [LocationEntity] {
        let tracked = (ResidencySnapshot.load()?.locations ?? []).map(\.name)
        let names = tracked + LocationCatalog.allNames.filter { !tracked.contains($0) }
        return names.filter { $0.localizedStandardContains(string) }.map(LocationEntity.init(id:))
    }
}

/// Answers "How many days have I spent in <location> this year?"
struct DaysInLocationIntent: AppIntent {
    static let title: LocalizedStringResource = "Days in Location"
    static let description = IntentDescription("Tells you how many days you've spent in a state or country this year.")

    @Parameter(title: "Location")
    var location: LocationEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Days spent in \(\.$location)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Int> {
        guard let snapshot = ResidencySnapshot.load() else {
            return .result(value: 0, dialog: "Open Residency Tracker once so it can prepare your day counts.")
        }
        guard let stat = snapshot.location(withKey: LocationKey.key(forName: location.id), name: location.id) else {
            return .result(value: 0, dialog: "You have no days recorded in \(location.id) in \(String(snapshot.year)).")
        }
        return .result(
            value: stat.days,
            dialog: "You've spent \(stat.days) days in \(stat.name) (\(stat.periodLabel)). \(stat.statusText)."
        )
    }
}

struct ResidencyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DaysInLocationIntent(),
            phrases: [
                "How many days in \(\.$location) in \(.applicationName)",
                "Check my days in \(.applicationName)"
            ],
            shortTitle: "Days in Location",
            systemImageName: "calendar.badge.clock"
        )
    }
}
