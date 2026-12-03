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
            geocodeCache.removeAll()
        }
        UserDefaults.standard.set(geocodeCache, forKey: cacheKeyUserDefaults)
    }

    func reverseGeocode(location: CLLocation) async -> String? {
        // ~1 km cells: small enough that a cell rarely straddles a state border.
        let cacheKey = String(format: "%.2f,%.2f", location.coordinate.latitude, location.coordinate.longitude)
        if let cached = geocodeCache[cacheKey] { return cached }

        do {
            guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
            let mapItems = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[MKMapItem], Error>) in
                request.getMapItems { mapItems, error in
                    if let error = error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: mapItems ?? [])
                    }
                }
            }

            guard let representations = mapItems.first?.addressRepresentations else { return nil }

            let locationName: String?
            // Compare the region code rather than the localized country name, which varies by device language.
            if representations.region == .unitedStates {
                let candidates = [
                    representations.cityWithContext(.full),
                    representations.fullAddress(includingRegion: false, singleLine: true)
                ]
                locationName = candidates.compactMap { $0 }.lazy.compactMap { USState.find(inAddress: $0) }.first?.name
            } else {
                // Outside the US, residency is tracked per country.
                locationName = representations.regionName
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
}
