import Foundation

public enum PreferenceOptions: String, Codable {
    /// Option to opt in for a preference
    case optIn = "opt_in"

    /// Option to opt out for a preference
    case optOut = "opt_out"

    public init(from decoder: Decoder) throws {
        let rawString = try decoder.singleValueContainer().decode(String.self)
        // An unknown value must not fail the whole preferences response; Android maps it to opt-out too.
        self = PreferenceOptions(rawValue: rawString.lowercased()) ?? .optOut
    }
}

public enum ChannelLevelPreferenceOptions: String, Codable {
    /// All channels are allowed
    case all = "all"

    /// Only required channels are allowed
    case required = "required"
}

/// Tags filter used when fetching/updating preferences.
///
/// Mirrors the web SDK's `tags: string | Dictionary` shape — pass either a
/// raw string or a dictionary that is serialised to JSON when sent as a
/// query parameter.
public enum PreferenceTags {
    case string(String)
    case dictionary([String: Any])
}

public class CategoryChannel: Codable {
    /// The name of the channel
    public let channel: String

    /// The preference for this category
    public var preference: PreferenceOptions

    /// Whether this category is editable or not
    public let isEditable: Bool
    
    enum CodingKeys: String, CodingKey {
        case channel
        case preference
        case isEditable = "is_editable"
    }
}

public class Category: Codable {
    /// The name of the category
    public internal(set) var name: String

    /// The category itself
    public let category: String

    /// A brief description of the category (optional)
    public internal(set) var description: String?

    /// The preference for this category
    public var preference: PreferenceOptions

    /// Whether this category is editable or not
    public internal(set) var isEditable: Bool

    /// An array of subcategories (optional)
    public internal(set) var channels: [CategoryChannel]?

    /// Digest schedule in effect for this category (optional). Its fields hold the values in effect:
    /// `defaultValue` and `value` are the same and `editPolicy` is nil.
    public internal(set) var digestSchedule: CategoryDigestSchedule?

    /// Digest schedules the user can choose from for this category (optional)
    public internal(set) var digestScheduleOptions: [CategoryDigestSchedule]?

    /// Custom properties configured for this category, one entry per property (optional)
    public internal(set) var propertyList: [CategoryProperties]?

    /// The first entry of ``propertyList``.
    @available(*, deprecated, message: "A category can have several properties: use propertyList")
    public var properties: CategoryProperties? { propertyList?.first }

    enum CodingKeys: String, CodingKey {
        case name
        case category
        case description
        case preference
        case isEditable = "is_editable"
        case channels
        case digestSchedule = "digest_schedule"
        case digestScheduleOptions = "digest_schedule_options"
        case propertyList = "properties"
    }

    public required init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        category = try container.decode(String.self, forKey: .category)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        preference = try container.decode(PreferenceOptions.self, forKey: .preference)
        isEditable = try container.decode(Bool.self, forKey: .isEditable)
        channels = try container.decodeIfPresent([CategoryChannel].self, forKey: .channels)
        // Lenient: an unexpected shape for these newer fields must not fail the whole preferences response.
        digestSchedule = try? container.decodeIfPresent(CategoryDigestSchedule.self, forKey: .digestSchedule)
        digestScheduleOptions = (try? container.decodeIfPresent(
            LenientList<CategoryDigestSchedule>.self, forKey: .digestScheduleOptions))?.items
        propertyList = (try? container.decodeIfPresent(
            LenientList<CategoryProperties>.self, forKey: .propertyList))?.items
    }

    func merge(from other: Category) {
        name = other.name
        preference = other.preference
        isEditable = other.isEditable
        // Like the web SDK's Object.assign: a field the reply omits keeps its current value.
        description = other.description ?? description
        channels = other.channels ?? channels
        digestSchedule = other.digestSchedule ?? digestSchedule
        digestScheduleOptions = other.digestScheduleOptions ?? digestScheduleOptions
        propertyList = other.propertyList ?? propertyList
    }
}

