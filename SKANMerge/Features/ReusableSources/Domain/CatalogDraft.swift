struct CatalogDraft: Equatable {
    var input = ""
    var sourceURL = ""

    static func acceptsResponse(from source: String, initial: CatalogEntry?,
                                selected: String, current: CatalogEntry?) -> Bool {
        source == selected && initial == current
    }
}
