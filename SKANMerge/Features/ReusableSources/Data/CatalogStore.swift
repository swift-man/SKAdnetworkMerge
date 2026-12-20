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
        let decoder = JSONDecoder()
        let cache = try? decoder.decode(Cache.self, from: data)
        var catalog = try cache?.catalog ?? decoder.decode(AdCatalog.self, from: data)
        // Reproduce the old URL parser's escaping only for previously saved data.
        for index in catalog.entries.indices {
            let raw = catalog.entries[index].sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
            catalog.entries[index].sourceURL = URL(string: raw)?.absoluteString ?? raw
        }
        try catalog.validate()
        // Legacy caches did not distinguish local edits from remote entries.
        return Cache(catalog: catalog, pending: cache?.pending ?? Set(catalog.entries.map(\.id)))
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
              parts.allSatisfy({ $0.range(of: #"\A[A-Za-z0-9_.-]+\z"#, options: .regularExpression) != nil }),
              !parts.contains("."), !parts.contains(".."),
              let url = URL(string: "https://api.github.com/repos/\(repository)/contents/catalog.json")
        else { throw CatalogError.invalidRepository }
        return url
    }

    static func responseError(_ response: HTTPURLResponse) -> CatalogError {
        guard [403, 429].contains(response.statusCode),
              response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0"
        else { return .http(response.statusCode) }
        let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset")
            .flatMap(Int.init).map { Date(timeIntervalSince1970: Double($0)) }
        return .rateLimited(reset)
    }

    func fetch(repository: String) async throws -> AdCatalog {
        var request = URLRequest(url: try Self.requestURL(repository: repository))
        request.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CatalogError.http(0) }
        guard http.statusCode == 200 else { throw Self.responseError(http) }
        return try decode(data)
    }
}