/// A list read from any of the shapes these fields arrive in. An entry that can't be read is skipped, so it
/// doesn't hide the others.
private struct LenientList<Item: Decodable>: Decodable {
    let items: [Item]

    private struct Entry: Decodable {
        let item: Item?

        init(from decoder: any Decoder) throws {
            item = try? Item(from: decoder)
        }
    }

    private enum WrapperKeys: String, CodingKey {
        case options
    }

    init(from decoder: any Decoder) throws {
        if let entries = try? [Entry](from: decoder) {
            // A plain list: `properties` from the server, and both fields as this SDK encodes them.
            items = entries.compactMap(\.item)
        } else if let wrapper = try? decoder.container(keyedBy: WrapperKeys.self), wrapper.contains(.options) {
            // `digest_schedule_options` from the server: {"options": [...]}.
            items = try wrapper.decode([Entry].self, forKey: .options).compactMap(\.item)
        } else {
            // A single object, the shape earlier SDK versions read `properties` in.
            items = [try Item(from: decoder)]
        }
    }
}

public enum DigestFrequency: String, Codable {
    case instantly, minutely, hourly, daily, weekly, monthly
    case weeklyMondayToFriday = "weekly_mo2fr"
}

public enum WeekDay: String, Codable {
    case sunday = "su", monday = "mo", tuesday = "tu", wednesday = "we"
    case thursday = "th", friday = "fr", saturday = "sa"
}

public enum EditPolicy: String, Codable {
    case locked, editable
}

public struct MonthDay: Codable, Equatable {
    /// 1-based position in the month; negative counts from the end
    public let pos: Int

    /// Weekdays the position applies to (optional)
    public let day: [WeekDay]?

    public init(pos: Int, day: [WeekDay]? = nil) {
        self.pos = pos
        self.day = day
    }
}

/// One editable field of a digest schedule: its default, the user's value, and whether it can be changed.
public struct DigestScheduleField<Value: Codable>: Codable {
    public let editPolicy: EditPolicy?
    public let defaultValue: Value
    public let value: Value?

    enum CodingKeys: String, CodingKey {
        case editPolicy = "edit_policy"
        case defaultValue = "default_value"
        case value
    }

    public init(from decoder: any Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            // The schedule in effect carries the plain value, e.g. "time": "01:00".
            let plain = try decoder.singleValueContainer().decode(Value.self)
            editPolicy = nil
            defaultValue = plain
            value = plain
            return
        }
        editPolicy = try container.decodeIfPresent(EditPolicy.self, forKey: .editPolicy)
        defaultValue = try container.decode(Value.self, forKey: .defaultValue)
        // The server sends "" for a value the user hasn't set. Checked before the value is read as its own
        // type, so it holds for the list fields too.
        if (try? container.decode(String.self, forKey: .value))?.isEmpty == true {
            value = nil
        } else {
            value = try container.decodeIfPresent(Value.self, forKey: .value)
        }
    }
}

public struct CategoryDigestSchedule: Codable {
    public let id: String
    public let label: String
    public let frequency: DigestFrequency
    /// Repeat interval in `frequency` units; 0 for `.instantly`, which has none.
    public var interval: Int { intervalIfAny ?? 0 }
    // Optional in storage so an `instantly` schedule can be read, and is encoded without the key again.
    private let intervalIfAny: Int?
    public let weekdays: DigestScheduleField<[WeekDay]>?
    public let monthdays: DigestScheduleField<[MonthDay]>?
    public let time: DigestScheduleField<String>?
    public let dtstart: DigestScheduleField<String>?
    public let isDefault: Bool
    public let isUserSelected: Bool

    enum CodingKeys: String, CodingKey {
        case id, label, frequency, weekdays, monthdays, time, dtstart
        case intervalIfAny = "interval"
        case isDefault = "is_default"
        case isUserSelected = "is_user_selected"
    }
}

public enum PropertyValueType: String, Codable {
    case integer, string
    case stringChoice = "string_choice"
    case listChoice = "list_choice"
    case stringDynamic = "string_dynamic"
    case listDynamic = "list_dynamic"
}

