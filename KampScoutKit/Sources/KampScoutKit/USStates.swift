import Foundation

/// A US state or district, matching the codes the Kamp Scout API accepts.
public struct USState: Identifiable, Equatable, Sendable {
    public let code: String
    public let name: String

    public var id: String { code }

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }

    /// State code for a full name such as "Washington", including District of Columbia.
    public static func code(forStateName name: String) -> String? {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else {
            return nil
        }
        if lower == "district of columbia" || lower == "washington dc" || lower == "washington, d.c." {
            return "DC"
        }
        return all.first { $0.name.lowercased() == lower }?.code
    }

    /// Reads `US-WA` from a Nominatim `ISO3166-2-lvl4` value.
    public static func code(forISORegion region: String) -> String? {
        let upper = region.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard upper.hasPrefix("US-"), upper.count >= 5 else {
            return nil
        }
        let code = String(upper.dropFirst(3))
        guard all.contains(where: { $0.code == code }) else {
            return nil
        }
        return code
    }

    /// States offered by the campsite-checker web search form, in the same order.
    public static let all: [USState] = [
        USState(code: "AL", name: "Alabama"),
        USState(code: "AK", name: "Alaska"),
        USState(code: "AZ", name: "Arizona"),
        USState(code: "AR", name: "Arkansas"),
        USState(code: "CA", name: "California"),
        USState(code: "CO", name: "Colorado"),
        USState(code: "CT", name: "Connecticut"),
        USState(code: "DE", name: "Delaware"),
        USState(code: "FL", name: "Florida"),
        USState(code: "GA", name: "Georgia"),
        USState(code: "HI", name: "Hawaii"),
        USState(code: "ID", name: "Idaho"),
        USState(code: "IL", name: "Illinois"),
        USState(code: "IN", name: "Indiana"),
        USState(code: "IA", name: "Iowa"),
        USState(code: "KS", name: "Kansas"),
        USState(code: "KY", name: "Kentucky"),
        USState(code: "LA", name: "Louisiana"),
        USState(code: "ME", name: "Maine"),
        USState(code: "MD", name: "Maryland"),
        USState(code: "MA", name: "Massachusetts"),
        USState(code: "MI", name: "Michigan"),
        USState(code: "MN", name: "Minnesota"),
        USState(code: "MS", name: "Mississippi"),
        USState(code: "MO", name: "Missouri"),
        USState(code: "MT", name: "Montana"),
        USState(code: "NE", name: "Nebraska"),
        USState(code: "NV", name: "Nevada"),
        USState(code: "NH", name: "New Hampshire"),
        USState(code: "NJ", name: "New Jersey"),
        USState(code: "NM", name: "New Mexico"),
        USState(code: "NY", name: "New York"),
        USState(code: "NC", name: "North Carolina"),
        USState(code: "ND", name: "North Dakota"),
        USState(code: "OH", name: "Ohio"),
        USState(code: "OK", name: "Oklahoma"),
        USState(code: "OR", name: "Oregon"),
        USState(code: "PA", name: "Pennsylvania"),
        USState(code: "RI", name: "Rhode Island"),
        USState(code: "SC", name: "South Carolina"),
        USState(code: "SD", name: "South Dakota"),
        USState(code: "TN", name: "Tennessee"),
        USState(code: "TX", name: "Texas"),
        USState(code: "UT", name: "Utah"),
        USState(code: "VT", name: "Vermont"),
        USState(code: "VA", name: "Virginia"),
        USState(code: "WA", name: "Washington"),
        USState(code: "WV", name: "West Virginia"),
        USState(code: "WI", name: "Wisconsin"),
        USState(code: "WY", name: "Wyoming"),
        USState(code: "DC", name: "Washington DC"),
    ]
}
