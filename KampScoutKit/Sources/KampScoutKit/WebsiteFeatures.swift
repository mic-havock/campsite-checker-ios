import Foundation

/// A US place from the same Nominatim search the website uses.
public struct PlaceSuggestion: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let latitude: Double
    public let longitude: Double
    /// US state code when Nominatim included one, so search can match the website.
    public let stateCode: String?

    public init(
        id: String,
        name: String,
        latitude: Double,
        longitude: Double,
        stateCode: String? = nil
    ) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.stateCode = stateCode
    }
}

/// One campsite row in a campground's monthly availability grid.
public struct CampgroundSiteMonth: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let site: String
    public let loop: String
    /// `yyyy-MM-dd` to the Recreation.gov status.
    public let statuses: [String: String]

    public init(id: String, site: String, loop: String, statuses: [String: String]) {
        self.id = id
        self.site = site
        self.loop = loop
        self.statuses = statuses
    }

    public func status(on day: String) -> String? {
        statuses[day]
    }

    /// True when every column is missing, closed, or not yet released.
    ///
    /// Matches the website's "Hide not reservable" filter, which treats NYR
    /// and a missing status the same as closed.
    public func isEntirelyNotReservable(on dates: [String]) -> Bool {
        guard !dates.isEmpty else {
            return false
        }
        return dates.allSatisfy { date in
            let category = SiteAvailability.category(for: statuses[date] ?? "")
            return category == .notReservable || category == .notYetReleased
        }
    }
}

/// `GET /api/campsites/:facilityId/availability?startDate=`.
public struct CampgroundMonth: Equatable, Sendable {
    public let sites: [CampgroundSiteMonth]

    public init(sites: [CampgroundSiteMonth]) {
        self.sites = sites
    }

    /// Sorted `yyyy-MM-dd` columns shared by the grid.
    public var dates: [String] {
        Array(Set(sites.flatMap { Array($0.statuses.keys) })).sorted()
    }

    /// No dated statuses means the campground is first-come, first-served.
    public var isFirstComeFirstServed: Bool {
        sites.allSatisfy { $0.statuses.isEmpty }
    }

    /// First day of a month as the ISO timestamp the API validates.
    public static func monthStartISO(year: Int, month: Int) -> String {
        String(format: "%04d-%02d-01T00:00:00.000Z", year, month)
    }
}

extension CampgroundMonth: Decodable {
    private struct Payload: Decodable {
        let campsites: [String: Site]?

        struct Site: Decodable {
            let campsiteID: FlexibleID?
            let site: String?
            let loop: String?
            let availabilities: [String: String]?

            enum CodingKeys: String, CodingKey {
                case campsiteID = "campsite_id"
                case site
                case loop
                case availabilities
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let payload = try Payload(from: decoder)
        let rows = payload.campsites ?? [:]
        sites = rows.map { key, value in
            var byDay: [String: String] = [:]
            for (raw, status) in value.availabilities ?? [:] {
                if let day = CalendarDay.parse(availabilityKey: raw) {
                    byDay[day.key] = status
                }
            }
            return CampgroundSiteMonth(
                id: value.campsiteID?.value ?? key,
                site: value.site ?? key,
                loop: value.loop ?? "",
                statuses: byDay
            )
        }
        .sorted { $0.site.localizedCaseInsensitiveCompare($1.site) == .orderedAscending }
    }
}

/// A wilderness permit from `GET /api/permits/catalog`.
public struct WildernessPermit: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let park: String
    public let summary: String
    public let recreationURL: URL?

    public init(id: String, name: String, park: String, summary: String, recreationURL: URL?) {
        self.id = id
        self.name = name
        self.park = park
        self.summary = summary
        self.recreationURL = recreationURL
    }
}

extension WildernessPermit: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case park
        case summary = "description"
        case recreationURL = "rec_gov_url"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(FlexibleID.self, forKey: .id).value
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        park = try container.decodeIfPresent(String.self, forKey: .park) ?? ""
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        if let raw = try container.decodeIfPresent(String.self, forKey: .recreationURL) {
            recreationURL = URL(string: raw)
        } else {
            recreationURL = nil
        }
    }
}

/// A camp or zone inside a permit.
public struct PermitDivision: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let summary: String

    public init(id: String, name: String, summary: String) {
        self.id = id
        self.name = name
        self.summary = summary
    }
}

