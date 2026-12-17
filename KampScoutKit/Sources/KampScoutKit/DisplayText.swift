import Foundation

/// Title case used on the website for campsite types and equipment names.
public enum DisplayText {
    /// "STANDARD NONELECTRIC" becomes "Standard Nonelectric".
    /// Slashes and hyphens are capitalized on each side. AM, PM, and RV stay uppercase.
    public static func titleCase(_ value: String) -> String {
        let exceptions = ["AM", "PM", "RV"]
        return value
            .split(separator: " ", omittingEmptySubsequences: true)
            .map { word in
                let text = String(word)
                if exceptions.contains(text) {
                    return text
                }
                if text.contains("/") {
                    return titleCaseParts(text, separatedBy: "/")
                }
                if text.contains("-") {
                    return titleCaseParts(text, separatedBy: "-")
                }
                return capitalized(text)
            }
            .joined(separator: " ")
    }

    private static func titleCaseParts(_ value: String, separatedBy separator: Character) -> String {
        value.split(separator: separator, omittingEmptySubsequences: false)
            .map { capitalized(String($0)) }
            .joined(separator: String(separator))
    }

    private static func capitalized(_ value: String) -> String {
        guard let first = value.first else {
            return ""
        }
        return String(first).uppercased() + value.dropFirst().lowercased()
    }
}
