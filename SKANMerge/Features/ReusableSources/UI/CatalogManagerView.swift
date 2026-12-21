import SwiftUI

struct CatalogManagerView: View {
    @Bindable var model: PlistWorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var sourceID = "admob"
    private var sourceURL: String {
        get { model.catalogDraft.sourceURL }
        nonmutating set { model.catalogDraft.sourceURL = newValue }
    }
    private var input: String {
        get { model.catalogDraft.input }
        nonmutating set { model.catalogDraft.input = newValue }
    }
    @State private var ids = Set<String>()
    @State private var invalid: [String] = []
    @State private var reviewed = false
    @State private var errorMessage = ""
    @State private var fetching = false
    @State private var fetchTask: Task<Void, Never>?

    @State private var baseline: CatalogEntry?
    @State private var confirmClose = false
    @State private var conflict = false
    @State private var pendingSource: String?
    @State private var pendingFetch: AdService?
    private var hasEdits: Bool { model.hasCatalogEdits }
    private var sourceSelection: Binding<String> {
        Binding(get: { sourceID }, set: { next in
            guard next != sourceID else { return }
            if hasEdits { pendingSource = next }
            else { sourceID = next }
        })
    }
    private var currentEntry: CatalogEntry? { model.catalog.entries.first { $0.id == sourceID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("광고 데이터 관리").font(.title2)
                Spacer()
                Button("닫기") {
                    if hasEdits { confirmClose = true }
                    else { dismiss() }
                }.keyboardShortcut(.cancelAction)
            }
            HStack {
                TextField("GitHub owner/repo", text: $model.repository)
                Button("동기화") { Task { await model.sync() } }.disabled(!model.canSyncCatalog)
            }
            if model.isCatalogLocked {
                Label(CatalogError.cacheProtected.localizedDescription, systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(.orange)
            } else {
                Text("저장소 기본 브랜치의 catalog.json을 읽습니다. 검증된 데이터만 해당 파일에 게시하세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("catalog.json 가져오기", action: model.importCatalog)
                Button("catalog.json 내보내기", action: model.exportCatalog)
            }.disabled(model.isCatalogLocked)
            Divider()
            Picker("검토 대상", selection: sourceSelection) {
                ForEach(AdService.networks) { Text($0.name).tag($0.id) }
                ForEach(AdService.mediations) { Text("\($0.name) 기본 목록").tag($0.id) }
            }.disabled(fetching)
            TextField("공식 출처 URL (https)", text: $model.catalogDraft.sourceURL).disabled(fetching)
            HStack {
                if let service = AdService.all.first(where: { $0.id == sourceID }) {
                    Link("연동 문서 열기 ↗", destination: URL(string: service.sourceURL)!)
                    if service.downloadURL != nil {
                        Button(fetching ? "수집 중…" : "공식 JSON 수집") {
                            if hasEdits { pendingFetch = service }
                            else { startFetch(service) }
                        }.disabled(fetching)
                    }
                }
                Spacer()
                Text("유효 \(ids.count - invalid.count)개")
                if !invalid.isEmpty {
                    Text(CatalogError.invalidIDs(invalid).localizedDescription)
                        .foregroundStyle(.orange).lineLimit(1).help(invalid.joined(separator: "\n"))
                }
            }
            Text("공식 목록을 붙여넣거나 JSON을 수집한 뒤 검토하세요. 수집만으로 검증 완료가 되지는 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $model.catalogDraft.input).font(.system(size: 12, design: .monospaced)).frame(minHeight: 200).border(.separator)
                .disabled(fetching)
            Toggle("출처와 ID 목록을 직접 검토했습니다", isOn: $reviewed)
            if !errorMessage.isEmpty { Text(errorMessage).foregroundStyle(.orange).font(.caption) }
            HStack {
                Text("등록 후 내보낸 catalog.json을 GitHub에서 검토·머지하면 다른 앱에서도 동기화됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("검증 완료 · 등록") {
                    do {
                        guard baseline == currentEntry else { reconcile(); return }
                        try model.verifySource(id: sourceID, sourceURL: sourceURL, text: input)
                        baseline = currentEntry
                        if let baseline { sourceURL = baseline.sourceURL }
                        model.loadedDraft = model.catalogDraft
                        errorMessage = "등록 완료"
                        reviewed = false
                    } catch { errorMessage = error.localizedDescription }
                }.disabled(model.isCatalogLocked || !reviewed || fetching || ids.isEmpty || !invalid.isEmpty || conflict)
            }
        }.padding(24).frame(width: 740, height: 650)
            .onChange(of: sourceID) { loadSource() }
            .onChange(of: currentEntry) {
                reconcile()
            }
            .onChange(of: input, initial: true) {
                reviewed = false
                ids = Set(SKAdNetworkIdentifierExtractor().extract(from: input))
                invalid = ids.filter { !AdCatalog.validID($0) }.sorted()
            }
            .onChange(of: sourceURL) { reviewed = false }
            .onAppear { loadSource() }
            .onDisappear {
                fetchTask?.cancel()
                model.catalogDraft = CatalogDraft()
                model.loadedDraft = CatalogDraft()
            }
            .interactiveDismissDisabled(hasEdits)
            .alert("등록하지 않은 목록과 출처 URL을 버리고 닫을까요?", isPresented: $confirmClose) {
                Button("계속 편집", role: .cancel) {}
                Button("버리고 닫기", role: .destructive) { dismiss() }
            }
            .alert("등록하지 않은 입력을 버리고 업체를 전환할까요?", isPresented: Binding(
                get: { pendingSource != nil },
                set: { if !$0 { pendingSource = nil } }
            ), presenting: pendingSource) { next in
                Button("계속 편집", role: .cancel) {}
                Button("버리고 전환", role: .destructive) { sourceID = next }
            }
            .alert("편집 중인 목록과 출처 URL을 공식 데이터로 교체할까요?", isPresented: Binding(
                get: { pendingFetch != nil },
                set: { if !$0 { pendingFetch = nil } }
            ), presenting: pendingFetch) { service in
                Button("계속 편집", role: .cancel) {}
                Button("수집 후 교체", role: .destructive) { startFetch(service) }
            } message: { _ in
                Text("공식 JSON 수집에 성공하면 등록하지 않은 입력이 사라집니다.")
            }
            .alert("검토 중인 업체의 목록이 갱신됐습니다", isPresented: $conflict) {
                Button("입력 유지", role: .cancel) {
                    baseline = currentEntry
                    errorMessage = "입력을 유지했습니다. 최신 목록과 비교한 뒤 다시 검토하세요."
                }
                Button("입력 버리고 최신 목록 열기", role: .destructive) { reload() }
            }
    }

    private func reconcile() {
        guard baseline != currentEntry else { return }
        reviewed = false
        if hasEdits {
            conflict = true
        } else {
            reload()
        }
    }

    private func reload() {
        loadSource()
        errorMessage = "카탈로그가 갱신되어 최신 목록을 불러왔습니다. 다시 검토하세요."
    }

    private func loadSource() {
        guard let service = AdService.all.first(where: { $0.id == sourceID }) else { return }
        let entry = currentEntry
        baseline = entry
        sourceURL = entry?.sourceURL ?? service.sourceURL
        input = entry?.identifiers.joined(separator: "\n") ?? ""
        reviewed = false
        errorMessage = ""
        if entry == nil,
           let url = Bundle.main.url(forResource: sourceID, withExtension: "json", subdirectory: "candidates"),
           let data = try? Data(contentsOf: url),
           let candidate = try? JSONDecoder().decode(SourceCandidate.self, from: data) {
            sourceURL = candidate.sourceURL
            input = candidate.identifiers.joined(separator: "\n")
            errorMessage = "공식 수집 후보 · 수집일 \(candidate.collectedAt.prefix(10)) · 검토 후 등록하세요."
        }
        model.loadedDraft = model.catalogDraft
    }

    private func startFetch(_ service: AdService) {
        guard !fetching, service.id == sourceID,
              let address = service.downloadURL, let url = URL(string: address) else { return }
        let initial = currentEntry
        fetching = true
        fetchTask = Task { await fetch(service, url: url, initial: initial) }
    }

    private func fetch(_ service: AdService, url: URL, initial: CatalogEntry?) async {
        defer { fetching = false }
        do {
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 30))
            guard !Task.isCancelled else { return }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw CatalogError.http((response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            guard data.count <= 5_000_000 else { throw CatalogError.oversized }
            _ = try JSONSerialization.jsonObject(with: data)
            let text = String(decoding: data, as: UTF8.self)
            guard !SKAdNetworkIdentifierExtractor().extract(from: text).isEmpty else { throw CatalogError.invalid }
            guard CatalogDraft.acceptsResponse(from: service.id, initial: initial, selected: sourceID, current: currentEntry) else {
                model.log("\(service.name) 수집 중 검토 대상 또는 카탈로그가 변경되어 응답을 적용하지 않았습니다.")
                return
            }
            errorMessage = "공식 JSON 수집 완료. 목록을 검토하세요."
            input = text
            sourceURL = service.sourceURL
            reviewed = false
            model.log("\(service.name) 공식 JSON 수집 완료 · 사용자 검증 대기")
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            model.log(error.localizedDescription, error: true)
        }
    }
}

private struct SourceCandidate: Decodable {
    let sourceURL: String
    let identifiers: [String]
    let collectedAt: String
}