/// A category property value: a string, a number, or a list of strings.
public enum PropertyValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case list([String])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode([String].self) {
            self = .list(value)
        } else {
            throw DecodingError.typeMismatch(
                PropertyValue.self,
                .init(codingPath: decoder.codingPath, debugDescription: "Expected a string, number or list of strings"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .list(let value): try container.encode(value)
        }
    }
}

public struct ChoiceItem: Codable {
    public let label: String
    public let value: PropertyValue
}

public struct CategoryProperties: Codable {
    public let key: String
    public let value: PropertyValue?
    public let label: String
    public let editPolicy: EditPolicy
    public let isOptional: Bool
    public let isOverridden: Bool
    public let valueType: PropertyValueType
    public let dynamicChoicesKey: String?
    public let defaultValue: PropertyValue
    public let choices: [ChoiceItem]?

    enum CodingKeys: String, CodingKey {
        case key, value, label, choices
        case editPolicy = "edit_policy"
        case isOptional = "is_optional"
        case isOverridden = "is_overridden"
        case valueType = "value_type"
        case dynamicChoicesKey = "dynamic_choices_key"
        case defaultValue = "default_value"
    }
}

public class Section: Codable {
    /// The name of the section (optional)
    public let name: String?

    /// A brief description of the section (optional)
    public let description: String?

    /// An array of categories within this section (optional)
    public let subcategories: [Category]?
}

public class ChannelPreference: Codable {
    /// The name of the channel
    public let channel: String

    /// Whether this channel is restricted or not
    public var isRestricted: Bool
    
    enum CodingKeys: String, CodingKey {
        case channel
        case isRestricted = "is_restricted"
    }
}

public class PreferenceData: Codable {
    /// An array of sections within this preference data (optional)
    public let sections: [Section]?

    /// An array of channel preferences (optional)
    public let channelPreferences: [ChannelPreference]?
    
    enum CodingKeys: String, CodingKey {
        case sections
        case channelPreferences = "channel_preferences"
    }
}

public struct PreferenceAPIResponse: Response {
    /// The status of the API response
    public let status: ResponseStatus

    /// The HTTP status code of the API response (optional)
    public let statusCode: StatusCode?

    /// The body of the API response (optional)
    public let body: PreferenceData?

    /// An error message if any (optional)
    public let error: ResponseError?

    /// Initializes a `PreferenceAPIResponse` instance
    ///
    /// - Parameters:
    ///   - status: The status of the API response.
    ///   - statusCode: The HTTP status code of the API response (optional).
    ///   - body: The body of the API response (optional).
    ///   - error: An error message if any (optional).
    public init(
        status: ResponseStatus, statusCode: StatusCode?, body: PreferenceData?,
        error: ResponseError?
    ) {
        self.status = status
        self.statusCode = statusCode
        self.body = body
        self.error = error
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(ResponseStatus.self, forKey: .status) ?? .success
        self.statusCode = try container.decodeIfPresent(StatusCode.self, forKey: .statusCode)
        self.error = try container.decodeIfPresent(ResponseError.self, forKey: .error)
        
        self.body = try PreferenceData(from: decoder)
    }
}

/// The API response for a single preference category.
public struct CategoryAPIResponse: Response {
    /// The status of the API response
    public let status: ResponseStatus

    /// The HTTP status code of the API response (optional)
    public let statusCode: StatusCode?

    /// The category returned by the server (optional)
    public let body: Category?

    /// An error message if any (optional)
    public let error: ResponseError?

