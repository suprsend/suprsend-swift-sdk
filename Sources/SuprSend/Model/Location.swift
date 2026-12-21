import Foundation

/// The location permission state reported with
/// ``User/setLocation(lat:lng:accuracyMeters:recordedAt:permission:precision:)``.
/// Mirrors `permission` in suprsend-web-sdk.
public enum LocationPermission: String, Encodable {
    /// The app can use location at any time (`authorizedAlways`).
    case always
    /// The app can use location only while in use (`authorizedWhenInUse`).
    case whileUsing = "while_using"
    /// Location access is granted, without saying whether it is always or only while in use.
    case granted
    /// The user denied location access.
    case denied
    /// Location access is restricted, for example by parental controls.
    case restricted
    /// The user hasn't been asked yet (`notDetermined`).
    case prompt
    /// The permission state isn't known.
    case unknown
}

struct LocationPayload: Encodable {
    let lat: Double
    let lng: Double
    let accuracyMeters: Double
    let recordedAt: String
    let deviceID: String
    let insertID: String
    let time: Int64
    let permission: LocationPermission?
    let precision: String?

    enum CodingKeys: String, CodingKey {
        case lat
        case lng
        case accuracyMeters = "accuracy_m"
        case recordedAt = "recorded_at"
        case deviceID = "device_id"
        case insertID = "$insert_id"
        case time = "$time"
        case permission
        case precision
    }
}
