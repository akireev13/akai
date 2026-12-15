import Foundation

indirect enum MarkdownBlock: Equatable {
    case paragraph(String)
    case heading(Int, String)
    case list(MarkdownList)
    case quote([MarkdownBlock])
    case code(String?, String)
    case table(MarkdownTable)
    case rule
}

struct MarkdownList: Equatable {
    var ordered: Bool
    var start: Int
    var tight: Bool
    var items: [MarkdownListItem]
}

struct MarkdownListItem: Equatable {
    var task: Bool?
    var blocks: [MarkdownBlock]
}

enum MarkdownCellAlignment: Equatable {
    case leading, center, trailing
}

struct MarkdownTable: Equatable {
    var alignments: [MarkdownCellAlignment]
    var header: [String]
    var rows: [[String]]
}

enum MarkdownBlocks {
    static func parse(_ source: String) -> [MarkdownBlock] {
        let lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map(expandTabs)
        return blocks(lines)
    }

    private struct Fence {
        let character: Character
        let count: Int
        let indent: Int
        let info: String
    }

    private struct Marker {
        let ordered: Bool
        let symbol: Character
        let number: Int
        let content: Int
        let rest: String

        func continues(_ other: Marker) -> Bool {
            ordered == other.ordered && symbol == other.symbol
        }
    }

