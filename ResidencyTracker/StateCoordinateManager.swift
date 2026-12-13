import Foundation

/// Single source of truth for US states (plus DC): names, abbreviations and approximate center coordinates.
nonisolated struct USState: Sendable {
    let name: String
    let abbreviation: String
    let latitude: Double
    let longitude: Double

    static let all: [USState] = [
        USState(name: "Alabama", abbreviation: "AL", latitude: 32.3182, longitude: -86.9023),
        USState(name: "Alaska", abbreviation: "AK", latitude: 64.2008, longitude: -149.4937),
        USState(name: "Arizona", abbreviation: "AZ", latitude: 34.0489, longitude: -111.0937),
        USState(name: "Arkansas", abbreviation: "AR", latitude: 35.2010, longitude: -91.8318),
        USState(name: "California", abbreviation: "CA", latitude: 36.7783, longitude: -119.4179),
        USState(name: "Colorado", abbreviation: "CO", latitude: 39.5501, longitude: -105.7821),
        USState(name: "Connecticut", abbreviation: "CT", latitude: 41.6032, longitude: -73.0877),
        USState(name: "Delaware", abbreviation: "DE", latitude: 38.9108, longitude: -75.5277),
        USState(name: "District of Columbia", abbreviation: "DC", latitude: 38.9072, longitude: -77.0369),
        USState(name: "Florida", abbreviation: "FL", latitude: 27.6648, longitude: -81.5158),
        USState(name: "Georgia", abbreviation: "GA", latitude: 32.1656, longitude: -82.9001),
        USState(name: "Hawaii", abbreviation: "HI", latitude: 19.8968, longitude: -155.5828),
        USState(name: "Idaho", abbreviation: "ID", latitude: 44.0682, longitude: -114.7420),
        USState(name: "Illinois", abbreviation: "IL", latitude: 40.6331, longitude: -89.3985),
        USState(name: "Indiana", abbreviation: "IN", latitude: 40.5512, longitude: -85.6024),
        USState(name: "Iowa", abbreviation: "IA", latitude: 41.8780, longitude: -93.0977),
        USState(name: "Kansas", abbreviation: "KS", latitude: 39.0119, longitude: -98.4842),
        USState(name: "Kentucky", abbreviation: "KY", latitude: 37.8393, longitude: -84.2700),
        USState(name: "Louisiana", abbreviation: "LA", latitude: 30.9843, longitude: -91.9623),
        USState(name: "Maine", abbreviation: "ME", latitude: 45.2538, longitude: -69.4455),
        USState(name: "Maryland", abbreviation: "MD", latitude: 39.0458, longitude: -76.6413),
        USState(name: "Massachusetts", abbreviation: "MA", latitude: 42.4072, longitude: -71.3824),
        USState(name: "Michigan", abbreviation: "MI", latitude: 44.3148, longitude: -85.6024),
        USState(name: "Minnesota", abbreviation: "MN", latitude: 46.7296, longitude: -94.6859),
        USState(name: "Mississippi", abbreviation: "MS", latitude: 32.3547, longitude: -89.3985),
        USState(name: "Missouri", abbreviation: "MO", latitude: 37.9643, longitude: -91.8318),
        USState(name: "Montana", abbreviation: "MT", latitude: 46.8797, longitude: -110.3626),
        USState(name: "Nebraska", abbreviation: "NE", latitude: 41.4925, longitude: -99.9018),
        USState(name: "Nevada", abbreviation: "NV", latitude: 38.8026, longitude: -116.4194),
        USState(name: "New Hampshire", abbreviation: "NH", latitude: 43.1939, longitude: -71.5724),
        USState(name: "New Jersey", abbreviation: "NJ", latitude: 40.0583, longitude: -74.4057),
        USState(name: "New Mexico", abbreviation: "NM", latitude: 34.5199, longitude: -105.8701),
        USState(name: "New York", abbreviation: "NY", latitude: 43.2994, longitude: -74.2179),
        USState(name: "North Carolina", abbreviation: "NC", latitude: 35.7596, longitude: -79.0193),
        USState(name: "North Dakota", abbreviation: "ND", latitude: 47.5515, longitude: -101.0020),
        USState(name: "Ohio", abbreviation: "OH", latitude: 40.4173, longitude: -82.9071),
        USState(name: "Oklahoma", abbreviation: "OK", latitude: 35.4676, longitude: -97.5164),
        USState(name: "Oregon", abbreviation: "OR", latitude: 43.8041, longitude: -120.5542),
        USState(name: "Pennsylvania", abbreviation: "PA", latitude: 41.2033, longitude: -77.1945),
        USState(name: "Rhode Island", abbreviation: "RI", latitude: 41.5801, longitude: -71.4774),
        USState(name: "South Carolina", abbreviation: "SC", latitude: 33.8361, longitude: -81.1637),
        USState(name: "South Dakota", abbreviation: "SD", latitude: 43.9695, longitude: -99.9018),
        USState(name: "Tennessee", abbreviation: "TN", latitude: 35.5175, longitude: -86.5804),
        USState(name: "Texas", abbreviation: "TX", latitude: 31.9686, longitude: -99.9018),
        USState(name: "Utah", abbreviation: "UT", latitude: 39.3210, longitude: -111.0937),
        USState(name: "Vermont", abbreviation: "VT", latitude: 44.5588, longitude: -72.5778),
        USState(name: "Virginia", abbreviation: "VA", latitude: 37.4316, longitude: -78.6569),
        USState(name: "Washington", abbreviation: "WA", latitude: 47.7511, longitude: -120.7401),
        USState(name: "West Virginia", abbreviation: "WV", latitude: 38.5976, longitude: -80.4549),
        USState(name: "Wisconsin", abbreviation: "WI", latitude: 43.7844, longitude: -88.7879),
        USState(name: "Wyoming", abbreviation: "WY", latitude: 43.0760, longitude: -107.2903)
    ]

    static let names: [String] = all.map(\.name)

    /// Looks up a state by full name or abbreviation, case-insensitively.
    static func lookup(_ input: String) -> USState? {
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else { return nil }
        return all.first { $0.abbreviation == clean || $0.name.uppercased() == clean }
    }

    /// Finds a state in a formatted address such as "Cupertino, CA" or "1 Main St, Austin, TX 78701".
    /// Components are checked from the end, and postal codes are stripped before matching.
    static func find(inAddress address: String) -> USState? {
        let components = address.components(separatedBy: CharacterSet(charactersIn: ",\n"))
        for component in components.reversed() {
            if let state = lookup(component) { return state }
            let withoutDigits = component
                .components(separatedBy: .whitespaces)
                .filter { !$0.isEmpty && $0.rangeOfCharacter(from: .decimalDigits) == nil }
                .joined(separator: " ")
            if let state = lookup(withoutDigits) { return state }
        }
        return nil
    }

    /// Approximate center of the named state, or nil for anything that isn't a US state.
    static func coordinates(for name: String) -> (lat: Double, lon: Double)? {
        guard let state = lookup(name) else { return nil }
        return (state.latitude, state.longitude)
    }

    /// The state's time zone; for states spanning two, the one most residents live in.
    var timeZone: TimeZone? {
        Self.timeZoneIdentifiers[abbreviation].flatMap(TimeZone.init(identifier:))
    }

    private static let timeZoneIdentifiers: [String: String] = {
        var zones: [String: String] = [:]
        for code in ["CT", "DE", "DC", "FL", "GA", "KY", "ME", "MD", "MA", "NH", "NJ", "NY", "NC", "OH", "PA", "RI", "SC", "VT", "VA", "WV"] {
            zones[code] = "America/New_York"
        }
        for code in ["AL", "AR", "IL", "IA", "KS", "LA", "MN", "MS", "MO", "NE", "ND", "OK", "SD", "TN", "TX", "WI"] {
            zones[code] = "America/Chicago"
        }
        for code in ["CO", "MT", "NM", "UT", "WY"] {
            zones[code] = "America/Denver"
        }
        for code in ["CA", "NV", "OR", "WA"] {
            zones[code] = "America/Los_Angeles"
        }
        zones["IN"] = "America/Indiana/Indianapolis"
        zones["MI"] = "America/Detroit"
        zones["ID"] = "America/Boise"
        zones["AZ"] = "America/Phoenix"
        zones["AK"] = "America/Anchorage"
        zones["HI"] = "Pacific/Honolulu"
        return zones
    }()
}
