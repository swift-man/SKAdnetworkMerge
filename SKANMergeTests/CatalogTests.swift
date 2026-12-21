import XCTest
@testable import SKANMerge

final class CatalogTests: XCTestCase {
    @MainActor
    func testImportDoesNotOverwriteChangesDuringConfirmation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CatalogStore(directory: directory)
        let model = PlistWorkspaceModel(store: store)
        let local = AdCatalog(version: "1", entries: [entry("admob", identifiers: ["cstr6suwn9.skadnetwork"])])
        let updated = AdCatalog(version: "2", entries: [entry("applovin", identifiers: ["4dzt52r2t5.skadnetwork"])])
        try model.install(local, pending: ["admob"])
        try model.applyImport(.empty) { _ in
            do { try model.install(updated, pending: ["applovin"]) }
            catch { XCTFail(error.localizedDescription) }
            return true
        }
        XCTAssertEqual(model.catalog, updated)
        let cache = try store.loadCache()
        XCTAssertEqual(cache.catalog, updated)
        XCTAssertEqual(cache.pending, ["applovin"])
        XCTAssertEqual(model.logs.last?.isError, true)
    }

    @MainActor
    func testImportRequiresConfirmationBeforeLosingPendingEntries() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CatalogStore(directory: directory)
        let model = PlistWorkspaceModel(store: store)
        let local = AdCatalog(version: "1", entries: [
            entry("admob", identifiers: ["cstr6suwn9.skadnetwork"]),
            entry("applovin", identifiers: ["cstr6suwn9.skadnetwork"])
        ])
        try model.install(local, pending: ["admob", "applovin"])
        try model.applyImport(local) { _ in XCTFail("Unchanged entries"); return false }
        let incoming = AdCatalog(version: "2", entries: [
            entry("admob", identifiers: ["4dzt52r2t5.skadnetwork"])
        ])
        try model.applyImport(incoming) { changes in
            XCTAssertEqual(changes, ["변경: Google AdMob", "삭제: AppLovin"])
            return false
        }
        XCTAssertEqual(model.catalog, local)
        XCTAssertEqual(try store.loadCache().catalog, local)
        XCTAssertEqual(try store.loadCache().pending, ["admob", "applovin"])
        try model.applyImport(incoming) { _ in true }
        XCTAssertEqual(try store.loadCache().catalog, incoming)
        XCTAssertEqual(try store.loadCache().pending, ["admob"])
    }

    func testDraftDetectsURLAndInputChangesIndependently() {
        let loaded = CatalogDraft(input: "original", sourceURL: "https://example.com")
        var draft = loaded
        draft.sourceURL += "/new"
        XCTAssertNotEqual(draft, loaded)
        draft = loaded
        draft.input = ""
        XCTAssertNotEqual(draft, loaded)
        draft.input = loaded.input
        XCTAssertEqual(draft, loaded)
    }

    func testCollectionRequiresSameSourceAndBaseline() {
        let before = entry("admob", identifiers: ["cstr6suwn9.skadnetwork"])
        let after = entry("admob", identifiers: ["4dzt52r2t5.skadnetwork"])
        XCTAssertTrue(CatalogDraft.acceptsResponse(from: "admob", initial: before, selected: "admob", current: before))
        XCTAssertFalse(CatalogDraft.acceptsResponse(from: "admob", initial: before, selected: "admob", current: after))
        XCTAssertFalse(CatalogDraft.acceptsResponse(from: "admob", initial: nil, selected: "applovin", current: nil))
    }

    private func entry(_ id: String, identifiers: [String]) -> CatalogEntry {
        CatalogEntry(id: id, sourceURL: "https://example.com/official", verifiedAt: "2026-09-10T00:00:00Z", identifiers: identifiers)
    }

    func testOnlyLocalCacheRepairsSurroundingURLWhitespace() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = CatalogStore(directory: directory)
        let original = entry("admob", identifiers: ["cstr6suwn9.skadnetwork"])
        var catalog = AdCatalog(version: "1", entries: [original])
        catalog.entries[0].sourceURL += " \n"
        let data = try JSONEncoder().encode(catalog)
        XCTAssertThrowsError(try store.decode(data))
        try data.write(to: directory.appendingPathComponent("catalog.json"))
        XCTAssertEqual(try store.loadCache().catalog.entries, [original])
        XCTAssertEqual(try store.loadCache().pending, ["admob"])
        catalog.entries[0].sourceURL = "https://example.com/bad path"
        XCTAssertThrowsError(try catalog.validate())
    }

    @MainActor
    func testFailedCacheReadBlocksSyncAndLocalWrites() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("catalog.json")
        let original = Data(#"{"pending":["admob"],"catalog":null}"#.utf8)
        try original.write(to: url)
        let model = PlistWorkspaceModel(store: CatalogStore(directory: directory))
        XCTAssertTrue(model.isCatalogLocked)
        XCTAssertFalse(model.canSyncCatalog)
        await model.sync { _ in
            XCTFail("Unexpected fetch after cache read failure")
            return .empty
        }
        XCTAssertThrowsError(try model.verifySource(id: "admob", sourceURL: "https://example.com", text: "cstr6suwn9.skadnetwork"))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    @MainActor
    func testLegacyEscapingPreservesPendingEntriesAcrossSync() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = CatalogStore(directory: directory)
        var local = entry("admob", identifiers: ["cstr6suwn9.skadnetwork"])
        local.sourceURL = "https://example.com/old path"
        let cache = CatalogStore.Cache(catalog: AdCatalog(version: "1", entries: [local]), pending: ["admob"])
        try JSONEncoder().encode(cache).write(to: directory.appendingPathComponent("catalog.json"))
        let model = PlistWorkspaceModel(store: store)
        let remote = entry("admob", identifiers: ["4dzt52r2t5.skadnetwork"])
        await model.sync { _ in AdCatalog(version: "2", entries: [remote]) }
        local.sourceURL = "https://example.com/old%20path"
        let saved = try store.loadCache()
        XCTAssertEqual(saved.catalog.entries, [local])
        XCTAssertEqual(saved.pending, ["admob"])
        XCTAssertEqual(saved.catalog.version, "2")
    }

    @MainActor
    func testPendingEditsSurviveRestartUntilPublished() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CatalogStore(directory: directory)
        let initial = PlistWorkspaceModel(store: store)
        XCTAssertFalse(initial.isCatalogLocked)
        XCTAssertTrue(initial.canSyncCatalog)
        let local = "cstr6suwn9.skadnetwork"
        try initial.verifySource(id: "admob", sourceURL: " \nhttps://example.com \t", text: local)
        XCTAssertEqual(initial.catalog.entries.first?.sourceURL, "https://example.com")
        let model = PlistWorkspaceModel(store: store)
        let approved = model.catalog
        await model.sync { _ in .empty }
        XCTAssertEqual(model.catalog, approved)
        let remote = AdCatalog(version: "2", entries: [entry("admob", identifiers: ["4dzt52r2t5.skadnetwork"])])
        await model.sync { _ in remote }
        XCTAssertEqual(model.catalog.entries, approved.entries)
        let otherSource = AdCatalog(version: "3", entries: [entry("admob", identifiers: [local])])
        await model.sync { _ in otherSource }
        XCTAssertEqual(try store.loadCache().pending, ["admob"])
        var published = approved
        published.entries[0].verifiedAt = "2025-01-01T00:00:00Z"
        await model.sync { _ in published }
        XCTAssertEqual(model.catalog, published)
        XCTAssertTrue(try store.loadCache().pending.isEmpty)
        await model.sync { _ in remote }
        XCTAssertEqual(model.catalog, remote)
        await model.sync { _ in
            try model.install(approved)
            return remote
        }
        XCTAssertEqual(model.catalog, approved)
    }

    func testSharedIDRemainsWhenOneNetworkIsUnchecked() throws {
        let shared = "cstr6suwn9.skadnetwork"
        let unique = "4dzt52r2t5.skadnetwork"
        let catalog = AdCatalog(version: "1", entries: [entry("admob", identifiers: [shared, unique]), entry("applovin", identifiers: [shared])])
        try catalog.validate()
        XCTAssertEqual(catalog.identifiers(for: ["admob", "applovin"]).count, 2)
        XCTAssertEqual(catalog.identifiers(for: ["applovin"]), [shared])
        XCTAssertEqual(catalog.identifiers(for: []), [])
    }

    func testValidationRejectsUnreviewedUnknownAndMalformedEntries() {
        var valid = entry("admob", identifiers: ["cstr6suwn9.skadnetwork"])
        valid.verifiedAt = ""
        XCTAssertThrowsError(try AdCatalog(version: "1", entries: [valid]).validate())
        XCTAssertThrowsError(try AdCatalog(version: "1", entries: [entry("unknown", identifiers: ["cstr6suwn9.skadnetwork"])]).validate())
        XCTAssertThrowsError(try AdCatalog(version: "1", entries: [entry("admob", identifiers: ["bad.skadnetwork"])]).validate())
        XCTAssertThrowsError(try AdCatalog(version: "1", entries: [entry("admob", identifiers: [])]).validate())
    }

    func testCacheRoundTripAndFailedUpdatePreservesPriorData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CatalogStore(directory: directory)
        let catalog = AdCatalog(version: "1", entries: [entry("admob", identifiers: ["cstr6suwn9.skadnetwork"])])
        try store.save(catalog)
        XCTAssertEqual(try store.load(), catalog)
        XCTAssertThrowsError(try store.save(AdCatalog(version: String(repeating: "a", count: 5_000_001), entries: [])))
        XCTAssertThrowsError(try store.save(AdCatalog(version: "", entries: [])))
        XCTAssertEqual(try store.load(), catalog)
    }

    func testRejectTrailingNewlineAndReportInvalidInput() throws {
        let id = "cstr6suwn9.skadnetwork"
        for suffix in ["\n", "\r\n", "\u{2028}"] {
            let catalog = AdCatalog(version: "1", entries: [entry("admob", identifiers: [id + suffix])])
            XCTAssertThrowsError(try catalog.validate())
        }
        XCTAssertFalse(AdCatalog.validID("short.skadnetwork"))
        XCTAssertTrue(AdCatalog.validID(id))
    }

    func testRepositoryURLRejectsPathsAndQueryInjection() throws {
        XCTAssertEqual(try CatalogStore.requestURL(repository: "swift-man/SKAdnetworkMerge").host, "api.github.com")
        for invalid in ["", "https://github.com/a/b", "a/b/c", "a/b?ref=other", "../..", "a\n/b", "a/b\n"] {
            XCTAssertThrowsError(try CatalogStore.requestURL(repository: invalid))
        }
    }

    func testAllRequestedServicesAreRegisteredSeparately() {
        XCTAssertEqual(Set(AdService.mediations.map(\.id)), ["admob-mediation", "max", "levelplay", "fairbid", "topon"])
        XCTAssertEqual(AdService.networks.count, 6)
        XCTAssertEqual(Set(AdService.all.map(\.id)).count, 11)
    }

    @MainActor
    func testCatalogOrderAfterLocalAndRemoteChanges() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CatalogStore(directory: directory)
        let model = PlistWorkspaceModel(store: store)
        for id in ["pangle", "admob"] {
            try model.verifySource(id: id, sourceURL: "https://example.com", text: "cstr6suwn9.skadnetwork")
        }
        XCTAssertEqual(model.catalog.entries.map(\.id), ["admob", "pangle"])
        let remote = AdCatalog(version: "2", entries: [entry("meta", identifiers: ["4dzt52r2t5.skadnetwork"])])
        await model.sync { _ in remote }
        XCTAssertEqual(try store.load().entries.map(\.id), ["admob", "meta", "pangle"])
    }

    func testRateLimitRequiresExhaustedQuota() throws {
        let url = try CatalogStore.requestURL(repository: "a/b")
        for status in [403, 429] {
            let headers = ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1700000000"]
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers))
            guard case .rateLimited(let date) = CatalogStore.responseError(response) else { return XCTFail() }
            XCTAssertEqual(date?.timeIntervalSince1970, 1700000000)
        }
        let denied = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil))
        guard case .http(403) = CatalogStore.responseError(denied) else { return XCTFail() }
    }
}
