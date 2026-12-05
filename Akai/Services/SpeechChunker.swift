import Foundation

struct SpeechChunker {
    var longest = 300
    private(set) var consumed = 0

    mutating func feed(_ text: String, final: Bool) -> [String] {
        let scalars = Array(text.unicodeScalars)
        guard consumed < scalars.count else { return [] }
        var sentences: [String] = []
        var start = consumed
        var fence = false
        var index = consumed
        while index < scalars.count {
            if scalars[index] == "`", index + 2 < scalars.count, scalars[index + 1] == "`", scalars[index + 2] == "`" {
                fence.toggle()
                index += 3
                continue
            }
            if !fence {
                let scalar = scalars[index]
                var boundary = scalar == "\n"
                if !boundary, Self.terminators.contains(scalar), index + 1 < scalars.count, Self.isSpace(scalars[index + 1]) {
                    boundary = true
                }
                if boundary {
                    Self.emit(scalars[start...index], into: &sentences)
                    start = index + 1
                }
            }
            index += 1
        }
        if final {
            Self.emit(scalars[start..<scalars.count], into: &sentences)
            start = scalars.count
        } else if !fence, scalars.count - start > longest {
            if let space = (start + 1..<scalars.count).last(where: { Self.isSpace(scalars[$0]) }) {
                Self.emit(scalars[start...space], into: &sentences)
                start = space + 1
            }
        }
        consumed = start
        return sentences
    }

    private static let terminators: Set<Unicode.Scalar> = [".", "!", "?", "…", ";", ":"]

    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace
    }

    private static func emit(_ slice: ArraySlice<Unicode.Scalar>, into sentences: inout [String]) {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: slice)
        let raw = String(view).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.hasPrefix("|") else { return }
        let plain = SpeechText.plain(raw)
        guard plain.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) else { return }
        sentences.append(plain)
    }
}

struct SpeechCaptions {
    private var entries: [(text: String, buffers: Int)] = []

    var current: String? {
        entries.first?.text
    }

    var isEmpty: Bool {
        entries.isEmpty
    }

    mutating func scheduled(_ text: String, newSentence: Bool) -> String? {
        let wasEmpty = entries.isEmpty
        if newSentence || entries.isEmpty {
            entries.append((text, 1))
        } else {
            entries[entries.count - 1].buffers += 1
        }
        return wasEmpty ? text : nil
    }

    mutating func played() -> (finished: String?, next: String?) {
        guard !entries.isEmpty else { return (nil, nil) }
        entries[0].buffers -= 1
        guard entries[0].buffers <= 0 else { return (nil, nil) }
        let finished = entries.removeFirst().text
        return (finished, entries.first?.text)
    }

    mutating func removeAll() {
        entries.removeAll()
    }
}
