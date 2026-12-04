import Foundation

/// Countries, named in the device language (the way the geocoder names them).
nonisolated enum Country {
    /// ISO region codes that aren't countries (the EU, the UN, ...) but appear in `Locale.Region.isoRegions`.
    private static let nonCountryCodes: Set<String> = ["EU", "EZ", "UN", "QO", "XA", "XB", "ZZ"]

    /// Two-letter codes for every country, except the US (tracked per state instead).
    static let codes: [String] = Locale.Region.isoRegions
        .map(\.identifier)
        .filter { $0.count == 2 && $0.allSatisfy(\.isLetter) && $0 != "US" && !nonCountryCodes.contains($0) }

    /// Country names in the device language, sorted.
    static let names: [String] = Array(Set(codes.compactMap(name(forCode:))))
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

    static func name(forCode code: String) -> String? {
        Locale.current.localizedString(forRegionCode: code)
    }

    /// Finds the region code for a country name in the device language or English.
    static func code(forName name: String) -> String? {
        codesByName[LocationKey.normalize(name)]
    }

    private static let codesByName: [String: String] = {
        var result: [String: String] = [:]
        let locales = [Locale.current, Locale(identifier: "en_US")]
        for code in codes {
            for name in locales.compactMap({ $0.localizedString(forRegionCode: code) }) {
                result[LocationKey.normalize(name)] = code
            }
        }
        return result
    }()
}

/// Every place an entry can be recorded in: US states first, then countries.
nonisolated enum LocationCatalog {
    static let allNames: [String] = USState.names + Country.names

    /// Default coordinates for a location, when known (US states only).
    static func coordinates(for name: String) -> (lat: Double, lon: Double)? {
        USState.coordinates(for: name)
    }
}

/// Language-independent identity for a location, used to group days.
/// States are "US-" plus their postal abbreviation (ISO 3166-2, e.g. "US-CA"); countries are
/// their ISO region code (e.g. "FR"). Names that are neither fall back to their normalized text.
nonisolated enum LocationKey {
    static func normalize(_ name: String?) -> String {
        (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The code for a state or country name, in the device language or English.
    static func code(forName name: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        if let state = USState.lookup(name) {
            return "US-\(state.abbreviation)"
        }
        return Country.code(forName: name)
    }

    /// The grouping key for a name: its code when known, otherwise the normalized name.
    static func key(forName name: String?) -> String {
        code(forName: name) ?? normalize(name)
    }

    /// The name to show for a key, in the device language.
    static func displayName(forKey key: String, fallback: String) -> String {
        if key.hasPrefix("US-"), let state = USState.lookup(String(key.dropFirst(3))) {
            return state.name
        }
        if key.count == 2, key == key.uppercased(), let name = Country.name(forCode: key) {
            return name
        }
        return fallback
    }
}
