import Foundation
import Testing

@testable import SuprSend

struct UserTests {

    @Test func propertyMethodsSendTheirOperators() async throws {
        let backend = MockBackend()
        let user = await backend.identifiedClient(tenantId: "tenant-a").user

        _ = await user.set(key: "plan", value: "pro")
        _ = await user.setOnce(key: "signup", value: "ios")
        _ = await user.increment(key: "logins", value: 1)
        _ = await user.append(key: "tags", value: "a")
        _ = await user.remove(key: "tags", value: "b")
        _ = await user.unset(key: "legacy")

        let events = backend.events
        try #require(events.count == 6)
        #expect(events[0]["$set"] as? [String: String] == ["plan": "pro"])
        #expect(events[1]["$set_once"] as? [String: String] == ["signup": "ios"])
        #expect(events[2]["$add"] as? [String: Double] == ["logins": 1])
        #expect(events[3]["$append"] as? [String: String] == ["tags": "a"])
        #expect(events[4]["$remove"] as? [String: String] == ["tags": "b"])
        #expect(events[5]["$unset"] as? [String] == ["legacy"])
        #expect(events.allSatisfy { $0["tenant_id"] as? String == "tenant-a" })
    }

    @Test func incrementKeepsFullPrecision() async throws {
        let backend = MockBackend()
        let user = await backend.identifiedClient().user

        // Values a 32-bit Float can't hold (it rounds them to 123456792 and 1234567.875).
        _ = await user.increment(key: "balance", value: 123456789)
        _ = await user.increment(properties: ["amount": 1234567.89])

        let events = backend.events
        try #require(events.count == 2)
        #expect(events[0]["$add"] as? [String: Int] == ["balance": 123456789])
        #expect(events[1]["$add"] as? [String: Double] == ["amount": 1234567.89])
    }

    @Test func reservedKeysAreDropped() async throws {
        let backend = MockBackend()
        let user = await backend.identifiedClient().user

        _ = await user.set(properties: ["name": "Ada", "$email": "ada@example.com", "ss_internal": 1])
        _ = await user.unset(keys: ["$email", "ss_internal", "name"])

        let events = backend.events
        try #require(events.count == 2)
        #expect(events[0]["$set"] as? [String: String] == ["name": "Ada"])
        #expect(events[1]["$unset"] as? [String] == ["name"])
    }

    @Test func channelMethodsValidateBeforeSending() async {
        let backend = MockBackend()
        let user = await backend.identifiedClient().user
        let sentBefore = backend.requests.count

        let email = await user.addEmail("not-an-email")
        let sms = await user.addSMS("14151231234")
        let whatsapp = await user.addWhatsapp("+0123")

        #expect(email.error?.type == .validation)
        #expect(sms.error?.type == .validation)
        #expect(whatsapp.error?.type == .validation)
        #expect(backend.requests.count == sentBefore)
    }

    @Test func addiOSPushRejectsBlankToken() async {
        let backend = MockBackend()
        let client = await backend.identifiedClient()
        let sentBefore = backend.requests.count

        for blank in ["", "   ", "\n"] {
            let response = await client.user.addiOSPush(blank)
            #expect(response.error?.type == .validation)
            #expect(response.error?.message == "APNs token is missing")
        }
        // A blank token must not become the device token identify and changeTenant attach.
        #expect(client.deviceToken == nil)
        #expect(backend.requests.count == sentBefore)
    }

    @Test func channelMethodsSendChannelKeys() async throws {
        let backend = MockBackend()
        let user = await backend.identifiedClient().user

        _ = await user.addEmail("ada@example.com")
        _ = await user.removeSMS("+14151231234")
        _ = await user.addiOSPush("device-token")
        _ = await user.setPreferredLanguage("en")

        let events = backend.events
        try #require(events.count == 4)
        #expect(events[0]["$append"] as? [String: String] == ["$email": "ada@example.com"])
        #expect(events[1]["$remove"] as? [String: String] == ["$sms": "+14151231234"])
        #expect(events[3]["$set"] as? [String: String] == ["$preferred_language": "en"])

        // Must be a JSON object; enum-keyed dictionaries encode as arrays before iOS 15.4.
        let push = try #require(events[2]["$append"] as? [String: Any])
        #expect(push["$iospush"] as? String == "device-token")
        #expect(push["$id_provider"] as? String == "apns")
        #expect(push["$device_id"] is String)
    }

