import SwiftUI

struct CatalogManagerView: View {
    @Bindable var model: PlistWorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var sourceID = "admob"
    @State private var sourceURL = AdService.networks[0].sourceURL
    @State private var input = ""
    @State private var reviewed = false
    @State private var errorMessage = ""
    @State private var fetching = false

    @State private var baseline: CatalogEntry?
    private var currentEntry: CatalogEntry? { model.catalog.entries.first { $0.id == sourceID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("광고 데이터 관리").font(.title2); Spacer(); Button("닫기") { dismiss() } }
            HStack {
                TextField("GitHub owner/repo", text: $model.repository)
                Button("동기화") { Task { await model.sync() } }.disabled(model.isSyncing)
            }
            Text("저장소 기본 브랜치의 catalog.json을 읽습니다. 검증된 데이터만 해당 파일에 게시하세요.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("catalog.json 가져오기", action: model.importCatalog)
                Button("catalog.json 내보내기", action: model.exportCatalog)
            }
            Divider()
            Picker("검토 대상", selection: $sourceID) {
                ForEach(AdService.networks) { Text($0.name).tag($0.id) }
                ForEach(AdService.mediations) { Text("\($0.name) 기본 목록").tag($0.id) }
            }.disabled(fetching)
            TextField("공식 출처 URL (https)", text: $sourceURL).disabled(fetching)
            HStack {
                if let service = AdService.all.first(where: { $0.id == sourceID }) {
                    Link("연동 문서 열기 ↗", destination: URL(string: service.sourceURL)!)
                    if service.downloadURL != nil {
                        Button(fetching ? "수집 중…" : "공식 JSON 수집") { Task { await fetch(service) } }.disabled(fetching)
                    }
                }
                Spacer()
                Text("추출 \(Set(SKAdNetworkIdentifierExtractor().extract(from: input)).count)개")
            }
            Text("공식 목록을 붙여넣거나 JSON을 수집한 뒤 검토하세요. 수집만으로 검증 완료가 되지는 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $input).font(.system(size: 12, design: .monospaced)).frame(minHeight: 200).border(.separator)
                .disabled(fetching)
            Toggle("출처와 ID 목록을 직접 검토했습니다", isOn: $reviewed)
            if !errorMessage.isEmpty { Text(errorMessage).foregroundStyle(.orange).font(.caption) }
            HStack {
                Text("등록 후 내보낸 catalog.json을 GitHub에서 검토·머지하면 다른 앱에서도 동기화됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("검증 완료 · 등록") {
                    do {
                        guard baseline == currentEntry else { loadSource(); return }
                        try model.verifySource(id: sourceID, sourceURL: sourceURL, text: input)
                        baseline = currentEntry
                        errorMessage = "등록 완료"
                        reviewed = false
                    } catch { errorMessage = error.localizedDescription }
                }.disabled(!reviewed || fetching || input.isEmpty)
            }
        }.padding(24).frame(width: 740, height: 650)
            .onChange(of: sourceID) { loadSource() }
            .onChange(of: currentEntry) {
                if baseline != currentEntry { loadSource() }
            }
            .onChange(of: input) { reviewed = false }
            .onChange(of: sourceURL) { reviewed = false }
            .onAppear { loadSource() }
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
    }

    private func fetch(_ service: AdService) async {
        guard let address = service.downloadURL, let url = URL(string: address) else { return }
        let initial = currentEntry
        fetching = true
        defer { fetching = false }
        do {
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 30))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw CatalogError.http((response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            guard data.count <= 5_000_000 else { throw CatalogError.oversized }
            _ = try JSONSerialization.jsonObject(with: data)
            let text = String(decoding: data, as: UTF8.self)
            guard !SKAdNetworkIdentifierExtractor().extract(from: text).isEmpty else { throw CatalogError.invalid }
            guard initial == currentEntry else { return }
            errorMessage = "공식 JSON 수집 완료. 목록을 검토하세요."
            input = text
            sourceURL = service.sourceURL
            reviewed = false
            model.log("\(service.name) 공식 JSON 수집 완료 · 사용자 검증 대기")
        } catch { errorMessage = error.localizedDescription; model.log(error.localizedDescription, error: true) }
    }
}

private struct SourceCandidate: Decodable {
    let sourceURL: String
    let identifiers: [String]
    let collectedAt: String
}
