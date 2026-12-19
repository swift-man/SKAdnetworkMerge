import SwiftUI

struct PlistSourceView: View {
    let original: String
    let result: String

    var body: some View {
        let lines = PlistSourceDiff.lines(original: original, result: result)
        GeometryReader { geometry in
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        HStack(alignment: .top, spacing: 0) {
                            Text(line.number.map(String.init) ?? "")
                                .foregroundStyle(.secondary)
                                .frame(width: 48, alignment: .trailing)
                            Text(marker(line.change))
                                .foregroundStyle(tint(line.change))
                                .frame(width: 26)
                            Text(highlight(line.text.replacingOccurrences(of: "\t", with: "    ")))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.trailing, 20)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 2)
                        .frame(minWidth: geometry.size.width, alignment: .leading)
                        .background(tint(line.change).opacity(line.change == .unchanged ? 0 : 0.12))
                        .overlay(alignment: .leading) {
                            if line.change != .unchanged { tint(line.change).frame(width: 3) }
                        }
                    }
                }
                .font(.system(size: 12, design: .monospaced))
                .padding(.vertical, 10)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func marker(_ change: PlistSourceLine.Change) -> String {
        switch change { case .unchanged: ""; case .added: "+"; case .removed: "−" }
    }

    private func tint(_ change: PlistSourceLine.Change) -> Color {
        switch change { case .unchanged: .clear; case .added: .green; case .removed: .red }
    }

    private func highlight(_ text: String) -> AttributedString {
        var output = AttributedString(text)
        output.foregroundColor = .primary
        // Tokenize tags only; escaped values remain plain text.
        if let regex = try? NSRegularExpression(pattern: "<[^>]+>") {
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let range = Range(match.range, in: text),
                   let attributedRange = Range(range, in: output) {
                    output[attributedRange].foregroundColor = .purple
                }
            }
        }
        return output
    }
}
