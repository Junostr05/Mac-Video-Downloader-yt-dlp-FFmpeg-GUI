import Foundation

/// Pulls links out of pasted or dropped text.
enum LinkExtractor {
    static func links(in text: String) -> [String] {
        let strip = CharacterSet(charactersIn: "<>\"'()[]{},;").union(.whitespacesAndNewlines)
        var seen = Set<String>()
        return text
            .split(whereSeparator: \.isWhitespace)
            .flatMap { splitGlued(String($0)) }
            .map { $0.trimmingCharacters(in: strip) }
            .filter(isLink)
            .map { $0.contains("://") ? $0 : "https://" + $0 }
            .filter { seen.insert($0).inserted }
    }

    /// `https://a.com/1https://a.com/2` → two links.
    private static func splitGlued(_ token: String) -> [String] {
        let starts = token.ranges(of: /https?:\/\//.ignoresCase()).map(\.lowerBound)
        // A second scheme inside a query string (`?url=https://…`) is one link.
        let glued = starts.enumerated().filter { index, start in
            index == 0 || !"=&?".contains(token[token.index(before: start)])
        }.map(\.element)
        guard glued.count > 1 else { return [token] }
        return glued.enumerated().map { index, start in
            String(token[start..<(index + 1 < glued.count ? glued[index + 1] : token.endIndex)])
        }
    }

    static func isLink(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return lower.count > 8 }
        if lower.hasPrefix("www.") { return true }
        // Bare domains need a path, so "file.mp4" or "e.g." are not treated as links.
        return lower.wholeMatch(of: /[a-z0-9][a-z0-9\-]*(\.[a-z0-9\-]+)*\.[a-z]{2,}\/\S+/) != nil
    }
}
