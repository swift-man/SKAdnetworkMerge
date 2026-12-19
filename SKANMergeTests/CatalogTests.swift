import XCTest
@testable import SKANMerge

final class CatalogTests: XCTestCase {
    private func entry(_ id: String, identifiers: [String]) -> CatalogEntry {
        CatalogEntry(id: id, sourceURL: "https://example.com/official", verifiedAt: "2026-09-10T00:00:00Z", identifiers: identifiers)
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
        XCTAssertThrowsError(try store.save(AdCatalog(version: "", entries: [])))
        XCTAssertEqual(try store.load(), catalog)
    }

    func testRepositoryURLRejectsPathsAndQueryInjection() throws {
        XCTAssertEqual(try CatalogStore.requestURL(repository: "swift-man/SKAdnetworkMerge").host, "api.github.com")
        for invalid in ["", "https://github.com/a/b", "a/b/c", "a/b?ref=other", "../.."] {
            XCTAssertThrowsError(try CatalogStore.requestURL(repository: invalid))
        }
    }

    func testAllRequestedServicesAreRegisteredSeparately() {
        XCTAssertEqual(Set(AdService.mediations.map(\.id)), ["admob-mediation", "max", "levelplay", "fairbid", "topon"])
        XCTAssertEqual(AdService.networks.count, 6)
        XCTAssertEqual(Set(AdService.all.map(\.id)).count, 11)
    }
}
