import Foundation

struct MergeInputTab: Identifiable, Equatable {
    let id: UUID
    var title: String
    var text: String

    init(id: UUID = UUID(), title: String, text: String = "") {
        self.id = id
        self.title = title
        self.text = text
    }

    func displayTitle(fallbackIndex: Int) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "입력 \(fallbackIndex)" : trimmed
    }
}
