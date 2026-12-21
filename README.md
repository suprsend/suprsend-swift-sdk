# SuprSend Swift SDK

Install and initialize the SuprSend iOS Swift SDK in your mobile app to enable push, in-app inbox, preferences, and user identification features.

> **Warning**
> **`SuprSendSdk` is deprecated. Please migrate to `SuprSend` SDK**
>
> This documentation is for new version of iOS sdk. If you are using older version of sdk `SuprSendSdk` please refer [documentation](https://github.com/suprsend/SuprSend-iOS-SDK/tree/main/documentation)

Already using the SDK on `1.x`? See [Migrating to v2 from v1](doc/MIGRATION_GUIDE.md).

## Installation

There are two ways you can install SuprSend SDK into your app:

### Swift Package Manager (SPM)

In Xcode, go to File > AddPackages to add a new dependency.

In that search bar, add suprsend-swift-sdk project github url `https://github.com/suprsend/suprsend-swift-sdk` and keep the default version settings and click `Add Package` button.

In second dialog box, select your project's target from dropdown and click `Add Package` button.

> **Which product?** Add the `SuprSend` product and write `import SuprSend`. The `SuprSendSwift` product (from `2.1.2`) is the same SDK under the module name CocoaPods uses. Use it only for code that must build with both SPM and CocoaPods, and don't use the `SuprSend.` prefix there: write `SuprSendClient.shared` and `SuprSendSwift.Options` instead of `SuprSend.shared` and `SuprSend.Options`.
>
> Use the same package manager for your app and its Notification Service Extension. Mixing them can fail the build while linking, with errors like `Undefined symbol: SuprSend.SuprSendNotificationService`.

### Cocoapods

**For SDK version `1.1.0` onwards**, add the SDK to your Podfile using the GitHub source and run `pod install`:

```ruby
pod 'SuprSendSwift', :git => 'https://github.com/suprsend/suprsend-swift-sdk.git', :tag => '2.2.0'
```

**For SDK versions till `1.0.1`**, add the SuprSendSwift SDK to your Podfile as `pod "SuprSendSwift"` and run `pod install` to install the SDK.

## Integration

### Step 1: Create Client

Import SDK inside `AppDelegate.swift` and then initialize the SuprSend class inside `application(_:didFinishLaunchingWithOptions:)` method.

```swift
import SuprSend

SuprSend.shared.configure(publicKey: "YOUR_PUBLIC_API_KEY")
```

| Params         | Description                                                                                                                    |
| -------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| publicApiKey\* | This is public Key used to authenticate API calls to SuprSend. Get it in SuprSend dashboard **ApiKeys -> Public Keys** section |

### Step 2: Authenticate User

Authenticate user so that all the actions performed after authenticating will be w.r.t that user. This is mandatory step and need to be called before using any other method. This is usually performed after successful login and on reload of page to re-authenticate user.

```swift
await SuprSend.shared.identify(distinctID: "YOUR_USER_ID", userToken: userTokenData, tenantId: "TENANT_ID", options: AuthenticateOptions(refreshUserToken: {oldUserToken,tokenPayload in return refreshedUserToken()}));
```

| Properties       | Description                                                                                                                                                                                                                               |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| distinctId\*     | Unique identifier to identify a user across platform.                                                                                                                                                                                     |
| userToken        | Mandatory when enhanced security mode is on. This is ES256 JWT token generated in your server-side. Refer [docs](https://docs.suprsend.com/docs/client-authentication#enhanced-security-mode-with-signed-user-token) to create userToken. |
| tenantId         | Needed only when your workspace has multiple tenants/brands. Scopes the identified user's activity to that tenant. Its value must match `scope.tenant_id` in the `userToken` payload, else it raises a scoping error.                     |
| refreshUserToken | This function is called by SDK internally to get new userToken when existing token is expired or about to expire, before making any api call. The returned string is used as the new userToken.                                           |

**Returns:** `async -> APIResponse`

#### 2.1 Check if user is authenticated

This method will check if user is authenticated i.e. `distinctId` is attached to SuprSend instance. To check for userToken also pass checkUserToken flag true.

```swift
SuprSend.shared.isIdentified(checkUserToken: true)
```

### Step 3: Reset user

This will remove user data from SuprSend instance. This is usually called on logout action.

```swift
await SuprSend.shared.reset()
```

**Returns:** `async -> APIResponse`

## Change active tenant

Once a tenant is set in `identify`, all SDK calls (events, preferences, in-app feed) are scoped to the active tenant. Use the below method to switch the active tenant of identified user. This is meant for users whose `userToken` scopes multiple tenants (`scope.tenant_id` as an array) - identify once and switch between them without resetting the session.

```swift
let response = await SuprSend.shared.changeTenant(tenantId: "TENANT_ID", pushTokenAction: .none)
```

| Properties      | Description                                                                                                                                                                                                                        |
| --------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| tenantId        | Tenant to switch to. Used by subsequent events, preferences requests and newly initialized feeds. Must be one of the tenants scoped in `userToken`. Pass `nil` or an empty string to clear the active tenant, so later calls use the default tenant (from `2.2.0`). |
| pushTokenAction | What to do with the device's push token. `.none` (default) leaves it attached to the current tenant. `.copy` attaches it to the new tenant as well. `.move` detaches it from the current tenant and attaches it to the new tenant. |

**Returns:** `async -> APIResponse`

> **Note**
> Already running feed instances keep the tenant they were initialized with - re-initialize the feed to reflect the new tenant, and call `getPreferences` again to load the new tenant's data.
>
> With `.copy` or `.move`, if the device has no push token the tenant switch still succeeds. If attaching the token to the new tenant fails, the active tenant is restored (and re-attached for `.move`) and the error is returned.
>
> `changeTenant` is `async` from `2.1.0` onwards - call it with `await` (previously it was synchronous and returned nothing).

## Response Structure

```swift
struct APIResponse {
  /// The status of the response (success or error).
  public let status: ResponseStatus

  /// The HTTP status code associated with the response.
  public let statusCode: StatusCode?

  /// The JSON response body.
  public let body: ResponseBody?

  /// Any error that occurred during the request. {type: string, message: string}
  public let error: ResponseError?

}
```

Once the SDK is integrated, refer to the following guides to set up individual features:

- [APNS Push Integration](doc/APNS_PUSH_SETUP.md)
- [Events and User methods](doc/EVENTS_AND_USER_METHODS.md)
- [Preferences](doc/PREFERENCES.md)
- [InApp Feed (Headless)](doc/INBOX.md)
