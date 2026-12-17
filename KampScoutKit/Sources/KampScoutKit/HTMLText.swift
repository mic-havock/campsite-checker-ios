import Foundation

/// Turns Recreation.gov HTML blurbs into plain text for native screens.
public enum HTMLText {
    /// Removes tags and common entities, keeping paragraph breaks.
    public static func plainText(from html: String) -> String {
        var withBreaks = html
        // Longer tokens first so "<br />" is not partially rewritten by "<br".
        // Opening tags get a break too: Recreation.gov writes "<h3>Natural Features"
        // directly after the previous sentence.
        let blockEndings = [
            "<br />", "<br/>", "<br>",
            "</h1>", "</h2>", "</h3>", "</h4>",
            "</p>", "</li>", "</div>",
            "<h1", "<h2", "<h3", "<h4",
            "<p", "<li", "<div",
        ]
        for ending in blockEndings {
            withBreaks = withBreaks.replacingOccurrences(
                of: ending,
                with: "\n",
                options: [.caseInsensitive]
            )
        }

        var stripped = ""
        var insideTag = false
        for character in withBreaks {
            if character == "<" {
                insideTag = true
                continue
            }
            if character == ">" {
                insideTag = false
                continue
            }
            if !insideTag {
                stripped.append(character)
            }
        }

        let entities = [
            "&nbsp;": " ",
            "&#160;": " ",
            "&amp;": "&",
            "&lt;": "<",
            "&gt;": ">",
            "&quot;": "\"",
            "&#39;": "'",
        ]
        for (entity, replacement) in entities {
            stripped = stripped.replacingOccurrences(of: entity, with: replacement)
        }

        let lines = stripped
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n\n")
    }
}