    /// Initializes a `CategoryAPIResponse` instance
    ///
    /// - Parameters:
    ///   - status: The status of the API response.
    ///   - statusCode: The HTTP status code of the API response (optional).
    ///   - body: The category returned by the server (optional).
    ///   - error: An error message if any (optional).
    public init(
        status: ResponseStatus, statusCode: StatusCode?, body: Category?,
        error: ResponseError?
    ) {
        self.status = status
        self.statusCode = statusCode
        self.body = body
        self.error = error
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(ResponseStatus.self, forKey: .status) ?? .success
        self.statusCode = try container.decodeIfPresent(StatusCode.self, forKey: .statusCode)
        self.error = try container.decodeIfPresent(ResponseError.self, forKey: .error)
        // Error replies aren't category-shaped and must still surface their `error`.
        self.body = try? Category(from: decoder)
    }
}

/// Pagination details returned with a page of categories.
public struct CategoriesMeta: Codable {
    /// Total number of categories (optional)
    public let count: Int?

    /// Maximum number of categories in this page (optional)
    public let limit: Int?

    /// Offset of the first category in this page (optional)
    public let offset: Int?
}

/// A page of preference categories.
public struct CategoriesData: Codable {
    /// Pagination details (optional)
    public let meta: CategoriesMeta?

    /// The categories in this page
    public let results: [Category]
}

/// The API response for a page of preference categories.
public struct CategoriesAPIResponse: Response {
    /// The status of the API response
    public let status: ResponseStatus

    /// The HTTP status code of the API response (optional)
    public let statusCode: StatusCode?

    /// The page of categories returned by the server (optional)
    public let body: CategoriesData?

    /// An error message if any (optional)
    public let error: ResponseError?

    /// Initializes a `CategoriesAPIResponse` instance
    ///
    /// - Parameters:
    ///   - status: The status of the API response.
    ///   - statusCode: The HTTP status code of the API response (optional).
    ///   - body: The page of categories returned by the server (optional).
    ///   - error: An error message if any (optional).
    public init(
        status: ResponseStatus, statusCode: StatusCode?, body: CategoriesData?,
        error: ResponseError?
    ) {
        self.status = status
        self.statusCode = statusCode
        self.body = body
        self.error = error
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(ResponseStatus.self, forKey: .status) ?? .success
        self.statusCode = try container.decodeIfPresent(StatusCode.self, forKey: .statusCode)
        self.error = try container.decodeIfPresent(ResponseError.self, forKey: .error)
        // Error replies aren't category-shaped and must still surface their `error`.
        self.body = try? CategoriesData(from: decoder)
    }
}

struct RequestPayload: Codable {
    let preference: PreferenceOptions

    let optOutChannels: [String]?

    enum CodingKeys: String, CodingKey {
        case preference

        case optOutChannels = "opt_out_channels"
    }
}

/// Digest schedule fields to apply to a category. Omitted fields are left unchanged.
public struct UpdateCategoryDigestSchedulePayload: Encodable {
    public let id: String
    public let time: String?
    public let dtstart: String?
    public let weekdays: [WeekDay]?
    public let monthdays: [MonthDay]?

    public init(
        id: String,
        time: String? = nil,
        dtstart: String? = nil,
        weekdays: [WeekDay]? = nil,
        monthdays: [MonthDay]? = nil
    ) {
        self.id = id
        self.time = time
        self.dtstart = dtstart
        self.weekdays = weekdays
        self.monthdays = monthdays
    }
}

/// A category property value to apply, keyed by ``CategoryProperties/key``.
public struct UpdateCategoryPropertyPayload: Encodable {
    public let key: String
    public let value: PropertyValue

    public init(key: String, value: PropertyValue) {
        self.key = key
        self.value = value
    }
}

struct DigestScheduleRequestPayload: Encodable {
    let digestSchedule: UpdateCategoryDigestSchedulePayload
    let preference: PreferenceOptions

    enum CodingKeys: String, CodingKey {
        case digestSchedule = "digest_schedule"
        case preference
    }
}

struct PropertiesRequestPayload: Encodable {
    let properties: [UpdateCategoryPropertyPayload]
    let preference: PreferenceOptions
}

struct ChannelRequestPayload: Codable {
    public let channelPreferences: [ChannelPreference]
    
    enum CodingKeys: String, CodingKey {
        
        case channelPreferences = "channel_preferences"
    }
}
