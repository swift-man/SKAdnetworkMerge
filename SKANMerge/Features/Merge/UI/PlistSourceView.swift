import SwiftUI
import AppKit

struct PlistSourceView: NSViewRepresentable {
    let lines: [PlistSourceLine]
    let target: Int?

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        let view = SourceTextView(frame: scroll.contentView.bounds)
        view.isEditable = false
        view.isSelectable = true
        view.isHorizontallyResizable = true
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width, .height]
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.containerSize = view.maxSize
        view.textContainerInset = NSSize(width: 72, height: 10)
        view.allowsUndo = false
        view.isAutomaticLinkDetectionEnabled = false
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        (scroll.documentView as? SourceTextView)?.display(lines, target: target)
    }
}

final class SourceTextView: NSTextView {
    private var rows: [PlistSourceLine] = []
    private var offsets: [Int] = []
    private var focusedRow: Int?
    private let codeFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private static let tokens = try! NSRegularExpression(pattern: #""[^"]*"|</?[!?]?[A-Za-z0-9]+|[?/]?>|[^<>]+(?=</(?:key|string|integer|real|date)>)"#)

    func display(_ lines: [PlistSourceLine], target: Int?) {
        let changed = rows != lines
        guard changed || target != focusedRow else { return }
        focusedRow = target
        if changed {
            rows = lines
            offsets = []
            let source = NSMutableAttributedString()
            for row in rows {
                if !offsets.isEmpty { source.append(NSAttributedString(string: "\n", attributes: [.font: codeFont])) }
                offsets.append(source.length)
                let value = NSMutableAttributedString(string: row.text, attributes: [.font: codeFont, .foregroundColor: NSColor.textColor])
                for match in Self.tokens.matches(in: row.text, range: NSRange(location: 0, length: value.length)) {
                    let token = (row.text as NSString).substring(with: match.range)
                    let color: NSColor
                    if token.hasPrefix("\"") { color = .systemOrange }
                    else if token.hasPrefix("<") || token.hasSuffix(">") { color = .systemPink }
                    else if row.text.contains("<key>") { color = .systemTeal }
                    else { color = .systemRed }
                    value.addAttribute(.foregroundColor, value: color, range: match.range)
                }
                source.append(value)
            }
            textStorage?.setAttributedString(source)
        }
        needsDisplay = true
        if let target, offsets.indices.contains(target) {
            scrollRangeToVisible(NSRange(location: offsets[target], length: 0))
        } else if changed {
            scroll(.zero)
        }
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        NSColor.controlBackgroundColor.setFill()
        NSRect(x: 0, y: rect.minY, width: 65, height: rect.height).fill()
        guard let layoutManager, let textContainer, !offsets.isEmpty else { return }
        let origin = textContainerOrigin
        let visible = layoutManager.glyphRange(forBoundingRect: rect.offsetBy(dx: -origin.x, dy: -origin.y), in: textContainer)
        let range = layoutManager.characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        for (i, offset) in offsets.enumerated() {
            if offset > NSMaxRange(range) { break }
            if i + 1 < offsets.count && offsets[i + 1] <= range.location { continue }
            let fragment = offset == string.utf16.count ? layoutManager.extraLineFragmentRect :
                layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: offset), effectiveRange: nil)
            let y = origin.y + fragment.minY
            let row = rows[i]
            let tint: NSColor = row.change == .added ? .systemGreen : .systemRed
            if row.change != .unchanged {
                tint.withAlphaComponent(i == focusedRow ? 0.26 : 0.12).setFill()
                NSRect(x: 0, y: y, width: bounds.width, height: fragment.height).fill()
                let sign = row.change == .added ? "+" : "−"
                sign.draw(at: NSPoint(x: 51, y: y), withAttributes: [.font: codeFont, .foregroundColor: tint])
            }
            if let number = row.number {
                let label = String(number)
                let width = label.size(withAttributes: [.font: font]).width
                label.draw(at: NSPoint(x: 44 - width, y: y + 1), withAttributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
            }
        }
    }
}
