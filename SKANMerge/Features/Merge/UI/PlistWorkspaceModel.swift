import AppKit
import Observation
import UniformTypeIdentifiers

struct WorkspaceLog: Identifiable {
    let id = UUID()
    let date = Date()
    let message: String
    var isError = false
}

@MainActor @Observable
final class PlistWorkspaceModel {
    var documents: [PlistDocument] = []
    var selectedID: UUID?
    var catalog = AdCatalog.empty
    var logs: [WorkspaceLog] = []
    var isSyncing = false
    var showConsole = true
    var showCatalog = false
    var catalogDraft = CatalogDraft()
    var loadedDraft = CatalogDraft()
    var hasCatalogEdits: Bool { catalogDraft != loadedDraft }
    var unsavedItems: [String] {
        var losses: [String] = []
        if catalogDraft.input != loadedDraft.input { losses.append("등록하지 않은 광고 목록") }
        if catalogDraft.sourceURL != loadedDraft.sourceURL { losses.append("등록하지 않은 출처 URL") }
        if documents.contains(where: { isDirty($0) }) { losses.append("저장하지 않은 파일 변경사항") }
        return losses
    }
    var repository: String {
        didSet { UserDefaults.standard.set(repository, forKey: "catalogRepository") }
    }
    private var pending: Set<String> = []
    private(set) var isCatalogLocked = false
    var canSyncCatalog: Bool { !isCatalogLocked && !isSyncing }
    private let store: CatalogStore

    init(store: CatalogStore = CatalogStore()) {
        self.store = store
        repository = UserDefaults.standard.string(forKey: "catalogRepository") ?? "swift-man/SKAdnetworkMerge"
        do {
            let cache = try store.loadCache()
            catalog = cache.catalog
            pending = cache.pending
        } catch CocoaError.fileReadNoSuchFile {
            // First launch has no cache.
        } catch {
            isCatalogLocked = true
            log("캐시 불러오기 실패: \(error.localizedDescription) \(CatalogError.cacheProtected.localizedDescription)", error: true)
        }
    }

    var current: PlistDocument? { documents.first { $0.id == selectedID } }
    func requestedIDs(for document: PlistDocument) -> [String] {
        catalog.identifiers(for: document.selectedSources)
    }
    func additions(for document: PlistDocument) -> [String] { document.additions(for: requestedIDs(for: document)) }
    func isDirty(_ document: PlistDocument) -> Bool { document.url == nil || !additions(for: document).isEmpty }
    func log(_ message: String, error: Bool = false) {
        logs.append(WorkspaceLog(message: message, isError: error))
        if logs.count > 500 { logs.removeFirst(logs.count - 500) }
    }

