import Foundation

/// A calendar date taken from an availability key, without shifting for time zone.
public struct CalendarDay: Hashable, Sendable, Comparable, Identifiable {
    public let year: Int
    public let month: Int
    public let day: Int

    public var id: String { key }

    /// `yyyy-MM-dd`, the form the reservation API expects.
    public var key: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Reads `2027-05-28` from `2027-05-28T00:00:00Z` using the date prefix only.
    public static func parse(availabilityKey: String) -> CalendarDay? {
        let datePart = availabilityKey.split(separator: "T", maxSplits: 1).first.map(String.init) ?? availabilityKey
        let bits = datePart.split(separator: "-")
        guard bits.count == 3,
              let year = Int(bits[0]),
              let month = Int(bits[1]), (1 ... 12).contains(month),
              let day = Int(bits[2]), (1 ... 31).contains(day)
        else {
            return nil
        }
        return CalendarDay(year: year, month: month, day: day)
    }

    /// Today's year, month, and day in the Gregorian calendar.
    public static func today(calendar: Calendar = Calendar(identifier: .gregorian)) -> CalendarDay {
        let parts = calendar.dateComponents([.year, .month, .day], from: Date())
        return CalendarDay(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Noon on this calendar day, so daylight-saving transitions do not move the date.
    public func date(calendar: Calendar = Calendar(identifier: .gregorian)) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        return calendar.date(from: components)
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        if lhs.year != rhs.year {
            return lhs.year < rhs.year
        }
        if lhs.month != rhs.month {
            return lhs.month < rhs.month
        }
        return lhs.day < rhs.day
    }
}

/// How the website colors one availability status.
public enum SiteAvailability: String, Equatable, Hashable, Sendable {
    case available
    case reserved
    case notYetReleased
    case checkout
    case notReservable

    /// Reserved, not-yet-released, and checkout-only dates can start an email alert.
    public var isAlertable: Bool {
        self == .reserved || self == .notYetReleased || self == .checkout
    }

    public var label: String {
        switch self {
        case .available:
            return "Available"
        case .reserved:
            return "Reserved"
        case .notYetReleased:
            return "Not Yet Released"
        case .checkout:
            return "Checkout Only"
        case .notReservable:
            return "Not Reservable"
        }
    }

    /// Maps a Recreation.gov status string the same way the website does.
    public static func category(for status: String) -> SiteAvailability {
        switch status {
        case "Available", "Open":
            return .available
        case "Reserved":
            return .reserved
        case "NYR":
            return .notYetReleased
        case "Checkout":
            return .checkout
        case "Not Reservable", "Not Available", "Closed", "Not Available Cutoff":
            return .notReservable
        default:
            return status.isEmpty ? .notReservable : .reserved
        }
    }
}

/// One month of a campsite calendar.
public struct AvailabilityMonth: Equatable, Sendable, Identifiable {
    public let year: Int
    public let month: Int
    public let title: String
    public let dayCount: Int
    /// Blank cells before day 1 when the week starts on Sunday.
    public let leadingBlankCount: Int
    /// Day of month to the raw Recreation.gov status.
    public let statuses: [Int: String]

    public var id: String { "\(year)-\(month)" }

    public func status(on day: Int) -> String? {
        statuses[day]
    }

    public func category(on day: Int) -> SiteAvailability? {
        guard let status = statuses[day] else {
            return nil
        }
        return SiteAvailability.category(for: status)
    }
}

/// Availability for one campsite, from `GET /api/campsites/availability/:id`.
public struct CampsiteAvailability: Equatable, Sendable {
    public let days: [CalendarDay: String]

    public init(days: [CalendarDay: String]) {
        self.days = days
    }

    /// An empty payload means the site is first-come, first-served.
    public var isFirstComeFirstServed: Bool {
        days.isEmpty
    }

    /// Months that contain at least one dated status, oldest first.
    public func months(using calendar: Calendar = Calendar(identifier: .gregorian)) -> [AvailabilityMonth] {
        let grouped = Dictionary(grouping: days.keys) { day in
            "\(day.year)-\(day.month)"
        }
        return grouped.keys.sorted().compactMap { key in
            guard let sample = grouped[key]?.first else {
                return nil
            }
            let monthDays = grouped[key] ?? []
            var statuses: [Int: String] = [:]
            for day in monthDays {
                if let status = days[day] {
                    statuses[day.day] = status
                }
            }
            return AvailabilityMonth(
                year: sample.year,
                month: sample.month,
                title: monthTitle(year: sample.year, month: sample.month, calendar: calendar),
                dayCount: daysInMonth(year: sample.year, month: sample.month, calendar: calendar),
                leadingBlankCount: leadingBlanks(year: sample.year, month: sample.month, calendar: calendar),
                statuses: statuses
            )
        }
    }

