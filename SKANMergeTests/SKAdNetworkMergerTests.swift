import XCTest
@testable import SKANMerge

final class SKAdNetworkMergerTests: XCTestCase {
    func testExtractorFindsIdentifiersInMixedText() {
        let rawText = """
        <string>cstr6suwn9.skadnetwork</string>
        plain text: 4dzt52r2t5.skadnetwork
        <div>not-an-id</div>
        """

        let identifiers = SKAdNetworkIdentifierExtractor().extract(from: rawText)

        XCTAssertEqual(
            identifiers,
            [
                "cstr6suwn9.skadnetwork",
                "4dzt52r2t5.skadnetwork",
            ]
        )
    }

    func testMergerRemovesDuplicatesAndSortsIdentifiers() {
        let snippets = [
            """
            <string>cstr6suwn9.skadnetwork</string>
            <string>4dzt52r2t5.skadnetwork</string>
            """,
            "cstr6suwn9.skadnetwork",
        ]

        let result = SKAdNetworkMerger().merge(snippets: snippets)

        XCTAssertEqual(
            result.identifiers,
            [
                "4dzt52r2t5.skadnetwork",
                "cstr6suwn9.skadnetwork",
            ]
        )
    }

    func testMergedXMLFragmentContainsExpectedStructure() {
        let result = MergedSKAdNetworkItems(
            identifiers: [
                "4dzt52r2t5.skadnetwork",
            ]
        )

        XCTAssertTrue(result.xmlFragment.contains("<key>SKAdNetworkItems</key>"))
        XCTAssertTrue(result.xmlFragment.contains("<key>SKAdNetworkIdentifier</key>"))
        XCTAssertTrue(result.xmlFragment.contains("<string>4dzt52r2t5.skadnetwork</string>"))
    }
}
