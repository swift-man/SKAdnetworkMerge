import XCTest
@testable import SKANMerge

final class PlistWorkspaceTests: XCTestCase {
    @MainActor
    func testQuitWarningOnlyIncludesUnsavedItems() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = PlistWorkspaceModel(store: CatalogStore(directory: directory))
        let delegate = WorkspaceAppDelegate()
        delegate.model = model
        XCTAssertNil(delegate.quitWarning)
        model.catalogDraft.input = "pending"
        let intro = "종료하면 다음 항목을 잃게 됩니다.\n"
        XCTAssertEqual(delegate.quitWarning, intro + "등록하지 않은 광고 목록")
        model.loadedDraft = model.catalogDraft
        XCTAssertNil(delegate.quitWarning)
        model.catalogDraft.sourceURL = "https://example.com"
        XCTAssertEqual(delegate.quitWarning, intro + "등록하지 않은 출처 URL")
        model.newFile()
        XCTAssertEqual(delegate.quitWarning, intro + "등록하지 않은 출처 URL\n저장하지 않은 파일 변경사항")
        model.loadedDraft = model.catalogDraft
        XCTAssertEqual(delegate.quitWarning, intro + "저장하지 않은 파일 변경사항")
        let text = MergeWorkspaceViewModel()
        delegate.textModel = text
        text.tabs[0].text = "draft"
        XCTAssertEqual(delegate.quitWarning, intro + "저장하지 않은 파일 변경사항\n텍스트 병합 입력")
    }

    @MainActor
    func testQuitProtectsUnselectedTextEvenWithoutValidIDs() async {
        let delegate = WorkspaceAppDelegate()
        let text = MergeWorkspaceViewModel()
        delegate.textModel = text
        text.tabs[0].text = "draft"
        text.addTab()
        XCTAssertFalse(text.hasMergedIdentifiers)
        XCTAssertEqual(delegate.quitWarning, "종료하면 다음 항목을 잃게 됩니다.\n텍스트 병합 입력")
        text.tabs[0].text = ""
        XCTAssertNil(delegate.quitWarning)
        text.tabs[0].text = " \n\t"
        XCTAssertNil(delegate.quitWarning)
    }

    func testConcurrentWritersOnlyCommitOnce() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let original = Data("original".utf8)
        try original.write(to: url)
        let winners = try await withThrowingTaskGroup(of: Data?.self) { group in
            for output in [Data("first".utf8), Data("second".utf8)] {
                group.addTask {
                    do {
                        try PlistFileWriter.write(output, to: url, original: original)
                        return output
                    } catch PlistEditError.changedOnDisk {
                        return nil
                    }
                }
            }
            var committed: [Data] = []
            for try await output in group {
                if let output { committed.append(output) }
            }
            return committed
        }
        XCTAssertEqual(winners, [try Data(contentsOf: url)])
    }

    @MainActor
    func testCloseBackgroundTabPreservesSelection() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = PlistWorkspaceModel(store: CatalogStore(directory: directory))
        XCTAssertEqual(model.catalog, .empty)
        XCTAssertTrue(model.logs.isEmpty)
        let data = try PropertyListSerialization.data(fromPropertyList: ["Name": "App"], format: .xml, options: 0)
        let first = try PlistDocument(data: data, url: URL(fileURLWithPath: "/tmp/first.plist"))
        model.documents = [first]
        model.newFile()
        let selected = try XCTUnwrap(model.selectedID)
        model.close(first)
        XCTAssertEqual(model.selectedID, selected)
        XCTAssertEqual(model.documents.count, 1)
    }

    @MainActor
    func testSelectionIsIndependentAndSavePreservesOriginalDuplicates() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let original: [String: Any] = ["SKAdNetworkItems": [
            ["SKAdNetworkIdentifier": "cstr6suwn9.skadnetwork", "Extra": "value"],
            ["SKAdNetworkIdentifier": "cstr6suwn9.skadnetwork"]
        ]]
        let url = directory.appendingPathComponent("Info.plist")
        try PropertyListSerialization.data(fromPropertyList: original, format: .xml, options: 0).write(to: url)
        let model = PlistWorkspaceModel(store: CatalogStore(directory: directory.appendingPathComponent("cache")))
        try model.install(AdCatalog(version: "test", entries: [
            CatalogEntry(id: "admob", sourceURL: "https://example.com", verifiedAt: "2026-09-10T00:00:00Z", identifiers: ["cstr6suwn9.skadnetwork", "4dzt52r2t5.skadnetwork"])
        ]))
        model.open(url)
        let first = try XCTUnwrap(model.current)
        model.selectSource("admob", enabled: true)
        XCTAssertEqual(model.additions(for: try XCTUnwrap(model.current)), ["4dzt52r2t5.skadnetwork"])
        model.newFile()
        XCTAssertEqual(model.current?.selectedSources, [])
        model.selectedID = first.id
        XCTAssertEqual(model.current?.selectedSources, ["admob"])
        model.save()
        let saved = try PlistDocument(data: Data(contentsOf: url))
        XCTAssertEqual(saved.existingItems.count, 3)
        XCTAssertEqual(saved.duplicateCount, 1)
        XCTAssertEqual(model.current?.selectedSources, [])
        XCTAssertTrue(model.logs.last?.message.contains("저장 완료") == true)
    }

    @MainActor
    func testExternalChangesAreNotOverwritten() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Info.plist")
        let initial = try PropertyListSerialization.data(fromPropertyList: ["Name": "old"], format: .xml, options: 0)
        try initial.write(to: url)
        let model = PlistWorkspaceModel(store: CatalogStore(directory: directory.appendingPathComponent("cache")))
        model.open(url)
        let external = try PropertyListSerialization.data(fromPropertyList: ["Name": "external"], format: .xml, options: 0)
        try external.write(to: url)
        model.save()
        XCTAssertEqual(try Data(contentsOf: url), external)
        XCTAssertEqual(model.logs.last?.isError, true)
        XCTAssertTrue(model.logs.last?.message.contains("기존 탭을 닫고 파일을 다시 열어") == true)
        model.open(url)
        XCTAssertEqual(model.current?.originalData, initial)
        model.closeCurrent()
        model.open(url)
        XCTAssertEqual(model.current?.originalData, external)
    }
}
