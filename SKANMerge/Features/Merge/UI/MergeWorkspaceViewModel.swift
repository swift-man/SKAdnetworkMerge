import Foundation
import Observation

@MainActor
@Observable
final class MergeWorkspaceViewModel {
    var tabs: [MergeInputTab] {
        didSet { refresh() }
    }
    private(set) var mergedResult = MergedSKAdNetworkItems(identifiers: [])
    private var counts: [MergeInputTab.ID: Int] = [:]
    @ObservationIgnored private var cache: [MergeInputTab.ID: (text: String, ids: [String])] = [:]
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
        refresh()
    }

    private func refresh() {
        var updated: [MergeInputTab.ID: (text: String, ids: [String])] = [:]
        for tab in tabs {
            if let saved = cache[tab.id], saved.text == tab.text {
                updated[tab.id] = saved
            } else {
                updated[tab.id] = (tab.text, merger.merge(snippets: [tab.text]).identifiers)
            }
        }
        cache = updated
        counts = updated.mapValues { $0.ids.count }
        let result = MergedSKAdNetworkItems(identifiers: Set(updated.values.flatMap { $0.ids }).sorted())
        if result != mergedResult {
            mergedResult = result
            copyFeedbackMessage = ""
        }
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
        counts[tabID] ?? 0
    }
}
