import Foundation

struct DictationTextMerger {
    private var base: String
    private var separator: String
    private var dictated = ""
    private var written: String
    private var lastIncoming = ""
    private var consumedWords: Int?

    init(original: String) {
        base = original
        separator = Self.separator(after: original)
        written = original
    }

    mutating func merge(_ dictation: String, into current: String) -> String {
        let incoming = dictation.trimmingCharacters(in: .whitespacesAndNewlines)
        if current != written {
            let lead = dictated.isEmpty ? "" : separator + dictated
            if !lead.isEmpty, current.hasSuffix(lead) {
                base = String(current.dropLast(lead.count))
            } else {
                base = current
                consumedWords = Self.words(lastIncoming).count
                dictated = ""
            }
            separator = Self.separator(after: base)
        }
        var visible = incoming
        if let consumedWords {
            visible = Self.words(incoming).dropFirst(consumedWords).joined(separator: " ")
        }
        dictated = visible
        lastIncoming = incoming
        let result = visible.isEmpty ? base : base + separator + visible
        written = result
        return result
    }

    private static func separator(after text: String) -> String {
        guard let last = text.last else { return "" }
        return last.isWhitespace ? "" : " "
    }

    private static func words(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }
}
