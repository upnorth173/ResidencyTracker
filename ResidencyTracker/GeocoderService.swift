import Foundation
import CoreLocation
import MapKit

protocol GeocoderService {
    func reverseGeocode(location: CLLocation) async -> String?
}

class AppleGeocoderService: GeocoderService {
    private var geocodeCache: [String: String] = [:]
    private let cacheKeyUserDefaults = "com.residencytracker.geocodeCache"
    private let maxCacheEntries = 2000

    init() {
        if let savedCache = UserDefaults.standard.dictionary(forKey: cacheKeyUserDefaults) as? [String: String] {
            self.geocodeCache = savedCache
        }
    }

    private func saveCache() {
        if geocodeCache.count > maxCacheEntries {
            // Drop an arbitrary quarter rather than everything, so most familiar places stay cached.
            for key in Array(geocodeCache.keys.prefix(maxCacheEntries / 4)) {
                geocodeCache.removeValue(forKey: key)
            }
        }
        UserDefaults.standard.set(geocodeCache, forKey: cacheKeyUserDefaults)
    }

    func reverseGeocode(location: CLLocation) async -> String? {
        // ~1 km cells: small enough that a cell rarely straddles a state border.
        let cacheKey = String(format: "%.2f,%.2f", location.coordinate.latitude, location.coordinate.longitude)
        if let cached = geocodeCache[cacheKey] { return cached }

        do {
            guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
            // Map items aren't Sendable, so the name is worked out inside the callback and only the string crosses back.
            let locationName = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String?, Error>) in
                request.getMapItems { mapItems, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: mapItems?.first?.addressRepresentations.flatMap(Self.locationName(from:)))
                    }
                }
            }

            if let name = locationName {
                geocodeCache[cacheKey] = name
                saveCache()
            } else {
                FileLogger.shared.log("Geocoder: Could not determine a location name.")
            }
            return locationName
        } catch {
            FileLogger.shared.log("Geocoder: Reverse geocoding failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// The state (inside the US) or country (elsewhere) an address is in.
    private nonisolated static func locationName(from representations: MKAddressRepresentations) -> String? {
        // Compare the region code rather than the localized country name, which varies by device language.
        if representations.region == .unitedStates {
            let candidates = [
                representations.cityWithContext(.full),
                representations.fullAddress(includingRegion: false, singleLine: true)
            ]
            return candidates.compactMap { $0 }.lazy.compactMap { USState.find(inAddress: $0) }.first?.name
        }
        // Outside the US, residency is tracked per country. Name it from its region code,
        // so the name always maps back to the same code.
        return representations.region.flatMap { Country.name(forCode: $0.identifier) } ?? representations.regionName
    }
}
