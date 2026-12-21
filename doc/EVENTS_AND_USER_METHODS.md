# Events and User methods

Track events and update user profiles from your iOS Swift app using SuprSend SDK methods to trigger workflows and sync user channels and attributes.

## Trigger Events

You can trigger events from client to SuprSend using `track` method. This can be used to trigger [event-based workflows](https://docs.suprsend.com/docs/trigger-workflow#event-based-trigger).

```swift
// syntax
await SuprSend.shared.track(event: String, properties: [String: Any]?, tenantId: String?)

// example
await SuprSend.shared.track(event: "test", properties: ["name": "john doe"])
```

| Properties | Description                                                                                                                                                                                                                                                                             |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| event\*    | Name of the event.                                                                                                                                                                                                                                                                      |
| properties | Event properties, used in the workflow triggered by this event.                                                                                                                                                                                                                         |
| tenantId   | Needed only when your workspace has multiple tenants/brands. Attributes this single event to that tenant. Defaults to the active tenant set in `identify` or [changeTenant](../README.md#change-active-tenant). Passing it here doesn't change the active tenant of the session. |

> **Warning**
> If you are passing `tenantId` in event (or have set it via `identify` / `changeTenant`), make sure that tenant is included in the `scope.tenant_id` key while creating [userToken](https://docs.suprsend.com/docs/client-authentication) passed during identifying user, else an error will be thrown due to scope mismatch.

**Returns:** `async -> APIResponse`

## Update User Profile

**Returns:** `async -> APIResponse`

### Update User channels

Set user channel related information using following methods. Its recommended to use SuprSend's Backend SDK's to set user channels instead of Client SDK's.

```swift
await SuprSend.shared.user.addEmail(String)
await SuprSend.shared.user.removeEmail(String)

// mobile should be as per E.164 standard: https://www.twilio.com/docs/glossary/what-e164
await SuprSend.shared.user.addSMS(String)
await SuprSend.shared.user.removeSMS(String)

// mobile should be as per E.164 standard
await SuprSend.shared.user.addWhatsapp(String)
await SuprSend.shared.user.removeWhatsapp(String)
```

### Update User properties

This is the list of available user update methods:

#### Set Timezone

This method will set users timezone. Timezone value should be in [IANA timezone format](https://timeapi.io/documentation/iana-timezones).

```swift
// syntax
await SuprSend.shared.user.setTimezone(String)

// example
await SuprSend.shared.user.setTimezone("America/Bogota");
```

#### Set Language

This method will set users preferred language. Language value should be in [ISO 639-1 Alpha-2 format](https://gist.github.com/jrnk/8eb57b065ea0b098d571).

```swift
// syntax
await SuprSend.shared.user.setPreferredLanguage(String)

// example
await SuprSend.shared.user.setPreferredLanguage("en");
```

#### Set Location

This method sends the user's current location to SuprSend. The location is recorded against the active tenant set in `identify` or [changeTenant](../README.md#change-active-tenant), or against the `default` tenant if none is set.

```swift
// syntax
await SuprSend.shared.user.setLocation(
    lat: Double,
    lng: Double,
    accuracyMeters: Double,
    recordedAt: Date = Date(),
    permission: LocationPermission? = nil,
    precision: String? = nil
)

// example, inside CLLocationManagerDelegate
func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let location = locations.last else { return }
    Task {
        await SuprSend.shared.user.setLocation(
            lat: location.coordinate.latitude,
            lng: location.coordinate.longitude,
            accuracyMeters: location.horizontalAccuracy,
            recordedAt: location.timestamp,
            permission: manager.authorizationStatus == .authorizedAlways ? .always : .whileUsing,
            precision: manager.accuracyAuthorization == .fullAccuracy ? "fullAccuracy" : "reducedAccuracy"
        )
    }
}
```

| Properties       | Description                                                                                                                                             |
| :--------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------ |
| lat\*            | Latitude, between -90 and 90.                                                                                                                           |
| lng\*            | Longitude, between -180 and 180.                                                                                                                        |
| accuracyMeters\* | Accuracy radius in meters, must be 0 or more. Locations with accuracy worse than 500 meters are accepted but dropped by SuprSend as low accuracy.       |
| recordedAt       | Time the location was captured. Defaults to the current time.                                                                                           |
| permission       | Location permission state: `.always`, `.whileUsing`, `.granted`, `.denied`, `.restricted`, `.prompt` or `.unknown`. Omitted from the request when not passed. |
| precision        | The location precision the user granted: as iOS reports it in `accuracyAuthorization`: `fullAccuracy` or `reducedAccuracy`. Sent as passed and not validated. Omitted from the request when not passed. |

> **Warning**
> If you are using a userToken, make sure the active tenant is included in the `scope.tenant_id` key while creating [userToken](https://docs.suprsend.com/docs/client-authentication#2-creating-signed-user-jwt-token), else an error will be thrown due to scope mismatch.

**Returns:** `async -> APIResponse`

#### Set

Set is used to set the custom user property or properties. If already property is already present value will be replaced.

```swift
// syntax
await SuprSend.shared.user.set(key: String, value: String)
await SuprSend.shared.user.set(properties: [String: Any])

// example
await SuprSend.shared.user.set(key: "name", value: "John Doe");
await SuprSend.shared.user.set(properties: ["name": "John Doe", "designation": "manager"]);
```

#### Unset

This method will remove user property. To remove channel pass `$email`, `$sms`, `$whatsapp`.

```swift
// syntax
await SuprSend.shared.user.unset(key: String)
await SuprSend.shared.user.unset(keys: [String])

// example
await SuprSend.shared.user.unset(key: "wishlist");
await SuprSend.shared.user.unset(keys: ["wishlist", "$email"]);
```

#### Append

This method will add a value to the list for a given property.

```swift
// syntax
await SuprSend.shared.user.append(key: String, value: String)
await SuprSend.shared.user.append(properties: [String: Any])

// example
await SuprSend.shared.user.append(key: "wishlist", value: "iphone12");
await SuprSend.shared.user.append(properties: ["wishlist": "iphone12", "cart": "Apple airpods"]);
```

#### Remove

This method will remove a value from the list for a given property.

```swift
// syntax
await SuprSend.shared.user.remove(key: String, value: String)
await SuprSend.shared.user.remove(properties: [String: Any])

// example
await SuprSend.shared.user.remove(key: "wishlist", value: "iphone12");
await SuprSend.shared.user.remove(properties: ["wishlist": "iphone12", "cart": "Apple airpods"]);
```

#### SetOnce

This method is similar to set method but values once set cannot be updated.

```swift
// syntax
await SuprSend.shared.user.setOnce(key: String, value: String)
await SuprSend.shared.user.setOnce(properties: [String: Any])

// example
await SuprSend.shared.user.setOnce(key: "DOB", value: "1991-10-02");
await SuprSend.shared.user.setOnce(properties: ["first_login": "2021-11-02", "DOB": "1991-10-02"]);
```

#### Increment

Add the given amount to an existing user property. If the user does not already have the associated property, the amount will be added to zero. To reduce a property, provide a negative number as the value. The amount can be any number type (`Int`, `Double`, `Float`, ...) and is sent at that type's full precision (before `2.2.0` it was rounded to `Float`, about 7 significant digits).

```swift
// syntax
await SuprSend.shared.user.increment(key: String, value: Number)            // Int, Double, Float, ...
await SuprSend.shared.user.increment(properties: [String: Number])

// example
await SuprSend.shared.user.increment(key: "login_count", value: 1);
await SuprSend.shared.user.increment(properties: ["login_count": 1, "order_count": 1]);
```

> **Note**
> Keys starting with `ss_` or `$` are reserved and will be ignored.
