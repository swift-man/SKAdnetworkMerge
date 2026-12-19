import XCTest
@testable import SKANMerge

final class PlistSourceDiffTests: XCTestCase {
    @MainActor
    func testNavigationAndSelectableSourceExcludeGutter() async throws {
        let data = try PropertyListSerialization.data(fromPropertyList: ["Name": "앱"], format: .xml, options: 0)
        let document = try PlistDocument(data: data)
        let ids = ["4dzt52r2t5.skadnetwork", "cstr6suwn9.skadnetwork"]
        let result = document.preview(for: ids)
        let lines = PlistSourceDiff.lines(original: document.preview(for: []), result: result)
        let targets = PlistSourceDiff.targets(in: lines)
        XCTAssertEqual(targets.count, 2)
        for (target, id) in zip(targets, ids) {
            XCTAssertTrue(lines[target].text.contains(id))
        }
        let view = SourceTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
        view.display(lines, target: targets.last)
        XCTAssertEqual(view.string, result)
        view.selectAll(nil)
        XCTAssertEqual(view.selectedRange().length, result.utf16.count)
    }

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
