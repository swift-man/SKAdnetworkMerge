import Foundation

struct PlistSourceLine: Identifiable, Equatable {
    enum Change { case unchanged, added, removed }
    let id: Int
    let number: Int?
    let text: String
    let change: Change
}

enum PlistSourceDiff {
    static func targets(in lines: [PlistSourceLine]) -> [Int] {
        lines.indices.filter {
            lines[$0].change == .added && lines[$0].text.contains(".skadnetwork</string>")
        }
    }

    static func lines(original: String, result: String) -> [PlistSourceLine] {
        let before = original.components(separatedBy: "\n")
        let after = result.components(separatedBy: "\n")
        let difference = after.difference(from: before)
        var removed = Set<Int>()
        var added = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        var lines: [PlistSourceLine] = []
        var old = 0
        var new = 0
        while old < before.count || new < after.count {
            if old < before.count && removed.contains(old) {
                lines.append(.init(id: lines.count, number: nil, text: before[old], change: .removed))
                old += 1
            } else if new < after.count && added.contains(new) {
                lines.append(.init(id: lines.count, number: new + 1, text: after[new], change: .added))
                new += 1
            } else if new < after.count {
                lines.append(.init(id: lines.count, number: new + 1, text: after[new], change: .unchanged))
                old += 1
                new += 1
            } else {
                break
            }
        }
        return lines
    }
}
