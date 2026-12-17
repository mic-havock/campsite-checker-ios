import Foundation
import KampScoutKit

/// Shared checks for the alert and permit forms.
enum FormSupport {
    /// Same split the campsite alert form used: one @ and a dotted domain.
    static func isValidEmail(_ value: String) -> Bool {
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else {
            return false
        }
        let domain = String(parts[1])
        return domain.contains(".")
            && !domain.hasPrefix(".")
            && !domain.hasSuffix(".")
            && !domain.contains(" ")
    }

    /// `yyyy-MM-dd` for the date the person picked, in the Gregorian calendar.
    static func dayKey(from date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return CalendarDay(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1).key
    }

    /// Noon on a `yyyy-MM-dd` key, or today when the key cannot be parsed.
    static func date(from key: String) -> Date {
        CalendarDay.parse(availabilityKey: key)?.date() ?? Date()
    }

    /// Pulls the numeric permit id out of a Recreation.gov permit URL.
    static func permitID(from urlText: String) -> String? {
        guard let range = urlText.range(of: "/permits/") else {
            return nil
        }
        let digits = urlText[range.upperBound...].prefix { $0.isNumber }
        guard !digits.isEmpty else {
            return nil
        }
        return String(digits)
    }

    /// One month the campground grid can request.
    struct MonthChoice: Identifiable, Equatable {
        let year: Int
        let month: Int
        let title: String

        var id: String { "\(year)-\(month)" }

        var startISO: String {
            CampgroundMonth.monthStartISO(year: year, month: month)
        }
    }

    /// The current month and the following months, matching the website's 12-month picker.
    static func upcomingMonths(count: Int = 12, from date: Date = Date()) -> [MonthChoice] {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else {
            return []
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM yyyy"
        var results: [MonthChoice] = []
        for offset in 0 ..< count {
            var components = DateComponents()
            components.year = year
            components.month = month + offset
            components.day = 1
            guard let resolved = calendar.date(from: components) else {
                continue
            }
            let resolvedParts = calendar.dateComponents([.year, .month], from: resolved)
            guard let resolvedYear = resolvedParts.year, let resolvedMonth = resolvedParts.month else {
                continue
            }
            results.append(
                MonthChoice(
                    year: resolvedYear,
                    month: resolvedMonth,
                    title: formatter.string(from: resolved)
                )
            )
        }
        return results
    }
}
