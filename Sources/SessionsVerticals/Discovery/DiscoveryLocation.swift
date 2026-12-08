import CoreLocation
import Foundation

/// Where Discover ranks the feed around: a place the viewer picked, their
/// device's fix, or the edge's geo-IP guess. The web's `DiscoveryLocation`.
struct DiscoveryLocation: Codable, Sendable, Hashable {
    enum Source: String, Codable, Sendable {
        case chosen, detected, inferred
    }

    let latitude: Double
    let longitude: Double
    /// ISO 3166-1 alpha-2, the feed's country gate.
    let country: String?
    let label: String
    let source: Source

    /// The feed reruns only when this changes.
    var key: String { "\(latitude),\(longitude),\(country ?? "")" }

    static func isValid(latitude: Double?, longitude: Double?) -> Bool {
        guard let latitude, let longitude, latitude.isFinite, longitude.isFinite else { return false }
        return (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

/// The viewer's chosen or detected location, kept across launches like the
/// web's `sessions:discovery:near` local storage.
enum DiscoveryLocationStore {
    static let key = "discover.near"

    static func load(_ defaults: UserDefaults = .standard) -> DiscoveryLocation? {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(DiscoveryLocation.self, from: data),
              DiscoveryLocation.isValid(latitude: stored.latitude, longitude: stored.longitude)
        else { return nil }
        // Restored as chosen unless it was a device fix; the country is
        // normalised again in case an older build stored a name.
        return DiscoveryLocation(
            latitude: stored.latitude,
            longitude: stored.longitude,
            country: DiscoveryFormat.countryCode(stored.country),
            label: stored.label,
            source: stored.source == .detected ? .detected : .chosen
        )
    }

    static func save(_ location: DiscoveryLocation?, _ defaults: UserDefaults = .standard) {
        if let location, let data = try? JSONEncoder().encode(location) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// One coarse, when-in-use device fix, as the web asks the browser for one:
/// low accuracy, a 10 second timeout, and a fix up to 10 minutes old is fine.
@MainActor
final class DiscoveryLocator: NSObject, CLLocationManagerDelegate {
    enum Failure: Error {
        /// Location is off, or the viewer said no.
        case denied
        case unavailable
    }

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var timeout: Task<Void, Never>?

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.delegate = self
    }

    func locate() async throws -> CLLocation {
        if isAuthorized, let cached = manager.location, Date().timeIntervalSince(cached.timestamp) < 600 {
            return cached
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation?.resume(throwing: CancellationError())
            self.continuation = continuation
            switch manager.authorizationStatus {
            case .notDetermined:
                // The fix, and its timeout, start once the viewer answers
                // the prompt — however long they take to tap Allow.
                manager.requestWhenInUseAuthorization()
            case .denied, .restricted:
                finish(.failure(Failure.denied))
            default:
                requestFix()
            }
        }
    }

    private var isAuthorized: Bool {
        switch manager.authorizationStatus {
        case .notDetermined, .denied, .restricted: false
        default: true
        }
    }

    /// Asks for one fix and gives it 10 seconds, as the web does.
    private func requestFix() {
        manager.requestLocation()
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.finish(.failure(Failure.unavailable))
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        timeout?.cancel()
        timeout = nil
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }

    nonisolated func locationManagerDidChangeAuthorization(_: CLLocationManager) {
        MainActor.assumeIsolated {
            guard continuation != nil else { return }
            switch manager.authorizationStatus {
            case .notDetermined: break
            case .denied, .restricted: finish(.failure(Failure.denied))
            default: requestFix()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            if let location = locations.last { finish(.success(location)) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            let denied = (error as? CLError)?.code == .denied
            finish(.failure(denied ? Failure.denied : Failure.unavailable))
        }
    }
}