    func openFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { open(url) }
    }

    func open(_ url: URL) {
        if let existing = documents.first(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) {
            selectedID = existing.id
            return
        }
        do {
            let document = try PlistDocument(data: Data(contentsOf: url), url: url)
            documents.append(document)
            selectedID = document.id
            log("\(url.lastPathComponent) 열기 완료 · 기존 중복 \(document.duplicateCount)개 보존")
        } catch { log(error.localizedDescription, error: true) }
    }

    func newFile() {
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: [String: String](), format: .xml, options: 0)
            let document = try PlistDocument(data: data)
            documents.append(document)
            selectedID = document.id
            log("새 Info.plist 탭 생성")
        } catch { log(error.localizedDescription, error: true) }
    }

    func selectSource(_ id: String, enabled: Bool) {
        guard let index = documents.firstIndex(where: { $0.id == selectedID }) else { return }
        guard !enabled || catalog.entries.contains(where: { $0.id == id }) else {
            log("검증된 데이터가 없습니다. 카탈로그에서 먼저 검토하세요.", error: true)
            return
        }
        if enabled { documents[index].selectedSources.insert(id) }
        else { documents[index].selectedSources.remove(id) }
        let document = documents[index]
        let ids = requestedIDs(for: document)
        let added = document.additions(for: ids)
        let name = AdService.all.first { $0.id == id }?.name ?? id
        log("[\(name)] \(enabled ? "선택" : "해제") · 자동 병합 성공 · 신규 \(added.count)개 · 기존 재사용 \(ids.count - added.count)개 · 원본 중복 \(document.duplicateCount)개 보존 · 저장 전")
    }

    func selectMediation(_ id: String) {
        guard let index = documents.firstIndex(where: { $0.id == selectedID }) else { return }
        let previous = documents[index].mediation
        documents[index].selectedSources.remove(previous)
        documents[index].mediation = id
        if catalog.entries.contains(where: { $0.id == id }) { documents[index].selectedSources.insert(id) }
        log("미디에이션 변경 · \(AdService.mediations.first { $0.id == id }?.name ?? "선택 안 함") · 기본 목록 \(catalog.entries.contains { $0.id == id } ? "미리보기 적용" : "미적용: 검증된 기본 목록 없음")")
    }

    func discard() {
        guard let index = documents.firstIndex(where: { $0.id == selectedID }) else { return }
        documents[index].selectedSources = []
        documents[index].mediation = "none"
        log("선택 및 미리보기 변경 취소 · 원본 유지")
    }

    func closeCurrent() {
        guard let current else { return }
        close(current)
    }

    func close(_ document: PlistDocument) {
        if isDirty(document) {
            let alert = NSAlert()
            alert.messageText = "저장하지 않은 변경사항을 버릴까요?"
            alert.addButton(withTitle: "취소")
            alert.addButton(withTitle: "버리고 닫기")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        documents.removeAll { $0.id == document.id }
        if selectedID == document.id { selectedID = documents.last?.id }
    }

    func save() {
        guard let document = current, let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        var destination = document.url
        if destination == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.propertyList]
            panel.nameFieldStringValue = "Info.plist"
            guard panel.runModal() == .OK else { return }
            destination = panel.url
        }
        guard let destination else { return }
        if documents.contains(where: { $0.id != document.id && $0.url?.standardizedFileURL == destination.standardizedFileURL }) {
            log("다른 탭에서 열린 파일입니다. 다른 경로를 선택하세요.", error: true)
            return
        }
        do {
            let output = try document.output(for: requestedIDs(for: document))
            try PlistFileWriter.write(output, to: destination, original: document.url == nil ? nil : document.originalData)
            let saved = try PlistDocument(data: output, url: destination)
            documents[index] = saved
            selectedID = saved.id
            if document.isLegacy && !saved.isLegacy { log("OpenStep 문서를 XML로 변환했습니다.") }
            log("\(destination.lastPathComponent) 저장 완료 · 저장된 항목을 새 원본으로 확정 · 선택 초기화")
        } catch { log("저장 실패: \(error.localizedDescription)", error: true) }
    }

    func sync() async {
        await sync { try await self.store.fetch(repository: $0) }
    }

    func sync(fetch: (String) async throws -> AdCatalog) async {
        guard !isSyncing else { return }
        guard !isCatalogLocked else {
            log(CatalogError.cacheProtected.localizedDescription, error: true)
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        log("GitHub 검증 데이터 확인 중…")
        let requestedRepository = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        let startingCatalog = catalog
        do {
            let downloaded = try await fetch(requestedRepository)
            guard repository.trimmingCharacters(in: .whitespacesAndNewlines) == requestedRepository, catalog == startingCatalog else {
                log("동기화 중 로컬 데이터 또는 저장소 설정이 변경되어 응답을 적용하지 않았습니다.")
                return
            }
            guard !downloaded.entries.isEmpty || startingCatalog.entries.isEmpty else {
                log("원격 카탈로그가 비어 있어 로컬 검증 목록을 유지합니다.")
                return
            }
            try downloaded.validate()
            let local = catalog.entries.filter { entry in
                pending.contains(entry.id) && !downloaded.entries.contains { remote in
                    remote.id == entry.id && remote.sourceURL == entry.sourceURL &&
                        Set(remote.identifiers) == Set(entry.identifiers)
                }
            }
            let protected = Set(local.map(\.id))
            var merged = downloaded
            merged.entries.removeAll { protected.contains($0.id) }
            merged.entries += local
            try install(merged, pending: protected)
            if !local.isEmpty { log("미게시 로컬 검증 목록 \(local.count)개 유지") }
        }
        catch { log("동기화 실패: \(error.localizedDescription)", error: true) }
    }

    func install(_ incoming: AdCatalog, pending next: Set<String> = []) throws {
        guard !isCatalogLocked else { throw CatalogError.cacheProtected }
        var newCatalog = incoming
        newCatalog.entries.sort { $0.id < $1.id }
        try newCatalog.validate()
        let before = Set(catalog.entries.flatMap(\.identifiers))
        let after = Set(newCatalog.entries.flatMap(\.identifiers))
        try store.save(newCatalog, pending: next)
        pending = next
        let unchanged = catalog == newCatalog
        catalog = newCatalog
        let available = Set(catalog.entries.map(\.id))
        for index in documents.indices {
            documents[index].selectedSources.formIntersection(available)
            if available.contains(documents[index].mediation) { documents[index].selectedSources.insert(documents[index].mediation) }
        }
        log(unchanged ? "카탈로그 변경 없음" : "카탈로그 동기화 완료 · 목록 추가 \(after.subtracting(before).count)개 / 제외 \(before.subtracting(after).count)개 · 미리보기 갱신 · 파일 저장 전")
    }

    func importCatalog() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try store.decode(Data(contentsOf: url))
            try applyImport(imported) { changes in
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "미게시 검증 목록을 교체할까요?"
                alert.informativeText = changes.joined(separator: "\n") + "\n현재 목록을 내보내면 가져오기는 취소됩니다."
                alert.addButton(withTitle: "취소")
                alert.addButton(withTitle: "현재 목록 내보내기…")
                alert.addButton(withTitle: "교체").hasDestructiveAction = true
                switch alert.runModal() {
                case .alertThirdButtonReturn: return true
                case .alertSecondButtonReturn: exportCatalog(); return false
                default: return false
                }
            }
        }
        catch { log("카탈로그 가져오기 실패: \(error.localizedDescription)", error: true) }
    }

    func applyImport(_ imported: AdCatalog, confirm: ([String]) -> Bool) throws {
        try imported.validate()
        let original = catalog
        let originalPending = pending
        let changes = original.entries.compactMap { local -> String? in
            guard originalPending.contains(local.id) else { return nil }
            let name = AdService.all.first { $0.id == local.id }?.name ?? local.id
            guard let incoming = imported.entries.first(where: { $0.id == local.id }) else {
                return "삭제: \(name)"
            }
            return incoming == local ? nil : "변경: \(name)"
        }
        guard changes.isEmpty || confirm(changes) else { return }
        guard catalog == original, pending == originalPending else {
            log("확인 중 목록이 변경되어 가져오기를 취소했습니다. 다시 시도하세요.", error: true)
            return
        }
        try install(imported, pending: Set(imported.entries.map(\.id)))
    }

    func exportCatalog() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "catalog.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var exported = catalog
            exported.entries.sort { $0.id < $1.id }
            try encoder.encode(exported).write(to: url, options: .atomic)
            log("검증 카탈로그 내보내기 완료")
        } catch { log(error.localizedDescription, error: true) }
    }

    func verifySource(id: String, sourceURL: String, text: String) throws {
        let ids = Array(Set(SKAdNetworkIdentifierExtractor().extract(from: text).map { $0.lowercased() })).sorted()
        let invalid = ids.filter { !AdCatalog.validID($0) }
        guard invalid.isEmpty else { throw CatalogError.invalidIDs(invalid) }
        let date = ISO8601DateFormatter().string(from: Date())
        let trimmedURL = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = CatalogEntry(id: id, sourceURL: trimmedURL, verifiedAt: date, identifiers: ids)
        var updated = catalog
        updated.version = date
        updated.entries.removeAll { $0.id == id }
        updated.entries.append(entry)
        try install(updated, pending: pending.union([id]))
        log("\(id) 사용자 검증 완료 · \(ids.count)개 ID 저장")
    }
}