    private func monthTitle(year: Int, month: Int, calendar: Calendar) -> String {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        components.hour = 12
        guard let date = calendar.date(from: components) else {
            return "\(month) \(year)"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    private func daysInMonth(year: Int, month: Int, calendar: Calendar) -> Int {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        guard let date = calendar.date(from: components),
              let range = calendar.range(of: .day, in: .month, for: date)
        else {
            return 30
        }
        return range.count
    }

    private func leadingBlanks(year: Int, month: Int, calendar: Calendar) -> Int {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        components.hour = 12
        guard let date = calendar.date(from: components) else {
            return 0
        }
        let weekday = calendar.component(.weekday, from: date)
        return max(0, weekday - 1)
    }
}

extension CampsiteAvailability: Decodable {
    private enum RootKey: String, CodingKey {
        case availability
    }

    private enum AvailabilityKey: String, CodingKey {
        case availabilities
    }

    public init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: RootKey.self)
        let availability = try root.nestedContainer(keyedBy: AvailabilityKey.self, forKey: .availability)
        let raw = try availability.decodeIfPresent([String: String].self, forKey: .availabilities) ?? [:]
        var parsed: [CalendarDay: String] = [:]
        for (key, status) in raw {
            if let day = CalendarDay.parse(availabilityKey: key) {
                parsed[day] = status
            }
        }
        days = parsed
    }
}

/// Email alert for one campsite, posted to `POST /api/reservations`.
public struct AvailabilityAlert: Equatable, Sendable {
    public var name: String
    public var email: String
    public var campsiteID: String
    public var campsiteName: String
    public var facilityID: String
    public var campsiteNumber: String
    public var startDate: String
    public var endDate: String

    public init(
        name: String,
        email: String,
        campsiteID: String,
        campsiteName: String,
        facilityID: String,
        campsiteNumber: String,
        startDate: String,
        endDate: String
    ) {
        self.name = name
        self.email = email
        self.campsiteID = campsiteID
        self.campsiteName = campsiteName
        self.facilityID = facilityID
        self.campsiteNumber = campsiteNumber
        self.startDate = startDate
        self.endDate = endDate
    }

    /// JSON body the ridb-backend reservation route validates.
    public func jsonBody() throws -> Data {
        try JSONEncoder().encode(Body(alert: self))
    }

    /// JSON body for `POST /api/reservations/bulk`.
    public static func bulkJSONBody(_ alerts: [AvailabilityAlert]) throws -> Data {
        struct Envelope: Encodable {
            let reservations: [Body]
        }
        return try JSONEncoder().encode(Envelope(reservations: alerts.map { Body(alert: $0) }))
    }

    private struct Body: Encodable {
        let name: String
        let emailAddress: String
        let campsiteID: String
        let campsiteName: String
        let facilityID: String
        let campsiteNumber: String
        let reservationStartDate: String
        let reservationEndDate: String
        let monitoringActive: Bool
        let attemptsMade: Int
        let successSent: Bool

        enum CodingKeys: String, CodingKey {
            case name
            case emailAddress = "email_address"
            case campsiteID = "campsite_id"
            case campsiteName = "campsite_name"
            case facilityID = "facility_id"
            case campsiteNumber = "campsite_number"
            case reservationStartDate = "reservation_start_date"
            case reservationEndDate = "reservation_end_date"
            case monitoringActive = "monitoring_active"
            case attemptsMade = "attempts_made"
            case successSent = "success_sent"
        }

        init(alert: AvailabilityAlert) {
            name = alert.name
            emailAddress = alert.email
            campsiteID = alert.campsiteID
            campsiteName = alert.campsiteName
            facilityID = alert.facilityID
            campsiteNumber = alert.campsiteNumber
            reservationStartDate = alert.startDate
            reservationEndDate = alert.endDate
            monitoringActive = true
            attemptsMade = 0
            successSent = false
        }
    }
}
