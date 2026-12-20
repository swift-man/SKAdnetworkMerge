import SwiftUI

@main
struct SKANMergeApp: App {
    @NSApplicationDelegateAdaptor(WorkspaceAppDelegate.self) private var appDelegate
    @State private var viewModel = PlistWorkspaceModel()
    @State private var textViewModel = MergeWorkspaceViewModel()

    var body: some Scene {
        Window("SKANMerge", id: "workspace") {
            PlistWorkspaceView(model: viewModel)
                .focusedSceneValue(\.plistWorkspace, viewModel)
                .onAppear { appDelegate.model = viewModel }
        }
        .defaultSize(width: 1440, height: 860)
        .commands { WorkspaceCommands() }
        Window("텍스트 병합", id: "text-merge") {
            MergeWorkspaceView(viewModel: textViewModel)
                .onAppear { appDelegate.textModel = textViewModel }
        }
        .defaultSize(width: 1200, height: 720)
    }
}

private struct WorkspaceKey: FocusedValueKey {
    typealias Value = PlistWorkspaceModel
}

private extension FocusedValues {
    var plistWorkspace: PlistWorkspaceModel? {
        get { self[WorkspaceKey.self] }
        set { self[WorkspaceKey.self] = newValue }
    }
}

private struct WorkspaceCommands: Commands {
    @FocusedValue(\.plistWorkspace) private var workspace

    private var active: PlistWorkspaceModel? {
        guard let workspace, !workspace.showCatalog else { return nil }
        return workspace
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Info.plist 열기…") { active?.openFiles() }.keyboardShortcut("o").disabled(active == nil)
            Button("새 Info.plist") { active?.newFile() }.keyboardShortcut("n").disabled(active == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("저장") { active?.save() }.keyboardShortcut("s").disabled(active?.current == nil)
        }
    }
}

@MainActor
final class WorkspaceAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: PlistWorkspaceModel?
    weak var textModel: MergeWorkspaceViewModel?

    var quitWarning: String? {
        var losses = model?.unsavedItems ?? []
        if textModel?.tabs.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) == true {
            losses.append("텍스트 병합 입력")
        }
        return losses.isEmpty ? nil : "종료하면 다음 항목을 잃게 됩니다.\n" + losses.joined(separator: "\n")
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let warning = quitWarning else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "저장하지 않은 변경사항이 있습니다."
        alert.informativeText = warning
        alert.addButton(withTitle: "계속 편집")
        alert.addButton(withTitle: "버리고 종료")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}
