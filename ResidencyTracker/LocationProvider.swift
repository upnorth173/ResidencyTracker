import Foundation
import CoreLocation
import CoreMotion

protocol LocationProviderDelegate: AnyObject {
    func didUpdateLocation(_ location: CLLocation, source: EntrySource)
    func didUpdateMotion(_ stationary: Bool)
    func didFailWithError(_ error: Error)
    func didChangeAuthorization(_ authorization: LocationAuthorization)
}

/// What the user has allowed, as far as recording residency days is concerned.
struct LocationAuthorization: Equatable {
    var status: CLAuthorizationStatus
    /// True when Precise Location is off; fixes are then too coarse to tell states apart.
    var isReducedAccuracy: Bool
}

protocol LocationProvider: AnyObject {
    var delegate: LocationProviderDelegate? { get set }
    var authorization: LocationAuthorization { get }
    /// Begins monitoring. Must be called once; nothing is monitored before this.
    /// Doesn't prompt for permission; monitoring takes effect once access is granted.
    func start()
    /// Shows the system location permission prompt if the user hasn't been asked yet.
    func requestAuthorization()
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

    private var hasStarted = false

    var authorization: LocationAuthorization {
        LocationAuthorization(status: manager.authorizationStatus, isReducedAccuracy: manager.accuracyAuthorization == .reducedAccuracy)
    }

    func start() {
        hasStarted = true
        startMotionTracking()
        beginMonitoringIfAuthorized()
    }

    func requestAuthorization() {
        // Shows the "While Using" prompt with a provisional upgrade to "Always".
        manager.requestAlwaysAuthorization()
    }

    private func beginMonitoringIfAuthorized() {
        let status = manager.authorizationStatus
        guard hasStarted, status == .authorizedAlways || status == .authorizedWhenInUse else { return }
        manager.allowsBackgroundLocationUpdates = true
        manager.startMonitoringSignificantLocationChanges()
        manager.startMonitoringVisits()
        manager.startUpdatingLocation()
        FileLogger.shared.log("LocationProvider: Monitoring started.")
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let authorization = authorization
        FileLogger.shared.log("LocationProvider: Authorization \(authorization.status.rawValue), reduced accuracy: \(authorization.isReducedAccuracy).")
        beginMonitoringIfAuthorized()
        delegate?.didChangeAuthorization(authorization)
    }

    private func startMotionTracking() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        motionManager.startActivityUpdates(to: .main) { [weak self] activity in
            // Low-confidence and "unknown" readings flicker between stationary and not, even with the
            // phone on a table, which turned into thousands of fix requests a day. Only clear readings count.
            guard let activity, !activity.unknown, activity.confidence != .low else { return }
            let isMoving = activity.walking || activity.running || activity.cycling || activity.automotive
            guard activity.stationary || isMoving else { return }
            self?.delegate?.didUpdateMotion(activity.stationary && !isMoving)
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
            // Expected when Precise Location is off; the dashboard warns about that case.
            FileLogger.shared.log("LocationProvider: Ignoring update with unusable accuracy.")
            return
        }
        if Date().timeIntervalSince(lastUpdateLogDate) >= updateLogInterval {
            lastUpdateLogDate = Date()
            FileLogger.shared.log("LocationProvider: Update \(location.coordinate.latitude.coarseCoordinate), \(location.coordinate.longitude.coarseCoordinate) at \(location.timestamp)")
        }
        delegate?.didUpdateLocation(location, source: .location)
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
        delegate?.didUpdateLocation(location, source: .visit)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // kCLErrorLocationUnknown is transient; Core Location keeps trying.
        if (error as? CLError)?.code == .locationUnknown { return }
        delegate?.didFailWithError(error)
    }
}
