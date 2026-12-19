import Foundation

struct SKAdNetworkIdentifierExtractor {
    // Consume complete XML string elements before scanning surrounding plain text.
    private static let tokens = try! NSRegularExpression(
        pattern: #"(?is)<string(?:\s[^>]*)?>(.*?)</string\s*>|(?<![^\s,;:"'()\[\]{}<>])([a-z0-9]+\.skadnetwork)(?=$|[\s,;"'()\[\]{}<>]|[.:](?=\s|$))"#
    )

    func extract(from rawText: String) -> [String] {
        if let json = try? JSONSerialization.jsonObject(with: Data(rawText.utf8), options: .fragmentsAllowed) {
            return identifiers(in: json)
        }
        // Mixed snippets may contain several roots or prose alongside XML.
        let text = rawText.replacingOccurrences(
            of: #"(?s)<!--.*?(?:-->|\z)"#, with: " ", options: .regularExpression
        )
        let range = NSRange(text.startIndex..., in: text)
        return Self.tokens.matches(in: text, range: range).compactMap { match in
            let group = match.range(at: 1).location == NSNotFound ? 2 : 1
            guard let range = Range(match.range(at: group), in: text) else { return nil }
            return completeValue(String(text[range]))
        }
    }

    private func completeValue(_ value: String) -> String? {
        let id = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard id.range(of: #"\A[a-z0-9]+\.skadnetwork\z"#, options: .regularExpression) != nil else { return nil }
        return id
    }

    private func identifiers(in value: Any) -> [String] {
        if let text = value as? String { return completeValue(text).map { [$0] } ?? [] }
        if let list = value as? [Any] { return list.flatMap { identifiers(in: $0) } }
        if let object = value as? [String: Any] {
            return object.keys.sorted().compactMap { object[$0] }.flatMap { identifiers(in: $0) }
        }
        return []
    }
}