extension PermitDivision: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case summary = "description"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(FlexibleID.self, forKey: .id).value
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? id
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
    }
}

/// An email watch for permit divisions.
public struct PermitWatch: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let permitName: String
    public let divisionIDs: [String]
    public let startDate: String
    public let endDate: String
    public let monitoringActive: Bool

    public init(
        id: String,
        permitName: String,
        divisionIDs: [String],
        startDate: String,
        endDate: String,
        monitoringActive: Bool
    ) {
        self.id = id
        self.permitName = permitName
        self.divisionIDs = divisionIDs
        self.startDate = startDate
        self.endDate = endDate
        self.monitoringActive = monitoringActive
    }
}

extension PermitWatch: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id
        case permitName = "permit_name"
        case divisionIDs = "division_ids"
        case startDate = "start_date"
        case endDate = "end_date"
        case monitoringActive = "monitoring_active"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(FlexibleID.self, forKey: .id).value
        permitName = try container.decodeIfPresent(String.self, forKey: .permitName) ?? ""
        divisionIDs = Self.stringList(container, key: .divisionIDs)
        startDate = String((try container.decodeIfPresent(String.self, forKey: .startDate) ?? "").prefix(10))
        endDate = String((try container.decodeIfPresent(String.self, forKey: .endDate) ?? "").prefix(10))
        monitoringActive = try container.decodeIfPresent(FlexibleBool.self, forKey: .monitoringActive)?.value ?? false
    }

    private static func stringList(
        _ container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) -> [String] {
        if let strings = try? container.decode([String].self, forKey: key) {
            return strings
        }
        if let identifiers = try? container.decode([FlexibleID].self, forKey: key) {
            return identifiers.map(\.value)
        }
        return []
    }
}

/// Body for `POST /api/permits/watches`.
public struct PermitWatchRequest: Equatable, Sendable {
    public var name: String
    public var email: String
    public var permitID: String
    public var permitName: String
    public var divisionIDs: [String]
    public var startDate: String
    public var endDate: String
    public var groupSize: Int?

    public init(
        name: String,
        email: String,
        permitID: String,
        permitName: String,
        divisionIDs: [String],
        startDate: String,
        endDate: String,
        groupSize: Int?
    ) {
        self.name = name
        self.email = email
        self.permitID = permitID
        self.permitName = permitName
        self.divisionIDs = divisionIDs
        self.startDate = startDate
        self.endDate = endDate
        self.groupSize = groupSize
    }

    public func jsonBody() throws -> Data {
        try JSONEncoder().encode(Body(request: self))
    }

    private struct Body: Encodable {
        let name: String
        let emailAddress: String
        let permitID: String
        let permitName: String
        let divisionIDs: [String]
        let startDate: String
        let endDate: String
        let groupSize: Int?

        enum CodingKeys: String, CodingKey {
            case name
            case emailAddress = "email_address"
            case permitID = "permit_id"
            case permitName = "permit_name"
            case divisionIDs = "division_ids"
            case startDate = "start_date"
            case endDate = "end_date"
            case groupSize = "group_size"
        }

        init(request: PermitWatchRequest) {
            name = request.name
            emailAddress = request.email
            permitID = request.permitID
            permitName = request.permitName
            divisionIDs = request.divisionIDs
            startDate = request.startDate
            endDate = request.endDate
            groupSize = request.groupSize
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(name, forKey: .name)
            try container.encode(emailAddress, forKey: .emailAddress)
            try container.encode(permitID, forKey: .permitID)
            try container.encode(permitName, forKey: .permitName)
            try container.encode(divisionIDs, forKey: .divisionIDs)
            try container.encode(startDate, forKey: .startDate)
            try container.encode(endDate, forKey: .endDate)
            if let groupSize {
                try container.encode(groupSize, forKey: .groupSize)
            }
        }
    }
}

/// A campsite email alert stored for one person.
public struct SavedAlert: Identifiable, Equatable, Hashable, Sendable {
    public let id: Int
    public let campsiteName: String
    public let campsiteNumber: String
    public let campsiteID: String
    public let facilityID: String
    public let startDate: String
    public let endDate: String
    public var monitoringActive: Bool
    public let userDeleted: Bool

