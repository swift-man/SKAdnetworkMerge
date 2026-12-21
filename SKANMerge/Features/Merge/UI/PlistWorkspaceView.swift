import SwiftUI

struct PlistWorkspaceView: View {
    @Bindable var model: PlistWorkspaceModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum PreviewMode: Hashable { case changes, original }
    @State private var previewMode: PreviewMode = .changes

    @State private var previewCache = PreviewCache()
    @State private var index = 0
    @State private var detailsID: String?
    @State private var errorsOnly = false
    @State private var height: CGFloat = 150
    @GestureState private var drag: CGFloat = 0

    var body: some View {
        let consoleHeight = min(300, max(90, height - drag))
        VStack(spacing: 0) {
            HSplitView {
                navigator.frame(minWidth: 180, idealWidth: 220, maxWidth: 240)
                VStack(spacing: 0) {
                    tabStrip
                    editor
                }.frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
                inspector.frame(minWidth: 260, idealWidth: 280, maxWidth: 310)
            }
            Divider()
            console
                .frame(height: consoleHeight)
                .frame(height: model.showConsole ? consoleHeight : 0, alignment: .bottom)
                .clipped()
                .allowsHitTesting(model.showConsole)
                .accessibilityHidden(!model.showConsole)
            statusBar
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: model.showConsole)
        .frame(minWidth: 1000, minHeight: 650)
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button(action: model.openFiles) { Label("파일 열기", systemImage: "folder") }
                Button(action: model.newFile) { Label("새 파일", systemImage: "doc.badge.plus") }
            }
            ToolbarItemGroup {
                Button { Task { await model.sync() } } label: { Label("동기화", systemImage: "arrow.triangle.2.circlepath") }
                    .disabled(!model.canSyncCatalog)
                    .help(model.isCatalogLocked ? CatalogError.cacheProtected.localizedDescription : "카탈로그 동기화")
                Button { model.showCatalog = true } label: { Label("데이터 관리", systemImage: "externaldrive") }.help("광고 데이터 관리")
                Button(action: model.save) { Label("저장", systemImage: "square.and.arrow.down") }
                    .help("변경사항 저장").disabled(model.current == nil)
            }
        }
        .onChange(of: model.selectedID) {
            index = 0
            previewMode = .changes
        }
        .sheet(isPresented: $model.showCatalog) { CatalogManagerView(model: model) }
        .task { if model.canSyncCatalog && !model.repository.isEmpty { await model.sync() } }
    }

    private var navigator: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelTitle("파일", icon: "sidebar.left")
            List(selection: $model.selectedID) {
                ForEach(model.documents) { document in
                    HStack {
                        Image(systemName: "doc.text").foregroundStyle(.blue)
                        VStack(alignment: .leading) {
                            Text(document.title)
                            Text(document.url?.deletingLastPathComponent().lastPathComponent ?? "저장 전")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.isDirty(document) { Circle().fill(.orange).frame(width: 6, height: 6) }
                    }.tag(document.id)
                }
            }.listStyle(.sidebar)
            Divider()
            HStack {
                Button(action: model.openFiles) { Image(systemName: "plus") }
                Button(action: model.closeCurrent) { Image(systemName: "minus") }.disabled(model.current == nil)
                Spacer()
                Text("\(model.documents.count)개").foregroundStyle(.secondary)
            }.buttonStyle(.borderless).padding(10)
        }
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(model.documents) { document in
                    HStack(spacing: 4) {
                        Button {
                            model.close(document)
                        } label: {
                            Image(systemName: "xmark").font(.caption).frame(width: 18, height: 20)
                        }.help("탭 닫기")
                        Button { model.selectedID = document.id } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.text")
                                Text(document.title)
                                if model.isDirty(document) { Circle().fill(.orange).frame(width: 6, height: 6) }
                            }.frame(height: 36).contentShape(Rectangle())
                        }
                    }.buttonStyle(.plain).padding(.horizontal, 10)
                        .background(model.selectedID == document.id ? Color(nsColor: .textBackgroundColor) : .clear)
                    Divider()
                }
            }
        }.frame(height: 36).background(.bar)
    }

    @ViewBuilder private var editor: some View {
        if let document = model.current {
            let preview = previewCache.value(document, ids: model.requestedIDs(for: document), originalOnly: previewMode == .original)
            let result = preview.result
            let lines = preview.lines
            let targets = preview.targets
            let position = targets.indices.contains(index) ? index : 0
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Image(systemName: "folder")
                    Text(document.url?.pathComponents.suffix(3).joined(separator: "  ›  ") ?? "저장 위치 미지정")
                        .lineLimit(1).truncationMode(.middle).help(document.url?.path ?? "")
                    Spacer()
                    Picker("미리보기", selection: $previewMode) {
                        Text("변경사항").tag(PreviewMode.changes)
                        Text("원본").tag(PreviewMode.original)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 148)
                }.font(.callout).padding(8)
                Divider()
                if !targets.isEmpty {
                    HStack {
                        Text("+ 추가").foregroundStyle(.green)
                        if lines.contains(where: { $0.change == .removed }) {
                            Text("− 제거").foregroundStyle(.red)
                        }
                        Spacer()
                        Text("\(position + 1) / \(targets.count)").monospacedDigit()
                        Button { index = position - 1 } label: { Image(systemName: "chevron.up") }
                            .disabled(position == 0).help("이전 추가 항목")
                        Button { index = position + 1 } label: { Image(systemName: "chevron.down") }
                            .disabled(position + 1 >= targets.count).help("다음 추가 항목")
                    }.font(.caption).padding(.horizontal, 12).padding(.vertical, 5)
                }
                PlistSourceView(lines: lines, target: targets.isEmpty ? nil : targets[position])
                    .id(document.id)
                    .onChange(of: result) { index = 0 }
                Text(document.isLegacy ? "OpenStep 문서입니다. 변경사항을 저장하면 XML로 변환됩니다." : "정규화된 XML 미리보기 · 저장 시 XML 공백과 주석은 재작성될 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 6)
                Divider()
                HStack {
                    Button("변경 취소", action: model.discard)
                    Spacer()
                    Button("결과 복사") { PasteboardService().copy(result) }
                }.padding(10)
            }.background(Color(nsColor: .textBackgroundColor))
        } else {
            ContentUnavailableView {
                Label("Info.plist를 열어 시작하세요", systemImage: "doc.badge.gearshape")
            } description: {
                Text("광고 네트워크 선택 → 변경사항 확인 → 저장")
            } actions: {
                Button("파일 열기…", action: model.openFiles)
                Button("새 Info.plist", action: model.newFile)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var inspector: some View {
        let approved = Set(model.catalog.entries.map(\.id))
        let pending = AdService.networks.filter { !approved.contains($0.id) }.count
        let checked = AdService.networks.filter { model.current?.selectedSources.contains($0.id) == true }.count
        return VStack(alignment: .leading, spacing: 0) {
            panelTitle("광고 서비스", icon: "sidebar.right")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("미디에이션").font(.headline)
                    Picker("플랫폼", selection: Binding(get: { model.current?.mediation ?? "none" }, set: { model.selectMediation($0) })) {
                        Text("선택 안 함").tag("none")
                        ForEach(AdService.mediations) { service in Text(service.name).tag(service.id) }
                    }.labelsHidden().disabled(model.current == nil)
                    if let service = AdService.mediations.first(where: { $0.id == model.current?.mediation }) {
                        sourceDetails(service)
                    }
                    Text("실제 사용하는 광고 네트워크를 선택하세요.").font(.caption).foregroundStyle(.secondary)
                    Divider()
                    HStack {
                        Text("광고 네트워크").font(.headline)
                        Spacer()
                        Text("\(checked) / \(AdService.networks.count)").foregroundStyle(.secondary)
                    }
                    ForEach(AdService.networks) { service in
                        HStack {
                            Toggle(service.name, isOn: Binding(
                                get: { model.current?.selectedSources.contains(service.id) ?? false },
                                set: { model.selectSource(service.id, enabled: $0) }
                            )).toggleStyle(.checkbox)
                                .disabled(model.current == nil || !model.catalog.entries.contains { $0.id == service.id })
                            Spacer()
                            let count = model.catalog.entries.first { $0.id == service.id }?.identifiers.count
                            Text(count.map(String.init) ?? "–").monospacedDigit().foregroundStyle(.secondary)
                            Button { detailsID = service.id } label: { Image(systemName: "info.circle") }
                                .buttonStyle(.borderless).help("\(service.name) 출처 및 검증 정보")
                                .popover(isPresented: Binding(get: { detailsID == service.id }, set: { if !$0 { detailsID = nil } })) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(service.name).font(.headline)
                                        sourceDetails(service)
                                    }.padding()
                                }
                        }
                    }
                    Divider()
                    if pending > 0 {
                        Text("검증 대기 \(pending)개. 데이터 관리에서 목록을 검토하고 등록하세요.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Button("데이터 관리…") { model.showCatalog = true }
                    Text("SKAdNetwork 설정만 적용합니다. 광고 SDK 설치 상태와는 별개입니다.").font(.caption).foregroundStyle(.secondary)
                }.padding(14)
            }
        }
    }

    private func sourceDetails(_ service: AdService) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let entry = model.catalog.entries.first(where: { $0.id == service.id }) {
                Text("\(entry.identifiers.count)개 ID · 검증 \(entry.verifiedAt.prefix(10))").foregroundStyle(.secondary)
                Link("검증 출처 ↗", destination: URL(string: entry.sourceURL)!)
            } else { Text("데이터 검증 대기").foregroundStyle(.orange) }
            Link("연동 문서 ↗", destination: URL(string: service.sourceURL)!)
        }.font(.caption)
    }

    private var console: some View {
        VStack(spacing: 0) {
            HStack {
                Text("콘솔").font(.callout.weight(.semibold))
                Toggle("오류만", isOn: $errorsOnly).toggleStyle(.button).controlSize(.small)
                Spacer()
                Button("지우기") { model.logs.removeAll() }.buttonStyle(.borderless)
            }.padding(.horizontal, 12).padding(.vertical, 6)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(model.logs.filter { !errorsOnly || $0.isError }) { entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(entry.date, style: .time).foregroundStyle(.secondary)
                                Image(systemName: entry.isError ? "exclamationmark.triangle.fill" : "checkmark.circle")
                                Text(entry.message).textSelection(.enabled)
                            }.foregroundStyle(entry.isError ? Color.orange : Color.primary).id(entry.id)
                        }
                    }.font(.system(size: 11, design: .monospaced)).padding(.horizontal, 12).padding(.bottom, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.onChange(of: model.logs.last?.id) { if let id = model.logs.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
            }
        }.background(Color(nsColor: .textBackgroundColor))
            .overlay(alignment: .top) {
                Capsule().fill(.secondary.opacity(0.5)).frame(width: 38, height: 3)
                    .frame(width: 90, height: 14).contentShape(Rectangle())
                    .help("드래그해서 콘솔 높이 조절")
                    .gesture(DragGesture(coordinateSpace: .global)
                        .updating($drag) { value, state, _ in state = value.translation.height }
                        .onEnded { height = min(300, max(90, height - $0.translation.height)) })
            }
    }

    private var statusBar: some View {
        HStack {
            Button { model.showConsole.toggle() } label: { Image(systemName: "rectangle.bottomthird.inset.filled") }
                .buttonStyle(.borderless)
                .help(model.showConsole ? "로그창 접기" : "로그창 펼치기")
                .accessibilityLabel(model.showConsole ? "로그창 접기" : "로그창 펼치기")
                .accessibilityValue(model.showConsole ? "펼쳐짐" : "접힘")
            if model.isCatalogLocked {
                Label("카탈로그 잠김 · 데이터 관리에서 복구 방법 확인", systemImage: "lock.fill")
                    .foregroundStyle(.orange)
                    .help(CatalogError.cacheProtected.localizedDescription)
            } else {
                Text(model.isSyncing ? "동기화 중…" : "카탈로그: \(model.catalog.version)")
            }
            Spacer()
            if let document = model.current {
                if document.duplicateCount > 0 { Text("기존 중복 \(document.duplicateCount)개 보존") }
                Text("추가 \(model.additions(for: document).count)개 · \(model.isDirty(document) ? "저장 전" : "저장됨")")
            }
        }.font(.caption).padding(.horizontal, 12).frame(height: 28).background(.bar)
    }

    private func panelTitle(_ title: String, icon: String) -> some View {
        HStack { Image(systemName: icon); Text(title); Spacer() }
            .font(.callout.weight(.semibold)).foregroundStyle(.secondary).padding(12)
    }
}

private final class PreviewCache {
    struct Preview {
        let result: String
        let lines: [PlistSourceLine]
        let targets: [Int]
    }

    // Opening or saving creates a new document ID for each immutable plist snapshot.
    private var last: (UUID, [String], Bool, Preview)?

    func value(_ document: PlistDocument, ids: [String], originalOnly: Bool) -> Preview {
        if let last, last.0 == document.id, last.1 == ids, last.2 == originalOnly { return last.3 }
        let original = document.preview(for: [])
        let result = ids.isEmpty ? original : document.preview(for: ids)
        let lines = PlistSourceDiff.lines(original: original, result: originalOnly ? original : result)
        let preview = Preview(result: result, lines: lines, targets: PlistSourceDiff.targets(in: lines))
        last = (document.id, ids, originalOnly, preview)
        return preview
    }
}
