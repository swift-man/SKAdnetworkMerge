import XCTest
@testable import SKANMerge

final class SKAdNetworkMergerTests: XCTestCase {
    @MainActor
    func testCopyFeedbackTracksMergedContent() async {
        struct TestClipboard: PasteboardWriting { func copy(_ string: String) {} }
        let model = MergeWorkspaceViewModel(pasteboardService: TestClipboard())
        model.tabs[0].text = "cstr6suwn9.skadnetwork"
        model.copyMergedOutput()
        model.tabs[0].text += " cstr6suwn9.skadnetwork"
        XCTAssertFalse(model.copyFeedbackMessage.isEmpty)
        model.tabs[0].text += " 4dzt52r2t5.skadnetwork"
        XCTAssertTrue(model.copyFeedbackMessage.isEmpty)
    }

    func testTextMergeReportsInvalidLengthsWithoutChangingOutput() {
        let result = SKAdNetworkMerger().merge(snippets: [
            "short.skadnetwork cstr6suwn9.skadnetwork short.skadnetwork toolong1234.skadnetwork"
        ])
        XCTAssertEqual(result.invalidIdentifiers, ["short.skadnetwork", "toolong1234.skadnetwork"])
        XCTAssertEqual(result.identifiers.count, 3)
        XCTAssertTrue(result.xmlFragment.contains("<string>short.skadnetwork</string>"))
    }

    func testCommentsAndSentencePunctuation() {
        let extractor = SKAdNetworkIdentifierExtractor()
        let id = "cstr6suwn9.skadnetwork"
        let comment = "<!--\n<string>4dzt52r2t5.skadnetwork</string>\n-->"
        XCTAssertEqual(extractor.extract(from: comment), [])
        XCTAssertEqual(extractor.extract(from: "\(comment)<string>\(id)</string>"), [id])
        XCTAssertEqual(extractor.extract(from: "\(id). \(id): 설명 \(id).invalid"), [id, id])
        XCTAssertEqual(extractor.extract(from: "<string>\(id).</string>"), [])
    }

    func testRejectsPartialIdentifiersAcrossFormats() {
        let id = "cstr6suwn9.skadnetwork"
        let extractor = SKAdNetworkIdentifierExtractor()
        for bad in ["\(id).invalid", "bad-\(id)", "\(id)_extra", "https://\(id)"] {
            XCTAssertEqual(extractor.extract(from: "\(bad), \(id)"), [id])
            XCTAssertEqual(extractor.extract(from: "<string>\(bad)</string><string>\(id)</string>"), [id])
            XCTAssertEqual(extractor.extract(from: #"{"ids":["\#(bad)","\#(id)"]}"#), [id])
        }
    }

    @MainActor
    func testTabResultsFollowEditsAndRemoval() async {
        let model = MergeWorkspaceViewModel()
        model.tabs[0].text = "cstr6suwn9.skadnetwork"
        model.addTab()
        model.tabs[1].text = "cstr6suwn9.skadnetwork 4dzt52r2t5.skadnetwork"
        let removed = model.tabs[1].id
        XCTAssertEqual(model.identifierCount(for: removed), 2)
        XCTAssertEqual(model.mergedResult.identifiers.count, 2)
        model.removeSelectedTab()
        XCTAssertEqual(model.identifierCount(for: removed), 0)
        XCTAssertEqual(model.mergedResult.identifiers, ["cstr6suwn9.skadnetwork"])
    }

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
