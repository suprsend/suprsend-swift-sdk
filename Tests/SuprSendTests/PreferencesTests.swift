import Foundation
import Testing

@testable import SuprSend

struct PreferencesTests {

    @Test func getPreferencesLoadsDataAndKeepsItWhenRefetchFails() async throws {
        let fetches = Counter()
        let backend = MockBackend { request in
            guard Self.isPreferenceFetch(request) else { return .ok }
            return fetches.increment() == 1
                ? .json(Self.seedJSON)
                : .init(statusCode: 429, body: #"{"message":"Too many requests"}"#)
        }
        let client = await backend.identifiedClient()
        let preferences = client.user.preferences

        let first = await preferences.getPreferences()
        #expect(first.status == .success)
        let loaded = try #require(preferences.data)
        let marketing = try #require(Self.category("marketing", in: loaded))
        #expect(marketing.digestSchedule?.weekdays?.value == [.monday, .friday])
        #expect(marketing.digestSchedule?.time?.editPolicy == .editable)
        #expect(marketing.propertyList?.first?.value == .string("us"))
        #expect(marketing.propertyList?.first?.choices?.count == 2)

        let second = await preferences.getPreferences()
        #expect(second.status == .error)
        #expect(second.statusCode == 429)
        #expect(preferences.data === loaded)
    }

    @Test func rapidCategoryUpdatesAreDebouncedIntoOnePatch() async throws {
        let backend = MockBackend(handler: Self.server)
        let client = await backend.identifiedClient()
        let preferences = client.user.preferences
        _ = await preferences.getPreferences()
        let newsletter = try #require(Self.category("newsletter", in: preferences.data))
        let updates = Counter()
        client.emitter.on(.preferencesUpdated) { _ in updates.increment() }

        #expect(preferences.updateCategoryPreference(category: "newsletter", preference: .optOut).status == .success)
        #expect(newsletter.preference == .optOut)
        #expect(preferences.updateCategoryPreference(category: "newsletter", preference: .optIn).status == .success)
        #expect(newsletter.preference == .optIn)

        // Debounce is 1s.
        try await Task.sleep(nanoseconds: 1_500_000_000)

        let patches = backend.requests.filter { $0.httpMethod == "PATCH" }
        #expect(patches.count == 1)
        #expect(patches.first?.jsonBody?["preference"] as? String == "opt_in")
        #expect(Self.category("newsletter", in: preferences.data) === newsletter)
        #expect(newsletter.name == "newsletter (server)")
        #expect(backend.requests.filter(Self.isPreferenceFetch).count == 1)
        #expect(updates.value == 1)
    }

    @Test func channelUpdatesApplyLocallyAndSync() async throws {
        let backend = MockBackend(handler: Self.server)
        let client = await backend.identifiedClient()
        let preferences = client.user.preferences
        _ = await preferences.getPreferences()
        let data = try #require(preferences.data)
        let marketing = try #require(Self.category("marketing", in: data))

        let inCategory = preferences.updateChannelPreferenceInCategory(
            channel: "email", preference: .optOut, category: "marketing")
        let overall = preferences.updateOverallChannelPreference(channel: "email", preference: .required)

        #expect(inCategory.status == .success)
        #expect(overall.status == .success)
        #expect(marketing.channels?.first?.preference == .optOut)
        #expect(data.channelPreferences?.first?.isRestricted == true)

        try await Task.sleep(nanoseconds: 1_500_000_000)

        let patches = backend.requests.filter { $0.httpMethod == "PATCH" }
        #expect(patches.count == 2)
        let categoryPatch = patches.first { Self.endpoint($0) == "/category/marketing/" }
        #expect(categoryPatch?.jsonBody?["opt_out_channels"] as? [String] == ["email"])
        let channelPatch = patches.first { Self.endpoint($0) == "/channel_preference/" }
        let sent = channelPatch?.jsonBody?["channel_preferences"] as? [[String: Any]]
        #expect(sent?.first?["channel"] as? String == "email")
        #expect(sent?.first?["is_restricted"] as? Bool == true)
    }

    @Test func digestAndPropertiesUpdatesSendImmediatelyAndMerge() async throws {
        let backend = MockBackend(handler: Self.server)
        let client = await backend.identifiedClient()
        let preferences = client.user.preferences
        _ = await preferences.getPreferences()
        let marketing = try #require(Self.category("marketing", in: preferences.data))

        let digest = await preferences.updateDigestScheduleInCategory(
            category: "marketing", digestSchedule: .init(id: "weekly", time: "09:00", weekdays: [.monday]))
        let properties = await preferences.updatePropertiesInCategory(
            category: "marketing", properties: [.init(key: "region", value: .string("eu"))])

        #expect(digest.status == .success)
        #expect(digest.body?.name == "marketing (server)")
        #expect(properties.status == .success)
        #expect(marketing.name == "marketing (server)")
        #expect(backend.requests.filter(Self.isPreferenceFetch).count == 1)

        let bodies = backend.requests.filter { $0.httpMethod == "PATCH" }.compactMap(\.jsonBody)
        try #require(bodies.count == 2)
        let schedule = bodies[0]["digest_schedule"] as? [String: Any]
        #expect(schedule?["id"] as? String == "weekly")
        #expect(schedule?["time"] as? String == "09:00")
        #expect(schedule?["weekdays"] as? [String] == ["mo"])
        #expect(schedule?["dtstart"] == nil)
        let sent = bodies[1]["properties"] as? [[String: Any]]
        #expect(sent?.first?["key"] as? String == "region")
        #expect(sent?.first?["value"] as? String == "eu")
    }

    @Test func updatesValidateInput() async {
        let backend = MockBackend(handler: Self.server)
        let client = await backend.identifiedClient()
        let preferences = client.user.preferences

        let beforeFetch = preferences.updateCategoryPreference(category: "marketing", preference: .optOut)
        #expect(beforeFetch.error?.message == "Call getPreferences method before performing action")

        _ = await preferences.getPreferences()
        let sentBefore = backend.requests.count

        let emptyCategory = preferences.updateCategoryPreference(category: "", preference: .optOut)
        let emptyChannel = preferences.updateOverallChannelPreference(channel: "", preference: .all)
        let unknownCategory = await preferences.updateDigestScheduleInCategory(
            category: "missing", digestSchedule: .init(id: "daily"))

        #expect(emptyCategory.error?.message == "Category parameter is missing")
        #expect(emptyChannel.error?.message == "Channel parameter is missing")
        #expect(unknownCategory.error?.message == "Category not found")
        #expect(unknownCategory.error?.type == .validation)
        #expect(backend.requests.count == sentBefore)
    }

    @Test func resetCancelsPendingUpdatesAndClearsData() async throws {
        let backend = MockBackend(handler: Self.server)
        let client = await backend.identifiedClient()
        let preferences = client.user.preferences
        _ = await preferences.getPreferences()

        #expect(preferences.updateCategoryPreference(category: "newsletter", preference: .optOut).status == .success)
        preferences.reset()

        #expect(preferences.data == nil)
        #expect(preferences.preferenceArgs == nil)
        #expect(preferences.updateCategoryPreference(category: "newsletter", preference: .optOut).error?.type == .validation)

        try await Task.sleep(nanoseconds: 1_500_000_000)
        #expect(backend.requests.filter { $0.httpMethod == "PATCH" }.isEmpty)
    }

    @Test func fetchedTenantIsPinnedForUpdates() async throws {
        let backend = MockBackend(handler: Self.server)
        let client = await backend.identifiedClient(tenantId: "tenant-a")
        let preferences = client.user.preferences
        _ = await preferences.getPreferences()

        _ = await client.changeTenant(tenantId: "tenant-b")
        _ = await preferences.updateDigestScheduleInCategory(category: "marketing", digestSchedule: .init(id: "weekly"))

        let fetch = try #require(backend.requests.first(where: Self.isPreferenceFetch))
        let patch = try #require(backend.requests.first { $0.httpMethod == "PATCH" })
        #expect(fetch.queryValue("tenant_id") == "tenant-a")
        #expect(patch.queryValue("tenant_id") == "tenant-a")
    }

    @Test func readMethodsDecodeTheirBodies() async {
        let backend = MockBackend { request in
            switch Self.endpoint(request) {
            case "/category/":
                return .json(
                    #"{"meta":{"count":2,"limit":10,"offset":0},"results":["#
                        + Self.categoryJSON("marketing", name: "Marketing", preference: "opt_in") + ","
                        + Self.categoryJSON("newsletter", name: "Newsletter", preference: "opt_out") + "]}")
            case "/category/marketing/":
                return .json(Self.categoryJSON("marketing", name: "Marketing", preference: "opt_in"))
            case "/channel_preference/":
                return .json(#"{"channel_preferences":[{"channel":"email","is_restricted":true}]}"#)
            default:
                return .ok
            }
        }
        let client = await backend.identifiedClient()
        let preferences = client.user.preferences

        let categories = await preferences.getCategories()
        #expect(categories.body?.results.map(\.category) == ["marketing", "newsletter"])
        #expect(categories.body?.meta?.count == 2)

        let category = await preferences.getCategory(category: "marketing")
        #expect(category.body?.name == "Marketing")

        let channels = await preferences.getOverallChannelPreferences()
        #expect(channels.body?.channelPreferences?.first?.channel == "email")
        #expect(channels.body?.channelPreferences?.first?.isRestricted == true)
    }

    @Test func categoryReadsDigestSchedulesAndPropertiesAsTheServerSendsThem() throws {
        let category = try JSONDecoder().decode(
            SuprSend.Category.self, from: Data(Self.billingJSON(selected: "daily").utf8))

        // The option with a frequency this SDK doesn't know is skipped; the rest are kept.
        let options = try #require(category.digestScheduleOptions)
        #expect(options.map(\.id) == ["daily", "weekdays", "immediately"])
        #expect(options[0].isUserSelected)
        #expect(options[0].time?.editPolicy == .editable)
        #expect(options[0].time?.defaultValue == "01:00")
        #expect(options[0].time?.value == nil)
        #expect(options[1].weekdays?.defaultValue == [.monday, .tuesday, .wednesday, .thursday, .friday])
        #expect(options[2].frequency == .instantly)
        #expect(options[2].interval == 0)

        #expect(category.digestSchedule?.id == "daily")
        #expect(category.digestSchedule?.interval == 1)
        #expect(category.digestSchedule?.time?.value == "01:00")

        #expect(category.propertyList?.map(\.key) == ["threshold", "retries"])
        #expect(category.propertyList?.last?.defaultValue == .number(3))
    }

    // "" means "not set" for every field of a schedule, as in the Android SDK: it must not drop the option.
    @Test func emptyTextIsAnUnsetValueForEveryScheduleField() throws {
        let json = """
            {
              "name": "Billing", "category": "billing", "preference": "opt_in", "is_editable": true,
              "digest_schedule_options": {
                "options": [
                  {
                    "id": "monthly", "label": "Every month", "frequency": "monthly", "interval": 1,
                    "time": {"edit_policy": "editable", "default_value": "09:00", "value": ""},
                    "dtstart": {"edit_policy": "editable", "default_value": "2026-01-01T00:00:00Z", "value": ""},
                    "weekdays": {"edit_policy": "editable", "default_value": ["mo"], "value": ""},
                    "monthdays": {"edit_policy": "editable", "default_value": [{"pos": 1}], "value": ""},
                    "is_default": true, "is_user_selected": false
                  },
                  {
                    "id": "weekly", "label": "Every week", "frequency": "weekly", "interval": 1,
                    "weekdays": {"edit_policy": "editable", "default_value": ["mo"], "value": ["fr"]},
                    "is_default": false, "is_user_selected": true
                  }
                ]
              }
            }
            """
        let category = try JSONDecoder().decode(SuprSend.Category.self, from: Data(json.utf8))

        let options = try #require(category.digestScheduleOptions)
        #expect(options.map(\.id) == ["monthly", "weekly"])
        #expect(options[0].time?.value == nil)
        #expect(options[0].dtstart?.value == nil)
        #expect(options[0].weekdays?.value == nil)
        #expect(options[0].weekdays?.defaultValue == [.monday])
        #expect(options[0].monthdays?.value == nil)
        #expect(options[0].monthdays?.defaultValue == [MonthDay(pos: 1)])
        // A value the user did set is still read.
        #expect(options[1].weekdays?.value == [.friday])
    }

    // The React Native and Flutter SDKs pass this encoding on to their own parsers.
    @Test func encodedCategoryCarriesSchedulesAndPropertiesAsLists() throws {
        let category = try JSONDecoder().decode(
            SuprSend.Category.self, from: Data(Self.billingJSON(selected: "daily").utf8))

        let encoded = try JSONEncoder().encode(category)
        let json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let options = try #require(json["digest_schedule_options"] as? [[String: Any]])
        #expect(options.map { $0["id"] as? String } == ["daily", "weekdays", "immediately"])
        #expect(options[0]["interval"] as? Int == 1)
        #expect(options[2]["interval"] == nil)
        #expect((json["properties"] as? [[String: Any]])?.count == 2)

        let decodedAgain = try JSONDecoder().decode(SuprSend.Category.self, from: encoded)
        #expect(decodedAgain.digestScheduleOptions?.map(\.id) == ["daily", "weekdays", "immediately"])
        #expect(decodedAgain.digestSchedule?.time?.value == "01:00")
        #expect(decodedAgain.propertyList?.count == 2)
    }

    @Test func digestUpdateReplacesTheScheduleInEffect() async throws {
        let backend = MockBackend { request in
            switch (request.httpMethod, Self.endpoint(request)) {
            case ("GET", "/"):
                return .json(
                    #"{"sections":[{"name":"s","subcategories":["# + Self.billingJSON(selected: "daily") + "]}]}")
            case ("PATCH", "/category/billing/"):
                return .json(Self.billingJSON(selected: "immediately"))
            default:
                return .ok
            }
        }
        let client = await backend.identifiedClient()
        let preferences = client.user.preferences
        _ = await preferences.getPreferences()
        let billing = try #require(Self.category("billing", in: preferences.data))
        #expect(billing.digestSchedule?.id == "daily")

        let reply = await preferences.updateDigestScheduleInCategory(
            category: "billing", digestSchedule: .init(id: "immediately"))

        #expect(reply.status == .success)
        #expect(billing.digestSchedule?.id == "immediately")
        #expect(billing.digestScheduleOptions?.first(where: \.isUserSelected)?.id == "immediately")
    }

    // MARK: - Helpers

    // Serves the seed on fetch and echoes the requested preference back on category updates.
    private static func server(_ request: URLRequest) -> MockURLProtocol.Stub {
        switch (request.httpMethod, endpoint(request)) {
        case ("GET", "/"):
            return .json(seedJSON)
        case ("PATCH", let path?) where path.hasPrefix("/category/"):
            let slug = String(path.split(separator: "/")[1])
            let preference = request.jsonBody?["preference"] as? String ?? "opt_in"
            return .json(categoryJSON(slug, name: "\(slug) (server)", preference: preference))
        default:
            return .ok
        }
    }

    private static func endpoint(_ request: URLRequest) -> String? {
        guard let range = request.path.range(of: "/preference") else { return nil }
        return String(request.path[range.upperBound...])
    }

    private static func isPreferenceFetch(_ request: URLRequest) -> Bool {
        request.httpMethod == "GET" && endpoint(request) == "/"
    }

    private static func category(_ slug: String, in data: PreferenceData?) -> SuprSend.Category? {
        data?.sections?.flatMap { $0.subcategories ?? [] }.first { $0.category == slug }
    }

    private static func categoryJSON(_ slug: String, name: String, preference: String) -> String {
        """
        {"name":"\(name)","category":"\(slug)","preference":"\(preference)","is_editable":true,\
        "channels":[{"channel":"email","preference":"opt_in","is_editable":true}]}
        """
    }

    private static let marketingJSON = """
        {
          "name": "Marketing",
          "category": "marketing",
          "preference": "opt_in",
          "is_editable": true,
          "channels": [{"channel": "email", "preference": "opt_in", "is_editable": true}],
          "digest_schedule": {
            "id": "weekly",
            "label": "Weekly",
            "frequency": "weekly",
            "interval": 1,
            "weekdays": {"edit_policy": "editable", "default_value": ["mo"], "value": ["mo", "fr"]},
            "time": {"edit_policy": "editable", "default_value": "09:00", "value": "10:30"},
            "is_default": false,
            "is_user_selected": true
          },
          "properties": {
            "key": "region",
            "value": "us",
            "label": "Region",
            "edit_policy": "editable",
            "is_optional": false,
            "is_overridden": true,
            "value_type": "string_choice",
            "default_value": "eu",
            "choices": [{"label": "US", "value": "us"}, {"label": "EU", "value": "eu"}]
          }
        }
        """

    // A category in the shapes the server sends: the offered schedules wrapped in `options`, plain values in
    // `digest_schedule`, no `interval` on an `instantly` schedule, "" for an unset value, and `properties` as a list.
    private static func billingJSON(selected: String) -> String {
        let scheduleInEffect =
            selected == "immediately"
            ? """
                {"id": "immediately", "label": "Immediately", "frequency": "instantly",
                 "is_default": false, "is_user_selected": true}
                """
            : """
                {"id": "daily", "label": "Every day", "frequency": "daily", "interval": 1, "time": "01:00",
                 "is_default": true, "is_user_selected": true}
                """
        return """
            {
              "name": "Billing",
              "category": "billing",
              "preference": "opt_in",
              "is_editable": true,
              "channels": [{"channel": "email", "preference": "opt_in", "is_editable": true}],
              "digest_schedule_options": {
                "options": [
                  {
                    "id": "daily", "label": "Every day", "frequency": "daily", "interval": 1,
                    "time": {"edit_policy": "editable", "default_value": "01:00", "value": ""},
                    "is_default": true, "is_user_selected": \(selected == "daily")
                  },
                  {
                    "id": "weekdays", "label": "Weekdays", "frequency": "weekly_mo2fr", "interval": 1,
                    "time": {"edit_policy": "locked", "default_value": "00:00", "value": ""},
                    "weekdays": {
                      "edit_policy": "locked", "default_value": ["mo", "tu", "we", "th", "fr"], "value": null
                    },
                    "is_default": false, "is_user_selected": false
                  },
                  {
                    "id": "yearly", "label": "Every year", "frequency": "yearly", "interval": 1,
                    "is_default": false, "is_user_selected": false
                  },
                  {
                    "id": "immediately", "label": "Immediately", "frequency": "instantly",
                    "is_default": false, "is_user_selected": \(selected == "immediately")
                  }
                ]
              },
              "digest_schedule": \(scheduleInEffect),
              "properties": [
                {
                  "key": "threshold", "label": "Threshold", "value_type": "string", "default_value": "100",
                  "is_optional": false, "edit_policy": "editable", "is_overridden": false, "value": null
                },
                {
                  "key": "retries", "label": "", "value_type": "integer", "default_value": 3,
                  "is_optional": false, "edit_policy": "editable", "is_overridden": false, "value": null
                }
              ]
            }
            """
    }

    private static let seedJSON = """
        {
          "sections": [
            {
              "name": "s",
              "subcategories": [
                \(marketingJSON),
                \(categoryJSON("newsletter", name: "Newsletter", preference: "opt_in"))
              ]
            }
          ],
          "channel_preferences": [{"channel": "email", "is_restricted": false}]
        }
        """
}
