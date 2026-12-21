import CoreLocation
import SuprSend

@MainActor
final class CurrentLocation: NSObject, CLLocationManagerDelegate {
    static let shared = CurrentLocation()

    struct Fix {
        let location: CLLocation
        let permission: LocationPermission
        let precision: String
    }

    enum Failure: LocalizedError {
        case denied
        case busy

        var errorDescription: String? {
            switch self {
            case .denied: return "Location permission denied"
            case .busy: return "Location request already running"
            }
        }
    }

    private let manager = CLLocationManager()
    private var authorization: CheckedContinuation<Void, Never>?
    private var pending: CheckedContinuation<CLLocation, Error>?

    private override init() {
        super.init()
        manager.delegate = self
    }

    func fetch() async throws -> Fix {
        guard pending == nil, authorization == nil else { throw Failure.busy }

        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                authorization = continuation
                manager.requestWhenInUseAuthorization()
            }
        }

        let permission: LocationPermission
        switch manager.authorizationStatus {
        case .authorizedAlways: permission = .always
        case .authorizedWhenInUse: permission = .whileUsing
        default: throw Failure.denied
        }

        let location = try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            manager.requestLocation()
        }

        return Fix(
            location: location,
            permission: permission,
            precision: manager.accuracyAuthorization == .fullAccuracy ? "fullAccuracy" : "reducedAccuracy"
        )
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard manager.authorizationStatus != .notDetermined else { return }
            authorization?.resume()
            authorization = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard let location = locations.last else { return }
            pending?.resume(returning: location)
            pending = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            pending?.resume(throwing: error)
            pending = nil
        }
    }
}