    public init(
        id: Int,
        campsiteName: String,
        campsiteNumber: String,
        campsiteID: String,
        facilityID: String,
        startDate: String,
        endDate: String,
        monitoringActive: Bool,
        userDeleted: Bool
    ) {
        self.id = id
        self.campsiteName = campsiteName
        self.campsiteNumber = campsiteNumber
        self.campsiteID = campsiteID
        self.facilityID = facilityID
        self.startDate = startDate
        self.endDate = endDate
        self.monitoringActive = monitoringActive
        self.userDeleted = userDeleted
    }

    /// Site number when present, otherwise the stored campsite name.
    public var siteLabel: String {
        let number = campsiteNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        if !number.isEmpty {
            return number
        }
        return campsiteName
    }
}

extension SavedAlert: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id
        case campsiteName = "campsite_name"
        case campsiteNumber = "campsite_number"
        case campsiteID = "campsite_id"
        case facilityID = "facility_id"
        case startDate = "reservation_start_date"
        case endDate = "reservation_end_date"
        case monitoringActive = "monitoring_active"
        case userDeleted = "user_deleted"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let parsedID = Int(try container.decode(FlexibleID.self, forKey: .id).value) else {
            throw DecodingError.dataCorruptedError(
                forKey: .id,
                in: container,
                debugDescription: "Reservation id was not an integer."
            )
        }
        id = parsedID
        campsiteName = try container.decodeIfPresent(String.self, forKey: .campsiteName) ?? ""
        campsiteNumber = try container.decodeIfPresent(String.self, forKey: .campsiteNumber) ?? ""
        campsiteID = try container.decodeIfPresent(FlexibleID.self, forKey: .campsiteID)?.value ?? ""
        facilityID = try container.decodeIfPresent(FlexibleID.self, forKey: .facilityID)?.value ?? ""
        startDate = String((try container.decodeIfPresent(String.self, forKey: .startDate) ?? "").prefix(10))
        endDate = String((try container.decodeIfPresent(String.self, forKey: .endDate) ?? "").prefix(10))
        monitoringActive = try container.decodeIfPresent(FlexibleBool.self, forKey: .monitoringActive)?.value ?? false
        userDeleted = try container.decodeIfPresent(FlexibleBool.self, forKey: .userDeleted)?.value ?? false
    }
}

/// Counts shown above Manage Alerts. Comes from `GET /api/user/stats/active`.
public struct AlertStats: Equatable, Sendable {
    public let totalReservations: Int
    public let activeMonitoring: Int
    public let successfulNotifications: Int
    public let totalAttempts: Int

    public init(
        totalReservations: Int,
        activeMonitoring: Int,
        successfulNotifications: Int,
        totalAttempts: Int
    ) {
        self.totalReservations = totalReservations
        self.activeMonitoring = activeMonitoring
        self.successfulNotifications = successfulNotifications
        self.totalAttempts = totalAttempts
    }
}

extension AlertStats: Decodable {
    private enum EnvelopeKeys: String, CodingKey {
        case stats
    }

    private enum Keys: String, CodingKey {
        case totalReservations
        case activeMonitoring
        case successfulNotifications
        case totalAttempts
    }

    public init(from decoder: Decoder) throws {
        let envelope = try decoder.container(keyedBy: EnvelopeKeys.self)
        let stats = try envelope.nestedContainer(keyedBy: Keys.self, forKey: .stats)
        totalReservations = Self.intValue(stats, key: .totalReservations)
        activeMonitoring = Self.intValue(stats, key: .activeMonitoring)
        successfulNotifications = Self.intValue(stats, key: .successfulNotifications)
        totalAttempts = Self.intValue(stats, key: .totalAttempts)
    }

    private static func intValue(
        _ container: KeyedDecodingContainer<Keys>,
        key: Keys
    ) -> Int {
        if let value = try? container.decode(Int.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Double.self, forKey: key) {
            return Int(value)
        }
        if let value = try? container.decode(String.self, forKey: key), let parsed = Int(value) {
            return parsed
        }
        return 0
    }
}

/// List and loop filters from the campsite explorer.
public struct CampsiteListFilter: Equatable, Sendable {
    public var reservableOnly: Bool
    public var loops: Set<String>

    public init(reservableOnly: Bool = false, loops: Set<String> = []) {
        self.reservableOnly = reservableOnly
        self.loops = loops
    }

    public func matches(_ campsite: Campsite) -> Bool {
        if reservableOnly && !campsite.reservable {
            return false
        }
        if !loops.isEmpty {
            guard let loop = campsite.loop, loops.contains(loop) else {
                return false
            }
        }
        return true
    }
}
