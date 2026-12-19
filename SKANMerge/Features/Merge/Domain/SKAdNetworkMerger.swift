import Foundation

struct SKAdNetworkMerger {
    private let extractor: SKAdNetworkIdentifierExtractor

    init(extractor: SKAdNetworkIdentifierExtractor = SKAdNetworkIdentifierExtractor()) {
        self.extractor = extractor
    }

    func merge(snippets: [String]) -> MergedSKAdNetworkItems {
        let identifiers = Array(Set(snippets.flatMap { extractor.extract(from: $0) })).sorted()
        return MergedSKAdNetworkItems(identifiers: identifiers)
    }
}
