import Foundation

/// A campground row from `GET /api/facilities`.
public struct Facility: Identifiable, Hashable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let typeDescription: String
    public let phone: String
    public let email: String
    public let latitude: Double?
    public let longitude: Double?
    public let descriptionHTML: String
    public let reservable: Bool
    public let primaryImageURL: URL?

    /// Description with tags removed, for labels and previews.
    public var plainDescription: String {
        HTMLText.plainText(from: descriptionHTML)
    }

    /// "latitude, longitude" when both coordinates are present.
    public var coordinateLabel: String? {
        guard let latitude, let longitude else {
            return nil
        }
        return String(format: "%.6f, %.6f", latitude, longitude)
    }

    public init(
        id: String,
        name: String,
        typeDescription: String,
        phone: String,
        email: String,
        latitude: Double?,
        longitude: Double?,
        descriptionHTML: String,
        reservable: Bool,
        primaryImageURL: URL?
    ) {
        self.id = id
        self.name = name
        self.typeDescription = typeDescription
        self.phone = phone
        self.email = email
        self.latitude = latitude
        self.longitude = longitude
        self.descriptionHTML = descriptionHTML
        self.reservable = reservable
        self.primaryImageURL = primaryImageURL
    }
}

extension Facility: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id = "FacilityID"
        case name = "FacilityName"
        case typeDescription = "FacilityTypeDescription"
        case phone = "FacilityPhone"
        case email = "FacilityEmail"
        case latitude = "FacilityLatitude"
        case longitude = "FacilityLongitude"
        case descriptionHTML = "FacilityDescription"
        case reservable = "Reservable"
        case media = "MEDIA"
    }

    private struct MediaItem: Decodable {
        let url: String?
        let isPrimary: Bool?

        enum CodingKeys: String, CodingKey {
            case url = "URL"
            case isPrimary = "IsPrimary"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(FlexibleID.self, forKey: .id).value
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        typeDescription = try container.decodeIfPresent(String.self, forKey: .typeDescription) ?? ""
        phone = try container.decodeIfPresent(String.self, forKey: .phone) ?? ""
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
        descriptionHTML = try container.decodeIfPresent(String.self, forKey: .descriptionHTML) ?? ""
        reservable = try container.decodeIfPresent(FlexibleBool.self, forKey: .reservable)?.value ?? false
        let media = try container.decodeIfPresent([MediaItem].self, forKey: .media) ?? []
        let chosen = media.first { $0.isPrimary == true } ?? media.first
        if let rawURL = chosen?.url, let url = URL(string: rawURL), !rawURL.isEmpty {
            primaryImageURL = url
        } else {
            primaryImageURL = nil
        }
    }
}

/// One campsite inside a facility, from `GET /api/facilities/:id/campsites`.
public struct Campsite: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let loop: String?
    public let facilityID: String?
    public let reservable: Bool

    /// Recreation.gov placeholder rows the website also hides.
    public var isDisplayable: Bool {
        !name.localizedCaseInsensitiveContains("Don't Use")
    }

    public init(
        id: String,
        name: String,
        loop: String?,
        facilityID: String?,
        reservable: Bool
    ) {
        self.id = id
        self.name = name
        self.loop = loop
        self.facilityID = facilityID
        self.reservable = reservable
    }

    /// "Site 12 - Loop A" when a loop name is present.
    public var listTitle: String {
        guard let loop, !loop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return name
        }
        return "\(name) - \(loop)"
    }
}

extension Campsite: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id = "CampsiteID"
        case name = "CampsiteName"
        case loop = "Loop"
        case facilityID = "FacilityID"
        case reservable = "CampsiteReservable"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(FlexibleID.self, forKey: .id).value
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        let rawLoop = try container.decodeIfPresent(String.self, forKey: .loop)
        if let rawLoop, !rawLoop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            loop = rawLoop
        } else {
            loop = nil
        }
        facilityID = try container.decodeIfPresent(FlexibleID.self, forKey: .facilityID)?.value
        reservable = try container.decodeIfPresent(FlexibleBool.self, forKey: .reservable)?.value ?? false
    }
}

/// Page of campgrounds plus the server's reported total.
public struct FacilitySearchPage: Equatable, Sendable {
    public let facilities: [Facility]
    public let totalCount: Int

    public init(facilities: [Facility], totalCount: Int) {
        self.facilities = facilities
        self.totalCount = totalCount
    }
}

/// Failures the app can show without exposing transport types.
public enum KampScoutError: Error, Equatable, Sendable {
    case invalidURL
    case invalidResponse
    case transport(String)
    case httpStatus(Int, message: String?)
    case decoding(String)

    public var userMessage: String {
        switch self {
        case .invalidURL:
            return "The API address is not a valid http or https URL."
        case .invalidResponse:
            return "The API returned a response the app could not read."
        case .transport(let message):
            return message
        case .httpStatus(let status, let message):
            if let message, !message.isEmpty {
                return message
            }
            return "The API returned status \(status)."
        case .decoding:
            return "The API returned data in an unexpected shape."
        }
    }
}

/// Keyword, state, and optional map center sent to facility search.
public struct FacilitySearchRequest: Equatable, Sendable {
    public var keyword: String
    public var stateCode: String
    public var latitude: Double?
    public var longitude: Double?
    public var radiusMiles: Double?
    public var limit: Int
    public var offset: Int

    public init(
        keyword: String,
        stateCode: String = "",
        latitude: Double? = nil,
        longitude: Double? = nil,
        radiusMiles: Double? = nil,
        limit: Int = 50,
        offset: Int = 0
    ) {
        self.keyword = keyword
        self.stateCode = stateCode
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMiles = radiusMiles
        self.limit = limit
        self.offset = offset
    }

    /// Builds `/facilities` on `baseURL`.
    ///
    /// When both coordinates are set, latitude and longitude are swapped in the
    /// query string. The website does the same because the API swaps them back
    /// before calling Recreation.gov.
    public func url(relativeTo baseURL: URL) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let basePath = components.path.hasSuffix("/")
            ? String(components.path.dropLast())
            : components.path
        components.path = "\(basePath)/facilities"

        let clampedLimit = min(50, max(1, limit))
        let clampedOffset = max(0, offset)
        var items = [
            URLQueryItem(name: "query", value: keyword),
            URLQueryItem(name: "state", value: stateCode),
            URLQueryItem(name: "limit", value: String(clampedLimit)),
            URLQueryItem(name: "offset", value: String(clampedOffset)),
            URLQueryItem(name: "sort", value: "ID"),
        ]

        if let latitude, let longitude {
            items.append(URLQueryItem(name: "latitude", value: String(longitude)))
            items.append(URLQueryItem(name: "longitude", value: String(latitude)))
            if let radiusMiles {
                items.append(URLQueryItem(name: "radius", value: String(radiusMiles)))
            }
        }

        components.queryItems = items
        return components.url
    }
}

struct FlexibleID: Decodable {
    let value: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self), !string.isEmpty {
            value = string
            return
        }
        if let int = try? container.decode(Int.self) {
            value = String(int)
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected a string or integer identifier."
        )
    }
}

struct FlexibleBool: Decodable {
    let value: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let bool = try? container.decode(Bool.self) {
            value = bool
            return
        }
        if let int = try? container.decode(Int.self) {
            value = int != 0
            return
        }
        if let string = try? container.decode(String.self) {
            value = ["y", "yes", "true", "1"].contains(string.lowercased())
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected a boolean, number, or yes/no string."
        )
    }
}
