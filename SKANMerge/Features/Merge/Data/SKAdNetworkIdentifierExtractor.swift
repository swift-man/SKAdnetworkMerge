import Foundation

struct SKAdNetworkIdentifierExtractor {
    private let expression = try! NSRegularExpression(
        pattern: #"(?i)(?<![A-Za-z0-9])([A-Za-z0-9]+\.skadnetwork)(?![A-Za-z0-9])"#
    )

    func extract(from rawText: String) -> [String] {
        let range = NSRange(rawText.startIndex..<rawText.endIndex, in: rawText)

        return expression.matches(in: rawText, range: range).compactMap { match in
            guard let identifierRange = Range(match.range(at: 1), in: rawText) else {
                return nil
            }

            return String(rawText[identifierRange]).lowercased()
        }
    }
}
