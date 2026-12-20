import Foundation

enum PlistEditError: LocalizedError {
    case invalidRoot, invalidItems, changedOnDisk
    var errorDescription: String? {
        switch self {
        case .invalidRoot: "최상위 값이 dictionary인 Info.plist 파일이 필요합니다."
        case .invalidItems: "SKAdNetworkItems는 dictionary 배열이어야 합니다. 원본을 확인하세요."
        case .changedOnDisk: "다른 앱에서 파일을 변경했습니다. 필요한 결과를 먼저 복사한 다음 기존 탭을 닫고 파일을 다시 열어 최신 내용을 확인하세요."
        }
    }
}

struct PlistDocument: Identifiable {
    let id = UUID()
    var url: URL?
    var originalData: Data
    var selectedSources: Set<String> = []
    var mediation = "none"
    private let root: [String: Any]
    private let format: PropertyListSerialization.PropertyListFormat

    init(data: Data, url: URL? = nil) throws {
        var format = PropertyListSerialization.PropertyListFormat.xml
        let value = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
        guard let root = value as? [String: Any] else { throw PlistEditError.invalidRoot }
        if let items = root["SKAdNetworkItems"], !(items is [[String: Any]]) {
            throw PlistEditError.invalidItems
        }
        self.root = root
        self.format = format
        self.originalData = data
        self.url = url
    }

    var title: String { url?.lastPathComponent ?? "새 Info.plist" }
    var isLegacy: Bool { format == .openStep }
    var existingItems: [[String: Any]] { root["SKAdNetworkItems"] as? [[String: Any]] ?? [] }
    var existingIDs: [String] { existingItems.compactMap { $0["SKAdNetworkIdentifier"] as? String } }
    var duplicateCount: Int { existingIDs.count - normalizedIDs.count }

    private var normalizedIDs: Set<String> { Set(existingIDs.map { $0.lowercased() }) }

    func additions(for identifiers: [String]) -> [String] {
        Set(identifiers.map { $0.lowercased() }).subtracting(normalizedIDs).sorted()
    }

    func output(for identifiers: [String], xmlPreview: Bool = false) throws -> Data {
        let added = additions(for: identifiers)
        // Preserve original bytes when no edit is needed; serialization otherwise preserves plist values.
        if added.isEmpty && !xmlPreview { return originalData }
        var result = root
        if !added.isEmpty {
            result["SKAdNetworkItems"] = existingItems + added.map { ["SKAdNetworkIdentifier": $0] }
        }
        return try PropertyListSerialization.data(fromPropertyList: result, format: xmlPreview || isLegacy ? .xml : format, options: 0)
    }

    func preview(for identifiers: [String]) -> String {
        guard let data = try? output(for: identifiers, xmlPreview: true) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
