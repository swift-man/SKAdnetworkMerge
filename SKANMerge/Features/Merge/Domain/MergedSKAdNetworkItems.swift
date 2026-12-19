import Foundation

struct MergedSKAdNetworkItems: Equatable {
    let identifiers: [String]

    var xmlFragment: String {
        let body = identifiers.map { identifier in
            """
                <dict>
                    <key>SKAdNetworkIdentifier</key>
                    <string>\(identifier)</string>
                </dict>
            """
        }.joined(separator: "\n")

        if body.isEmpty {
            return """
            <key>SKAdNetworkItems</key>
            <array>
            </array>
            """
        }

        return """
        <key>SKAdNetworkItems</key>
        <array>
        \(body)
        </array>
        """
    }
}
