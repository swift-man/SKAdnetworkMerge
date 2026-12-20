import Foundation

struct AdService: Identifiable, Hashable {
    let id: String
    let name: String
    let sourceURL: String
    var downloadURL: String? = nil

    static let networks: [AdService] = [
        .init(id: "admob", name: "Google AdMob", sourceURL: "https://developers.google.com/admob/ios/quick-start"),
        .init(id: "applovin", name: "AppLovin", sourceURL: "https://developers.applovin.com/en/max/ios/overview/skadnetwork/", downloadURL: "https://skadnetwork-ids.applovin.com/v1/skadnetworkids.json"),
        .init(id: "unity-ads", name: "Unity Ads", sourceURL: "https://docs.unity.com/en-us/grow/ads/ios-sdk/ios14/configure-ad-network-ids", downloadURL: "https://skan.mz.unity3d.com/v3/partner/skadnetworks.plist.json"),
        .init(id: "pangle", name: "Pangle", sourceURL: "https://www.pangleglobal.com/integration/ios14-readiness"),
        .init(id: "mintegral", name: "Mintegral", sourceURL: "https://dev.mintegral.com/doc/index.html?file=sdk-m_sdk-ios&lang=en"),
        .init(id: "meta", name: "Meta Audience Network", sourceURL: "https://developers.facebook.com/docs/audience-network/guides/SKAdNetwork")
    ]
    static let mediations: [AdService] = [
        .init(id: "admob-mediation", name: "AdMob Mediation", sourceURL: "https://developers.google.com/admob/ios/mediation"),
        .init(id: "max", name: "MAX", sourceURL: "https://developers.applovin.com/en/max/ios/overview/skadnetwork/"),
        .init(id: "levelplay", name: "LevelPlay", sourceURL: "https://docs.unity.com/grow/levelplay"),
        .init(id: "fairbid", name: "FairBid", sourceURL: "https://developer.digitalturbine.com/hc/en-us/categories/360002426798-FairBid"),
        .init(id: "topon", name: "TopOn", sourceURL: "https://help.toponad.net/")
    ]
    static let all = networks + mediations
}

struct CatalogEntry: Codable, Equatable {
    var id: String
    var sourceURL: String
    var verifiedAt: String
    var identifiers: [String]
}

struct AdCatalog: Codable, Equatable {
    var schemaVersion = 1
    var version: String
    var entries: [CatalogEntry]

    static let empty = AdCatalog(version: "미동기화", entries: [])

    static func validID(_ value: String) -> Bool {
        value.range(of: #"\A[a-z0-9]{10}\.skadnetwork\z"#, options: .regularExpression) != nil
    }

    func validate() throws {
        guard schemaVersion == 1, !version.isEmpty,
              Set(entries.map(\.id)).count == entries.count else { throw CatalogError.invalid }
        let formatter = ISO8601DateFormatter()
        for entry in entries {
            guard AdService.all.contains(where: { $0.id == entry.id }),
                  let url = URL(string: entry.sourceURL, encodingInvalidCharacters: false),
                  url.scheme == "https", let host = url.host, !host.isEmpty,
                  formatter.date(from: entry.verifiedAt) != nil,
                  !entry.identifiers.isEmpty,
                  entry.identifiers.allSatisfy(Self.validID)
            else { throw CatalogError.invalid }
        }
    }

    func identifiers(for sourceIDs: Set<String>) -> [String] {
        Array(Set(entries.filter { sourceIDs.contains($0.id) }.flatMap(\.identifiers))).sorted()
    }
}

enum CatalogError: LocalizedError {
    case cacheProtected
    case rateLimited(Date?)
    case invalidIDs([String])
    case invalid, invalidRepository, http(Int), oversized
    var errorDescription: String? {
        switch self {
        case .cacheProtected: "기존 캐시 보호를 위해 동기화와 저장을 중단했습니다. 로컬 catalog.json을 복구하거나 별도로 옮긴 뒤 앱을 다시 실행하세요."
        case .rateLimited(let reset):
            "GitHub 요청 한도에 도달했습니다. \(reset?.formatted() ?? "잠시") 후 다시 시도하세요. 마지막 검증 데이터를 유지합니다."
        case .invalidIDs(let ids): "형식 오류 \(ids.count)개: \(ids.prefix(3).joined(separator: ", "))"
        case .invalid: "카탈로그 형식, 출처, 검증일 또는 ID가 올바르지 않습니다."
        case .invalidRepository: "GitHub 저장소를 owner/repo 형식으로 입력하세요."
        case .http(let code): "데이터 요청 실패 (HTTP \(code)). 마지막 검증 데이터를 유지합니다."
        case .oversized: "카탈로그 파일이 너무 큽니다 (최대 5MB)."
        }
    }
}
