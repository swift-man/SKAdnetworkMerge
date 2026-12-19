import SwiftUI

struct PlistWorkspaceView: View {
    @Bindable var model: PlistWorkspaceModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previewMode = "소스"

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                navigator.frame(minWidth: 180, idealWidth: 220, maxWidth: 300)
                VStack(spacing: 0) {
                    tabStrip
                    editor
                }.frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
                inspector.frame(minWidth: 260, idealWidth: 290, maxWidth: 360)
            }
            Divider()
            console
                .frame(height: 150)
                .frame(height: model.showConsole ? 150 : 0, alignment: .bottom)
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
            ToolbarItem(placement: .principal) {
                Text("SKANMerge").font(.headline)
            }
            ToolbarItemGroup {
                Button { Task { await model.sync() } } label: { Label("동기화", systemImage: "arrow.triangle.2.circlepath") }
                    .disabled(model.isSyncing)
                Button { model.showCatalog = true } label: { Label("데이터 관리", systemImage: "externaldrive") }
                Button(action: model.save) { Label("저장", systemImage: "square.and.arrow.down") }
                    .disabled(model.current == nil)
            }
        }
        .sheet(isPresented: $model.showCatalog) { CatalogManagerView(model: model) }
        .task { if !model.repository.isEmpty { await model.sync() } }
    }

    private var navigator: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelTitle("FILES", icon: "sidebar.left")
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
                Text("\(model.documents.count) files").foregroundStyle(.secondary)
            }.buttonStyle(.borderless).padding(10)
        }
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(model.documents) { document in
                    Button { model.selectedID = document.id } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text")
                            Text(document.title)
                            if model.isDirty(document) { Text("•").foregroundStyle(.orange) }
                        }.padding(.horizontal, 14).padding(.vertical, 10)
                            .background(model.selectedID == document.id ? Color.accentColor.opacity(0.1) : Color.clear)
                    }.buttonStyle(.plain)
                    Divider()
                }
            }
        }.frame(height: 36).background(.bar)
    }

    @ViewBuilder private var editor: some View {
        if let document = model.current {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(document.title).font(.headline)
                    Spacer()
                    Picker("미리보기", selection: $previewMode) {
                        Text("소스 · 변경사항").tag("소스")
                        Text("원본").tag("원본")
                    }.pickerStyle(.segmented).frame(width: 240)
                }.padding(12)
                Text(document.url?.path ?? "새 문서 · 저장 위치 미지정")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).padding(.horizontal, 12).padding(.bottom, 10)
                Divider()
                HStack {
                    Text("추가 \(model.additions(for: document).count)개 · 기존 중복 \(document.duplicateCount)개 보존")
                    Spacer()
                    Text("+ 추가").foregroundStyle(.green)
                    Text("− 제거").foregroundStyle(.red)
                }.font(.caption).padding(.horizontal, 12).padding(.vertical, 6)
                PlistSourceView(
                    original: document.preview(for: []),
                    result: document.preview(for: previewMode == "원본" ? [] : model.requestedIDs(for: document))
                )
                Text("정규화된 XML 미리보기 · 저장 시 XML 공백과 주석은 재작성될 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 6)
                Divider()
                HStack {
                    Button("변경 취소", action: model.discard)
                    Spacer()
                    Text(model.isDirty(document) ? "저장 전" : "저장됨").foregroundStyle(.secondary)
                    Button("결과 복사") { PasteboardService().copy(document.preview(for: model.requestedIDs(for: document))) }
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
        VStack(alignment: .leading, spacing: 0) {
            panelTitle("AD SERVICES", icon: "sidebar.right")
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
                    Text("광고 SDK / 네트워크").font(.headline)
                    ForEach(AdService.networks) { service in
                        VStack(alignment: .leading, spacing: 5) {
                            Toggle(service.name, isOn: Binding(
                                get: { model.current?.selectedSources.contains(service.id) ?? false },
                                set: { model.selectSource(service.id, enabled: $0) }
                            )).toggleStyle(.checkbox)
                                .disabled(model.current == nil || !model.catalog.entries.contains { $0.id == service.id })
                            sourceDetails(service)
                        }
                    }
                    Divider()
                    Button("공식 데이터 검토 / 등록") { model.showCatalog = true }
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
                Text("ACTIVITY").font(.caption.weight(.semibold))
                Spacer()
                Button("지우기") { model.logs.removeAll() }.buttonStyle(.borderless)
            }.padding(.horizontal, 12).padding(.vertical, 6)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(model.logs) { entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(entry.date, style: .time).foregroundStyle(.secondary)
                                Image(systemName: entry.isError ? "exclamationmark.triangle.fill" : "checkmark.circle")
                                Text(entry.message).textSelection(.enabled)
                            }.foregroundStyle(entry.isError ? Color.orange : Color.primary).id(entry.id)
                        }
                    }.font(.system(size: 11, design: .monospaced)).padding(.horizontal, 12).padding(.bottom, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.onChange(of: model.logs.count) { if let id = model.logs.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
            }
        }.background(Color(nsColor: .textBackgroundColor))
    }

    private var statusBar: some View {
        HStack {
            Button { model.showConsole.toggle() } label: { Image(systemName: "rectangle.bottomthird.inset.filled") }
                .buttonStyle(.borderless)
                .help(model.showConsole ? "로그창 접기" : "로그창 펼치기")
                .accessibilityLabel(model.showConsole ? "로그창 접기" : "로그창 펼치기")
                .accessibilityValue(model.showConsole ? "펼쳐짐" : "접힘")
            Text(model.isSyncing ? "동기화 중…" : "카탈로그: \(model.catalog.version)")
            Spacer()
            if let document = model.current {
                Text("추가 \(model.additions(for: document).count)개 · \(model.isDirty(document) ? "저장 전" : "저장됨")")
            }
        }.font(.caption).padding(.horizontal, 12).frame(height: 28).background(.bar)
    }

    private func panelTitle(_ title: String, icon: String) -> some View {
        HStack { Image(systemName: icon); Text(title); Spacer() }
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).padding(12)
    }
}
