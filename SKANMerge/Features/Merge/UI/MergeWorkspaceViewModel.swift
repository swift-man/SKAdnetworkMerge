import Foundation
import Observation

@MainActor
@Observable
final class MergeWorkspaceViewModel {
    var tabs: [MergeInputTab]
    var selectedTabID: MergeInputTab.ID?
    var copyFeedbackMessage = ""

    @ObservationIgnored
    private let merger: SKAdNetworkMerger

    @ObservationIgnored
    private let pasteboardService: any PasteboardWriting

    init(
        merger: SKAdNetworkMerger = SKAdNetworkMerger(),
        pasteboardService: any PasteboardWriting = PasteboardService(),
        initialTabs: [MergeInputTab] = [MergeInputTab(title: "입력 1")]
    ) {
        self.merger = merger
        self.pasteboardService = pasteboardService

        let resolvedTabs = initialTabs.isEmpty ? [MergeInputTab(title: "입력 1")] : initialTabs
        self.tabs = resolvedTabs
        self.selectedTabID = resolvedTabs.first?.id
    }

    var mergedResult: MergedSKAdNetworkItems {
        merger.merge(snippets: tabs.map(\.text))
    }

    var hasMergedIdentifiers: Bool {
        !mergedResult.identifiers.isEmpty
    }

    var canRemoveTab: Bool {
        tabs.count > 1
    }

    func addTab() {
        let newTab = MergeInputTab(title: "입력 \(tabs.count + 1)")
        tabs.append(newTab)
        selectedTabID = newTab.id
        copyFeedbackMessage = ""
    }

    func removeSelectedTab() {
        guard
            tabs.count > 1,
            let selectedTabID,
            let index = tabs.firstIndex(where: { $0.id == selectedTabID })
        else {
            return
        }

        tabs.remove(at: index)
        let nextIndex = min(index, tabs.count - 1)
        self.selectedTabID = tabs[nextIndex].id
        copyFeedbackMessage = ""
    }

    func copyMergedOutput() {
        guard hasMergedIdentifiers else {
            return
        }

        pasteboardService.copy(mergedResult.xmlFragment)
        copyFeedbackMessage = "병합 결과를 클립보드에 복사했습니다."
    }

    func displayTitle(for tab: MergeInputTab) -> String {
        let index = (tabs.firstIndex { $0.id == tab.id } ?? 0) + 1
        return tab.displayTitle(fallbackIndex: index)
    }

    func identifierCount(for tabID: MergeInputTab.ID) -> Int {
        guard let tab = tabs.first(where: { $0.id == tabID }) else {
            return 0
        }

        return merger.merge(snippets: [tab.text]).identifiers.count
    }
}
