import XCTest
@testable import SKANMerge

final class PlistSourceDiffTests: XCTestCase {
    func testUnchangedSourceHasNoHighlights() {
        let lines = PlistSourceDiff.lines(original: "<dict>\n</dict>", result: "<dict>\n</dict>")
        XCTAssertTrue(lines.allSatisfy { $0.change == .unchanged })
        XCTAssertEqual(lines.compactMap(\.number), [1, 2])
    }

    func testReplacementShowsRemovedAndAddedLines() {
        let lines = PlistSourceDiff.lines(original: "<array/>", result: "<array>\n</array>")
        XCTAssertEqual(lines.filter { $0.change == .removed }.map(\.text), ["<array/>"])
        XCTAssertEqual(lines.filter { $0.change == .added }.map(\.text), ["<array>", "</array>"])
        XCTAssertEqual(lines.compactMap(\.number), [1, 2])
    }

    func testMergedPlistCanBeReconstructedFromDiff() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: ["SKAdNetworkItems": [
            ["SKAdNetworkIdentifier": "cstr6suwn9.skadnetwork"],
            ["SKAdNetworkIdentifier": "cstr6suwn9.skadnetwork"]
        ]], format: .xml, options: 0)
        let document = try PlistDocument(data: data)
        let original = document.preview(for: [])
        let result = document.preview(for: ["4dzt52r2t5.skadnetwork"])
        let lines = PlistSourceDiff.lines(original: original, result: result)
        XCTAssertEqual(lines.filter { $0.change != .removed }.map(\.text).joined(separator: "\n"), result)
        XCTAssertEqual(lines.filter { $0.change != .added }.map(\.text).joined(separator: "\n"), original)
        XCTAssertTrue(lines.contains { $0.change == .added && $0.text.contains("4dzt52r2t5") })
        XCTAssertTrue(PlistSourceDiff.lines(original: original, result: document.preview(for: [])).allSatisfy { $0.change == .unchanged })
    }
}
