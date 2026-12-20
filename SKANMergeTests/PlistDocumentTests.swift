import XCTest
@testable import SKANMerge

final class PlistDocumentTests: XCTestCase {
    func testLegacyConversionOnlyOnChange() throws {
        let data = Data("{ Name = App; }".utf8)
        let document = try PlistDocument(data: data)
        XCTAssertTrue(document.isLegacy)
        XCTAssertEqual(try document.output(for: []), data)
        let output = try document.output(for: [newID])
        XCTAssertTrue(output.starts(with: Data("<?xml".utf8)))
        XCTAssertEqual(try PlistDocument(data: output).existingIDs, [newID])
    }

    private let existingID = "cstr6suwn9.skadnetwork"
    private let newID = "4dzt52r2t5.skadnetwork"

    func testCaseVariantsPreserveOriginal() throws {
        let items = [existingID.uppercased(), existingID].map { ["SKAdNetworkIdentifier": $0] }
        let data = try PropertyListSerialization.data(fromPropertyList: ["SKAdNetworkItems": items], format: .xml, options: 0)
        let doc = try PlistDocument(data: data)
        XCTAssertEqual(doc.duplicateCount, 1)
        XCTAssertEqual(try doc.output(for: [existingID]), data)
        XCTAssertEqual(SKAdNetworkMerger().merge(snippets: ["CSTR6SUWN9.skadnetwork", existingID]).identifiers, [existingID])
    }

    func testMergePreservesDuplicateEntriesExtraKeysAndOtherSettings() throws {
        let root: [String: Any] = [
            "CFBundleName": "Original App",
            "Enabled": true,
            "SKAdNetworkItems": [
                ["SKAdNetworkIdentifier": existingID, "Custom": "keep"],
                ["SKAdNetworkIdentifier": existingID]
            ]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
        let document = try PlistDocument(data: data)
        let output = try document.output(for: [existingID, newID, newID])
        let decoded = try XCTUnwrap(PropertyListSerialization.propertyList(from: output, format: nil) as? [String: Any])
        let items = try XCTUnwrap(decoded["SKAdNetworkItems"] as? [[String: String]])
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[0]["Custom"], "keep")
        XCTAssertEqual(items[0]["SKAdNetworkIdentifier"], items[1]["SKAdNetworkIdentifier"])
        XCTAssertEqual(decoded["CFBundleName"] as? String, "Original App")
        XCTAssertEqual(decoded["Enabled"] as? Bool, true)
        XCTAssertEqual(document.duplicateCount, 1)
        XCTAssertEqual(document.additions(for: [existingID, newID]), [newID])
    }

    func testUncheckingAllRestoresExactOriginalBytes() throws {
        let data = Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><!-- comment --><key>Name</key><string>Keep</string></dict></plist>".utf8)
        let document = try PlistDocument(data: data)
        _ = try document.output(for: [newID])
        XCTAssertEqual(try document.output(for: []), data)
    }

    func testBinaryInputRemainsBinaryOnSave() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: ["Name": "App"], format: .binary, options: 0)
        let document = try PlistDocument(data: data)
        XCTAssertTrue(try document.output(for: [newID]).starts(with: Data("bplist".utf8)))
        XCTAssertTrue(document.preview(for: [newID]).contains("<plist"))
    }

    func testRejectsMalformedItemsInsteadOfOverwritingThem() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: ["SKAdNetworkItems": "wrong"], format: .xml, options: 0)
        XCTAssertThrowsError(try PlistDocument(data: data))
        XCTAssertThrowsError(try PlistDocument(data: Data("invalid".utf8)))
    }
}
