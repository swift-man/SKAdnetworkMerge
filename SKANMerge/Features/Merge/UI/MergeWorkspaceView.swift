import SwiftUI

struct MergeWorkspaceView: View {
    @Bindable var viewModel: MergeWorkspaceViewModel

    var body: some View {
        TabView(selection: $viewModel.selectedTabID) {
            ForEach(Array(viewModel.tabs.enumerated()), id: \.element.id) { index, tab in
                MergeEditorTabView(
                    tab: binding(for: tab),
                    displayTitle: tab.displayTitle(fallbackIndex: index + 1),
                    extractedCount: viewModel.identifierCount(for: tab.id),
                    mergedResult: viewModel.mergedResult,
                    copyFeedbackMessage: viewModel.copyFeedbackMessage,
                    onCopy: { viewModel.copyMergedOutput() }
                )
                .tabItem {
                    Label(tab.displayTitle(fallbackIndex: index + 1), systemImage: "square.text.square")
                }
                .tag(tab.id)
            }
        }
        .frame(minWidth: 1080, minHeight: 680)
        .toolbar {
            ToolbarItemGroup {
                Button {
                    viewModel.addTab()
                } label: {
                    Label("탭 추가", systemImage: "plus")
                }

                Button {
                    viewModel.removeSelectedTab()
                } label: {
                    Label("탭 삭제", systemImage: "minus")
                }
                .disabled(!viewModel.canRemoveTab)

                Divider()

                Button {
                    viewModel.copyMergedOutput()
                } label: {
                    Label("병합 결과 복사", systemImage: "doc.on.doc")
                }
                .disabled(!viewModel.hasMergedIdentifiers)
            }
        }
    }

    private func binding(for snapshot: MergeInputTab) -> Binding<MergeInputTab> {
        Binding(
            get: {
                viewModel.tabs.first { $0.id == snapshot.id } ?? snapshot
            },
            set: { updatedTab in
                guard let index = viewModel.tabs.firstIndex(where: { $0.id == snapshot.id }) else {
                    return
                }

                viewModel.tabs[index] = updatedTab
            }
        )
    }
}

private struct MergeEditorTabView: View {
    @Binding var tab: MergeInputTab

    let displayTitle: String
    let extractedCount: Int
    let mergedResult: MergedSKAdNetworkItems
    let copyFeedbackMessage: String
    let onCopy: () -> Void

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(displayTitle)
                        .font(.title2.weight(.semibold))

                    Text("현재 탭에서 \(extractedCount)개의 SKAdNetwork ID를 찾았습니다.")
                        .foregroundStyle(.secondary)
                }

                TextField("탭 이름", text: $tab.title)
                    .textFieldStyle(.roundedBorder)

                TextEditor(text: $tab.text)
                    .font(.system(.body, design: .monospaced))
                    .padding(10)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(20)
            .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("병합 결과")
                            .font(.title2.weight(.semibold))

                        Text("전체 탭에서 \(mergedResult.identifiers.count)개의 고유 ID를 병합했습니다.")
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("복사", action: onCopy)
                        .disabled(mergedResult.identifiers.isEmpty)
                }

                let invalid = mergedResult.invalidIdentifiers
                if !invalid.isEmpty {
                    Label("10자 규격에 맞지 않는 ID \(invalid.count)개도 복사됩니다.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .help(invalid.joined(separator: "\n"))
                }

                if mergedResult.identifiers.isEmpty {
                    ContentUnavailableView(
                        "병합 결과가 아직 없습니다",
                        systemImage: "tray",
                        description: Text("왼쪽 탭에 XML 조각이나 원문 텍스트를 붙여넣으면 `.skadnetwork` 값을 추출합니다.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        Text(mergedResult.xmlFragment)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }

                if !copyFeedbackMessage.isEmpty {
                    Text(copyFeedbackMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
