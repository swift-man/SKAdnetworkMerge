import Foundation

struct CatalogStore {
    let directory: URL

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SKANMerge")) {
        self.directory = directory
    }

    struct Cache: Codable {
        let catalog: AdCatalog
        let pending: Set<String>
    }

    func load() throws -> AdCatalog { try loadCache().catalog }

    func loadCache() throws -> Cache {
        let data = try Data(contentsOf: directory.appendingPathComponent("catalog.json"))
        guard data.count <= 5_000_000 else { throw CatalogError.oversized }
        if let cache = try? JSONDecoder().decode(Cache.self, from: data) {
            try cache.catalog.validate()
            return cache
        }
        // Legacy caches did not distinguish local edits from remote entries.
        let legacy = try decode(data)
        return Cache(catalog: legacy, pending: Set(legacy.entries.map(\.id)))
    }

    func decode(_ data: Data) throws -> AdCatalog {
        guard data.count <= 5_000_000 else { throw CatalogError.oversized }
        let catalog = try JSONDecoder().decode(AdCatalog.self, from: data)
        try catalog.validate()
        return catalog
    }

    func save(_ catalog: AdCatalog, pending: Set<String> = []) throws {
        try catalog.validate()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Cache(catalog: catalog, pending: pending))
        guard data.count <= 5_000_000 else { throw CatalogError.oversized }
        try data.write(to: directory.appendingPathComponent("catalog.json"), options: .atomic)
    }

    static func requestURL(repository: String) throws -> URL {
        let parts = repository.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts.allSatisfy({ $0.range(of: "^[A-Za-z0-9_.-]+$", options: .regularExpression) != nil }),
              !parts.contains("."), !parts.contains("..") else { throw CatalogError.invalidRepository }
        return URL(string: "https://api.github.com/repos/\(repository)/contents/catalog.json")!
    }

    func fetch(repository: String) async throws -> AdCatalog {
        var request = URLRequest(url: try Self.requestURL(repository: repository))
        request.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw CatalogError.http((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return try decode(data)
    }
}
