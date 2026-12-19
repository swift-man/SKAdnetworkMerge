import SwiftUI

@main
struct SKANMergeApp: App {
    @NSApplicationDelegateAdaptor(WorkspaceAppDelegate.self) private var appDelegate
    @State private var viewModel = PlistWorkspaceModel()
    @State private var textViewModel = MergeWorkspaceViewModel()

    var body: some Scene {
        Window("SKANMerge", id: "workspace") {
            PlistWorkspaceView(model: viewModel)
                .onAppear { appDelegate.model = viewModel }
        }
        .defaultSize(width: 1440, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Info.plist 열기…", action: viewModel.openFiles).keyboardShortcut("o")
                Button("새 Info.plist", action: viewModel.newFile).keyboardShortcut("n")
            }
            CommandGroup(replacing: .saveItem) {
                Button("저장", action: viewModel.save).keyboardShortcut("s").disabled(viewModel.current == nil)
            }
        }
        Window("텍스트 병합", id: "text-merge") {
            MergeWorkspaceView(viewModel: textViewModel)
        }
        .defaultSize(width: 1200, height: 720)
    }
}

@MainActor
final class WorkspaceAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: PlistWorkspaceModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.documents.contains(where: { model.isDirty($0) }) else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "저장하지 않은 변경사항이 있습니다."
        alert.informativeText = "계속 편집하거나 변경사항을 버리고 종료할 수 있습니다."
        alert.addButton(withTitle: "계속 편집")
        alert.addButton(withTitle: "버리고 종료")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}