    private static func blocks(_ lines: [String]) -> [MarkdownBlock] {
        var result: [MarkdownBlock] = []
        var paragraph: [String] = []
        var index = 0

        func flush() {
            guard !paragraph.isEmpty else { return }
            result.append(.paragraph(paragraph.joined(separator: "\n")))
            paragraph = []
        }

        while index < lines.count {
            let line = lines[index]
            if isBlank(line) {
                flush()
                index += 1
                continue
            }
            if paragraph.isEmpty, indentation(line) >= 4 {
                var code: [String] = []
                while index < lines.count, isBlank(lines[index]) || indentation(lines[index]) >= 4 {
                    code.append(isBlank(lines[index]) ? "" : dropIndent(lines[index], 4))
                    index += 1
                }
                while code.last == "" {
                    code.removeLast()
                }
                result.append(.code(nil, code.joined(separator: "\n")))
                continue
            }
            if let open = fence(line) {
                flush()
                index += 1
                var code: [String] = []
                while index < lines.count {
                    if let close = fence(lines[index]), close.character == open.character, close.count >= open.count, close.info.isEmpty {
                        index += 1
                        break
                    }
                    code.append(dropIndent(lines[index], open.indent))
                    index += 1
                }
                let language = open.info.split(separator: " ").first.map(String.init)
                result.append(.code(language, code.joined(separator: "\n")))
                continue
            }
            if let found = heading(line) {
                flush()
                result.append(.heading(found.level, found.title))
                index += 1
                continue
            }
            if !paragraph.isEmpty, let level = setext(line) {
                result.append(.heading(level, paragraph.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")))
                paragraph = []
                index += 1
                continue
            }
            if isRule(line) {
                flush()
                result.append(.rule)
                index += 1
                continue
            }
            if quoted(line) != nil {
                flush()
                var inner: [String] = []
                while index < lines.count {
                    let current = lines[index]
                    if let content = quoted(current) {
                        inner.append(content)
                    } else if !isBlank(current), let last = inner.last, !isBlank(last), !interrupts(current) {
                        inner.append(current)
                    } else {
                        break
                    }
                    index += 1
                }
                result.append(.quote(blocks(inner)))
                continue
            }
            if let found = marker(line), paragraph.isEmpty || (!found.rest.isEmpty && (!found.ordered || found.number == 1)) {
                flush()
                let parsed = list(lines, from: index, first: found)
                result.append(.list(parsed.list))
                index = parsed.next
                continue
            }
            if line.contains("|"), index + 1 < lines.count, let aligned = alignments(lines[index + 1]), cells(line).count == aligned.count {
                flush()
                let header = cells(line)
                var rows: [[String]] = []
                index += 2
                while index < lines.count, !interrupts(lines[index]) {
                    var row = cells(lines[index])
                    if row.count < header.count {
                        row += Array(repeating: "", count: header.count - row.count)
                    }
                    rows.append(Array(row.prefix(header.count)))
                    index += 1
                }
                result.append(.table(MarkdownTable(alignments: aligned, header: header, rows: rows)))
                continue
            }
            paragraph.append(line)
            index += 1
        }
        flush()
        return result
    }

    private static func list(_ lines: [String], from start: Int, first: Marker) -> (list: MarkdownList, next: Int) {
        var items: [MarkdownListItem] = []
        var index = start
        var current = first
        var tight = true
        while true {
            var content = [current.rest]
            index += 1
            var blank = false
            while index < lines.count {
                let line = lines[index]
                if isBlank(line) {
                    content.append("")
                    blank = true
                    index += 1
                    continue
                }
                if indentation(line) >= current.content {
                    content.append(dropIndent(line, current.content))
                    blank = false
                    index += 1
                    continue
                }
                if !blank, let last = content.last, !isBlank(last), marker(line) == nil, !interrupts(line) {
                    content.append(line.trimmingCharacters(in: .whitespaces))
                    index += 1
                    continue
                }
                break
            }
            var trailing = 0
            while content.count > 1, let last = content.last, isBlank(last) {
                content.removeLast()
                trailing += 1
            }
            if blankInside(content) {
                tight = false
            }
            items.append(item(content))
            guard index < lines.count, let next = marker(lines[index]), next.continues(current) else { break }
            if trailing > 0 {
                tight = false
            }
            current = next
        }
        return (MarkdownList(ordered: first.ordered, start: first.number, tight: tight, items: items), index)
    }

    private static func item(_ content: [String]) -> MarkdownListItem {
        var lines = content
        var task: Bool?
        if let first = lines.first {
            for (prefix, done) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where first.hasPrefix(prefix) {
                task = done
                lines[0] = String(first.dropFirst(prefix.count))
                break
            }
        }
        return MarkdownListItem(task: task, blocks: blocks(lines))
    }

    private static func blankInside(_ lines: [String]) -> Bool {
        var open: Fence?
        var text = false
        var gap = false
        for line in lines {
            if let current = open {
                if let close = fence(line), close.character == current.character, close.count >= current.count, close.info.isEmpty {
                    open = nil
                }
                continue
            }
            if isBlank(line) {
                gap = text
                continue
            }
            if gap, indentation(line) == 0 {
                return true
            }
            gap = false
            text = true
            open = fence(line)
        }
        return false
    }

    private static func interrupts(_ line: String) -> Bool {
        if isBlank(line) || fence(line) != nil || heading(line) != nil || isRule(line) || quoted(line) != nil {
            return true
        }
        if let found = marker(line), !found.rest.isEmpty, !found.ordered || found.number == 1 {
            return true
        }
        return false
    }

    private static func expandTabs(_ line: String) -> String {
        guard line.contains("\t") else { return line }
        var result = ""
        var column = 0
        var leading = true
        for character in line {
            if leading, character == "\t" {
                let spaces = 4 - column % 4
                result += String(repeating: " ", count: spaces)
                column += spaces
            } else {
                if character != " " {
                    leading = false
                }
                result.append(character)
                column += 1
            }
        }
        return result
    }

    private static func indentation(_ line: String) -> Int {
        var count = 0
        for character in line {
            guard character == " " else { break }
            count += 1
        }
        return count
    }

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy { $0 == " " }
    }

    private static func dropIndent(_ line: String, _ count: Int) -> String {
        String(line.dropFirst(min(count, indentation(line))))
    }

    private static func fence(_ line: String) -> Fence? {
        let indent = indentation(line)
        guard indent <= 3 else { return nil }
        let rest = line.dropFirst(indent)
        guard let first = rest.first, first == "`" || first == "~" else { return nil }
        let count = rest.prefix { $0 == first }.count
        guard count >= 3 else { return nil }
        let info = rest.dropFirst(count).trimmingCharacters(in: .whitespaces)
        if first == "`", info.contains("`") {
            return nil
        }
        return Fence(character: first, count: count, indent: indent, info: info)
    }

    private static func heading(_ line: String) -> (level: Int, title: String)? {
        let indent = indentation(line)
        guard indent <= 3 else { return nil }
        let rest = line.dropFirst(indent)
        let level = rest.prefix { $0 == "#" }.count
        guard (1...6).contains(level) else { return nil }
        let after = rest.dropFirst(level)
        guard after.isEmpty || after.first == " " else { return nil }
        var title = after.trimmingCharacters(in: .whitespaces)
        if title.allSatisfy({ $0 == "#" }) {
            title = ""
        } else if let range = title.range(of: #"\s+#+$"#, options: .regularExpression) {
            title = String(title[..<range.lowerBound])
        }
        return (level, title)
    }

    private static func setext(_ line: String) -> Int? {
        guard indentation(line) <= 3 else { return nil }
        let body = line.trimmingCharacters(in: .whitespaces)
        guard !body.isEmpty else { return nil }
        if body.allSatisfy({ $0 == "=" }) {
            return 1
        }
        if body.allSatisfy({ $0 == "-" }) {
            return 2
        }
        return nil
    }

    private static func isRule(_ line: String) -> Bool {
        guard indentation(line) <= 3 else { return false }
        let body = line.filter { $0 != " " }
        guard body.count >= 3, let first = body.first, first == "-" || first == "*" || first == "_" else { return false }
        return body.allSatisfy { $0 == first }
    }

    private static func quoted(_ line: String) -> String? {
        let indent = indentation(line)
        guard indent <= 3 else { return nil }
        var rest = line.dropFirst(indent)
        guard rest.first == ">" else { return nil }
        rest = rest.dropFirst()
        if rest.first == " " {
            rest = rest.dropFirst()
        }
        return String(rest)
    }

    private static func marker(_ line: String) -> Marker? {
        let indent = indentation(line)
        guard indent <= 3 else { return nil }
        let rest = Array(line.dropFirst(indent))
        guard let first = rest.first else { return nil }
        var width: Int
        var ordered = false
        var symbol = first
        var number = 1
        if first == "-" || first == "*" || first == "+" {
            width = 1
        } else {
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            guard (1...9).contains(digits.count), digits.count < rest.count else { return nil }
            let delimiter = rest[digits.count]
            guard delimiter == "." || delimiter == ")" else { return nil }
            ordered = true
            symbol = delimiter
            number = Int(String(digits)) ?? 1
            width = digits.count + 1
        }
        let after = rest.dropFirst(width)
        guard let next = after.first else {
            return Marker(ordered: ordered, symbol: symbol, number: number, content: indent + width + 1, rest: "")
        }
        guard next == " " else { return nil }
        let spaces = after.prefix { $0 == " " }.count
        let text = String(after.dropFirst(spaces))
        if text.isEmpty {
            return Marker(ordered: ordered, symbol: symbol, number: number, content: indent + width + 1, rest: "")
        }
        if spaces > 4 {
            return Marker(ordered: ordered, symbol: symbol, number: number, content: indent + width + 1, rest: String(after.dropFirst(1)))
        }
        return Marker(ordered: ordered, symbol: symbol, number: number, content: indent + width + spaces, rest: text)
    }

    private static func cells(_ line: String) -> [String] {
        var body = line.trimmingCharacters(in: .whitespaces)
        if body.hasPrefix("|") {
            body.removeFirst()
        }
        if body.hasSuffix("|"), !body.hasSuffix("\\|") {
            body.removeLast()
        }
        var result: [String] = []
        var current = ""
        let characters = Array(body)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "\\", index + 1 < characters.count, characters[index + 1] == "|" {
                current.append("|")
                index += 2
                continue
            }
            if character == "|" {
                result.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
            index += 1
        }
        result.append(current.trimmingCharacters(in: .whitespaces))
        return result
    }

    private static func alignments(_ line: String) -> [MarkdownCellAlignment]? {
        guard line.contains("|"), line.contains("-") else { return nil }
        var result: [MarkdownCellAlignment] = []
        for part in cells(line) {
            let leading = part.hasPrefix(":")
            let trailing = part.hasSuffix(":")
            let dashes = part.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            result.append(leading && trailing ? .center : trailing ? .trailing : .leading)
        }
        return result.isEmpty ? nil : result
    }
}
