import AppKit

protocol PasteboardWriting {
    func copy(_ string: String)
}

struct PasteboardService: PasteboardWriting {
    func copy(_ string: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
    }
}
