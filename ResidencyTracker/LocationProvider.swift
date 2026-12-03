import Foundation
import CoreLocation
import CoreMotion

protocol LocationProviderDelegate: AnyObject {
    func didUpdateLocation(_ location: CLLocation)
    func didUpdateMotion(_ stationary: Bool)
    func didFailWithError(_ error: Error)
}

protocol LocationProvider: AnyObject {
    var delegate: LocationProviderDelegate? { get set }
    /// Begins monitoring. Must be called once; nothing is monitored before this.
    func start()
    /// Requests a single fresh fix, delivered through the delegate.
    func requestLocation()
    func updateAccuracyForState(isForeground: Bool)
}

/// Residency is tracked at state/country granularity, so kilometer-level accuracy is enough.
/// This avoids running GPS continuously:
/// - Significant-change and visit monitoring relaunch the app after travel, even if it was terminated.
/// - Low-accuracy standard updates (cell/Wi-Fi) run in the foreground and background. In the background
///   there's no distance filter, so updates keep arriving while stationary and a new day is always recorded.
/// - One-shot `requestLocation()` calls cover the heartbeat and background tasks.
class CoreLocationProvider: NSObject, LocationProvider, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let motionManager = CMMotionActivityManager()
    weak var delegate: LocationProviderDelegate?

    /// Fixes less accurate than this can't reliably tell which side of a border you're on.
    private let maximumUsableAccuracy: CLLocationAccuracy = 5000

    /// Updates can arrive every few seconds in the background, so they're logged at most this often.
    private let updateLogInterval: TimeInterval = 10 * 60
    private var lastUpdateLogDate: Date = .distantPast

    override init() {
        super.init()
        manager.delegate = self
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        manager.activityType = .other
        // Start with background settings: a background relaunch never reports a scene-phase change,
        // while becoming active switches to foreground settings via updateAccuracyForState.
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.distanceFilter = kCLDistanceFilterNone
    }

    func start() {
        manager.requestAlwaysAuthorization()
        manager.allowsBackgroundLocationUpdates = true
        manager.startMonitoringSignificantLocationChanges()
        manager.startMonitoringVisits()
        manager.startUpdatingLocation()
        startMotionTracking()
        FileLogger.shared.log("LocationProvider: Monitoring started.")
    }

    private func startMotionTracking() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        motionManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity = activity else { return }
            self?.delegate?.didUpdateMotion(activity.stationary)
        }
    }

    func requestLocation() {
        manager.requestLocation()
    }

    func updateAccuracyForState(isForeground: Bool) {
        // Foreground: a bit more precision for the map. Background: the coarsest setting that
        // still distinguishes states (cell/Wi-Fi, mostly without GPS), with no distance filter so a
        // stationary phone still gets periodic updates and the first one after midnight records the new day.
        manager.desiredAccuracy = isForeground ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyThreeKilometers
        manager.distanceFilter = isForeground ? 500 : kCLDistanceFilterNone
        // Restart in case iOS stopped updates while the app was suspended or relaunched in the background.
        manager.startUpdatingLocation()
        FileLogger.shared.log("LocationProvider: Accuracy set for \(isForeground ? "foreground" : "background").")
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last(where: { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= maximumUsableAccuracy }) else {
            FileLogger.shared.log("LocationProvider: Ignoring update with unusable accuracy.")
            return
        }
        if Date().timeIntervalSince(lastUpdateLogDate) >= updateLogInterval {
            lastUpdateLogDate = Date()
            FileLogger.shared.log("LocationProvider: Update \(location.coordinate.latitude.coarseCoordinate), \(location.coordinate.longitude.coarseCoordinate) at \(location.timestamp)")
        }
        delegate?.didUpdateLocation(location)
    }

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        // A departure records the day you left; an arrival records the day you arrived.
        let eventDate = visit.departureDate != .distantFuture ? visit.departureDate : visit.arrivalDate
        guard eventDate != .distantPast else { return }
        let location = CLLocation(
            coordinate: visit.coordinate,
            altitude: 0,
            horizontalAccuracy: visit.horizontalAccuracy,
            verticalAccuracy: -1,
            timestamp: min(eventDate, Date())
        )
        FileLogger.shared.log("LocationProvider: Visit event at \(location.timestamp)")
        guard visit.horizontalAccuracy <= maximumUsableAccuracy else { return }
        delegate?.didUpdateLocation(location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // kCLErrorLocationUnknown is transient; Core Location keeps trying.
        if (error as? CLError)?.code == .locationUnknown { return }
        delegate?.didFailWithError(error)
    }
}