    @Test func setLocationPostsToActiveTenant() async throws {
        let backend = MockBackend()
        let user = await backend.identifiedClient(distinctID: "team/ada", tenantId: "tenant a+b").user

        let response = await user.setLocation(
            lat: 12.9716,
            lng: 77.5946,
            accuracyMeters: 25,
            recordedAt: Date(timeIntervalSince1970: 1_700_000_000),
            permission: .whileUsing,
            precision: "fullAccuracy"
        )

        #expect(response.status == .success)
        let request = try #require(backend.requests.last)
        #expect(request.httpMethod == "POST")
        #expect(request.percentEncodedPath == "/v1/user/team%2Fada/location")
        #expect(request.percentEncodedQuery == "tenant_id=tenant%20a%2Bb")

        let body = try #require(request.jsonBody)
        #expect(body["lat"] as? Double == 12.9716)
        #expect(body["lng"] as? Double == 77.5946)
        #expect(body["accuracy_m"] as? Double == 25)
        #expect(body["recorded_at"] as? String == "2023-11-14T22:13:20.000Z")
        #expect(body["permission"] as? String == "while_using")
        #expect(body["precision"] as? String == "fullAccuracy")
        #expect(body["device_id"] is String)
        #expect(body["$insert_id"] is String)
        #expect(body["$time"] is NSNumber)
    }

    @Test func setLocationSendsGrantedAndPrecisionAsPassed() async throws {
        let backend = MockBackend()
        let user = await backend.identifiedClient().user

        _ = await user.setLocation(lat: 1, lng: 2, accuracyMeters: 3, permission: .granted, precision: "")
        _ = await user.setLocation(lat: 1, lng: 2, accuracyMeters: 3, permission: .granted, precision: "reducedAccuracy")

        let bodies = try backend.requests.suffix(2).map { try #require($0.jsonBody) }
        #expect(bodies.map { $0["permission"] as? String } == ["granted", "granted"])
        #expect(bodies.map { $0["precision"] as? String } == ["", "reducedAccuracy"])
    }

    @Test func setLocationOmitsTenantAndPermissionWhenNotSet() async throws {
        let backend = MockBackend()
        let user = await backend.identifiedClient(distinctID: "ada").user

        _ = await user.setLocation(lat: 0, lng: 0, accuracyMeters: 0)

        let request = try #require(backend.requests.last)
        // No tenant: tenant_id is left out.
        #expect(request.percentEncodedPath == "/v1/user/ada/location")
        #expect(request.percentEncodedQuery.isEmpty)

        let body = try #require(request.jsonBody)
        #expect(body["permission"] == nil)
        #expect(body["precision"] == nil)
        #expect((body["recorded_at"] as? String)?.isEmpty == false)
    }

    @Test func setLocationValidatesBeforeSending() async {
        let backend = MockBackend()
        let user = await backend.identifiedClient().user
        let sentBefore = backend.requests.count

        let responses = [
            await user.setLocation(lat: 91, lng: 0, accuracyMeters: 10),
            await user.setLocation(lat: 0, lng: -181, accuracyMeters: 10),
            await user.setLocation(lat: 0, lng: 0, accuracyMeters: -1),
            await user.setLocation(lat: .nan, lng: 0, accuracyMeters: 10),
            await user.setLocation(lat: 0, lng: 0, accuracyMeters: .infinity),
        ]

        #expect(responses.allSatisfy { $0.error?.type == .validation })
        #expect(backend.requests.count == sentBefore)
    }
}
