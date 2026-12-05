import Foundation

struct RevealUnits {
    private(set) var codes: [Int] = []
    private(set) var wordStarts: [Bool] = []
    private(set) var opens: [Bool] = []
    private(set) var closes: [Bool] = []
    private(set) var characters: [Int32] = []

    var count: Int {
        codes.count
    }

    init(_ text: String, mapsCharacters: Bool = false) {
        var prefix = ""
        var prefixLength = 0
        var lastOnLine = -1
        var afterSpace = true
        for character in text {
            if character.isNewline {
                if lastOnLine >= 0 {
                    closes[lastOnLine] = true
                }
                lastOnLine = -1
                prefix = ""
                prefixLength = 0
                afterSpace = true
                if mapsCharacters {
                    characters.append(Int32(max(codes.count - 1, 0)))
                }
                continue
            }
            if Self.isUnit(character) {
                opens.append(prefixLength <= Self.prefixLimit && Self.isListPrefix(prefix))
                codes.append(Self.code(character))
                wordStarts.append(afterSpace)
                closes.append(false)
                lastOnLine = codes.count - 1
                afterSpace = false
            } else if character.isWhitespace {
                afterSpace = true
            }
            if mapsCharacters {
                characters.append(Int32(max(codes.count - 1, 0)))
            }
            if prefixLength <= Self.prefixLimit {
                prefix.append(character)
                prefixLength += 1
            }
        }
        if lastOnLine >= 0 {
            closes[lastOnLine] = true
        }
    }

    func lastMatch(of needle: [Int]) -> Int? {
        let length = needle.count
        guard length > 0, length <= count else { return nil }
        var found: Int?
        var index = count - length
        while index >= 0 {
            if opens[index], closes[index + length - 1], codes[index] == needle[0],
               codes[index..<(index + length)].elementsEqual(needle) {
                if found != nil {
                    return nil
                }
                found = index
            }
            index -= 1
        }
        return found
    }

    private static let prefixLimit = 32

    static func isUnit(_ character: Character) -> Bool {
        !character.isWhitespace && character != "*" && character != "_" && character != "`" && character != "~"
    }

    static func code(_ character: Character) -> Int {
        let scalars = character.unicodeScalars
        if scalars.count == 1, let scalar = scalars.first {
            return Int(scalar.value)
        }
        return 0x110000 + (character.hashValue & 0xFFFF_FFFF)
    }

    static func isListPrefix(_ prefix: String) -> Bool {
        var rest = Substring(prefix).drop { $0 == " " || $0 == "\t" }
        if rest.isEmpty {
            return true
        }
        if let first = rest.first, first == "-" || first == "+" || first == "*" {
            rest = rest.dropFirst()
        } else {
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty, digits.count <= 9 else { return false }
            rest = rest.dropFirst(digits.count)
            guard let delimiter = rest.first, delimiter == "." || delimiter == ")" else { return false }
            rest = rest.dropFirst()
        }
        guard let gap = rest.first, gap == " " || gap == "\t" else { return false }
        rest = rest.drop { $0 == " " || $0 == "\t" }
        if rest.isEmpty {
            return true
        }
        guard rest.hasPrefix("[ ]") || rest.hasPrefix("[x]") || rest.hasPrefix("[X]") else { return false }
        let after = rest.dropFirst(3)
        guard let space = after.first, space == " " || space == "\t" else { return false }
        return after.allSatisfy { $0 == " " || $0 == "\t" }
    }
}

struct RevealSchedule {
    static let fade = 0.32
    static let maxLag = 0.45

    private(set) var base: Int
    private(set) var times: [Double] = []
    private var front = -Double.infinity
    private var lastArrival: Double?
    private var gap = 0.1

    init(total: Int = 0) {
        base = total
    }

    var total: Int {
        base + times.count
    }

    var settleTime: Double? {
        times.last.map { $0 + Self.fade }
    }

    mutating func reset(total: Int) {
        base = total
        times = []
    }

    mutating func append(_ wordStarts: ArraySlice<Bool>, at now: Double) {
        guard !wordStarts.isEmpty else { return }
        if let lastArrival {
            gap = gap * 0.6 + min(max(now - lastArrival, 0.03), 0.6) * 0.4
        }
        lastArrival = now
        let start = max(now, front)
        let span = max(0, min(min(max(gap, 0.06), 0.35), now + Self.maxLag - start))
        var words = 0
        for (offset, isStart) in wordStarts.enumerated() where offset == 0 || isStart {
            words += 1
        }
        var word = -1
        times.reserveCapacity(times.count + wordStarts.count)
        for (offset, isStart) in wordStarts.enumerated() {
            if offset == 0 || isStart {
                word += 1
            }
            times.append(start + span * Double(word) / Double(words))
        }
        front = start + span
    }

    mutating func truncate(_ count: Int) {
        guard count > 0 else { return }
        let dropped = min(count, times.count)
        times.removeLast(dropped)
        base = max(0, base - (count - dropped))
    }

    mutating func prune(below unit: Int) {
        let dropped = min(max(unit - base, 0), times.count)
        guard dropped > 1024 else { return }
        times.removeFirst(dropped)
        base += dropped
    }

    func time(of unit: Int) -> Double? {
        let offset = unit - base
        guard offset >= 0, offset < times.count else { return nil }
        return times[offset]
    }

    func opacity(of unit: Int, at now: Double) -> Double {
        guard let time = time(of: unit) else { return 1 }
        let progress = (now - time) / Self.fade
        if progress <= 0 {
            return 0
        }
        if progress >= 1 {
            return 1
        }
        return progress * progress * (3 - 2 * progress)
    }

    func isSettled(_ unit: Int, at now: Double) -> Bool {
        guard let time = time(of: unit) else { return true }
        return time + Self.fade <= now
    }

    func firstUnsettled(at now: Double) -> Int {
        var low = 0
        var high = times.count
        while low < high {
            let middle = (low + high) / 2
            if times[middle] + Self.fade > now {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return base + low
    }
}

struct RevealTracker {
    static let longTail = 1600
    static let keptTail = 400
    static let maxTail = 6000

    private(set) var text: String
    private(set) var units = RevealUnits("")
    private(set) var schedule = RevealSchedule()
    private(set) var offset = 0
    private(set) var start = 0
    private(set) var suspended = true
    private let plain: (String) -> String

    init(text: String, plain: @escaping (String) -> String) {
        self.text = text
        self.plain = plain
        resume()
    }

    @discardableResult
    mutating func update(_ newText: String, at now: Double) -> Bool {
        guard newText != text else { return false }
        let old = text
        text = newText
        if newText.utf8.count < start || !newText.utf8.prefix(start).elementsEqual(old.utf8.prefix(start)) {
            start = 0
            suspend()
        }
        if suspended || newText.utf8.count - start > Self.maxTail {
            suspend()
            resume()
            return true
        }
        let fresh = RevealUnits(plain(tail(from: start)))
        let growth = fresh.count - units.count
        if growth > 0 {
            schedule.append(fresh.wordStarts[(fresh.count - growth)...], at: now)
        } else if growth < 0 {
            schedule.truncate(-growth)
        }
        units = fresh
        moveBoundary(at: now)
        schedule.prune(below: min(offset, schedule.firstUnsettled(at: now)))
        return true
    }

    func snapshot(at now: Double) -> RevealSnapshot {
        RevealSnapshot(units: units, offset: offset, schedule: schedule, time: now)
    }

    private func tail(from offset: Int) -> String {
        let utf8 = text.utf8
        let index = utf8.index(utf8.startIndex, offsetBy: offset)
        return String(text[index...])
    }

    private mutating func suspend() {
        guard !suspended else { return }
        offset = schedule.total
        units = RevealUnits("")
        schedule.reset(total: offset)
        suspended = true
    }

    private mutating func resume() {
        var tailBytes = text.utf8.count - start
        if tailBytes > Self.longTail {
            guard Self.hasBlankLine(in: text.utf8.suffix(Self.longTail)),
                  let cut = Self.boundary(in: tail(from: start), keeping: 0) else { return }
            start += cut
            tailBytes -= cut
            guard tailBytes <= Self.longTail else { return }
        }
        units = RevealUnits(plain(tail(from: start)))
        schedule.reset(total: offset + units.count)
        suspended = false
    }

    private static func hasBlankLine(in bytes: Substring.UTF8View) -> Bool {
        var afterNewline = false
        var blank = false
        for byte in bytes {
            if byte == 10 {
                if afterNewline, blank {
                    return true
                }
                afterNewline = true
                blank = true
            } else if byte != 32, byte != 9, byte != 13 {
                blank = false
            }
        }
        return false
    }

    private mutating func moveBoundary(at now: Double) {
        let tailBytes = text.utf8.count - start
        guard tailBytes > Self.longTail, units.count > 0 else { return }
        let unsettled = schedule.total - schedule.firstUnsettled(at: now)
        let bytesPerUnit = Double(tailBytes) / Double(units.count)
        let kept = max(Self.keptTail, Int(Double(unsettled) * bytesPerUnit * 1.25) + 200)
        guard tailBytes - kept > Self.keptTail,
              let cut = Self.boundary(in: tail(from: start), keeping: kept) else { return }
        let candidate = RevealUnits(plain(tail(from: start + cut)))
        guard candidate.count <= units.count,
              units.codes.suffix(candidate.count).elementsEqual(candidate.codes) else { return }
        let departed = units.count - candidate.count
        guard schedule.firstUnsettled(at: now) >= offset + departed else { return }
        start += cut
        offset += departed
        units = candidate
    }

    static func boundary(in tail: String, keeping kept: Int) -> Int? {
        let limit = tail.utf8.count - kept
        guard limit > 0 else { return nil }
        var best: Int?
        var fence: (marker: Character, length: Int)?
        var previousBlank = false
        var offset = 0
        for line in tail.split(separator: "\n", omittingEmptySubsequences: false) {
            let lineStart = offset
            offset += line.utf8.count + 1
            if lineStart > limit {
                break
            }
            let trimmed = line.drop { $0 == " " }
            let indent = line.utf8.count - trimmed.utf8.count
            if let open = fence {
                if indent < 4, let closing = fenceRun(trimmed), closing.marker == open.marker,
                   closing.length >= open.length, trimmed.dropFirst(closing.length).allSatisfy({ $0.isWhitespace }) {
                    fence = nil
                }
                previousBlank = false
                continue
            }
            let blank = trimmed.allSatisfy { $0.isWhitespace }
            if !blank, previousBlank, indent == 0, lineStart > 0, line.first != "\t" {
                best = lineStart
            }
            if indent < 4, let opening = fenceRun(trimmed) {
                if opening.marker == "~" || !trimmed.dropFirst(opening.length).contains("`") {
                    fence = opening
                }
            }
            previousBlank = blank
        }
        return best
    }

    private static func fenceRun(_ line: Substring) -> (marker: Character, length: Int)? {
        guard let marker = line.first, marker == "`" || marker == "~" else { return nil }
        let length = line.prefix { $0 == marker }.count
        return length >= 3 ? (marker, length) : nil
    }
}

struct RevealSnapshot {
    let units: RevealUnits
    let offset: Int
    let schedule: RevealSchedule
    let time: Double

    var settleTime: Double? {
        guard let settle = schedule.settleTime, settle > time else { return nil }
        return settle
    }

    func locate(_ text: RevealUnits) -> Int? {
        guard let index = units.lastMatch(of: text.codes) else { return nil }
        let first = offset + index
        guard !schedule.isSettled(first + text.count - 1, at: time) else { return nil }
        return first
    }
}

struct RevealFade {
    let first: Int
    let characters: [Int32]
    let schedule: RevealSchedule

    func opacity(glyph: Int, of glyphs: Int, at now: Double) -> Double {
        guard !characters.isEmpty, glyphs > 0 else { return 1 }
        let index = glyphs == characters.count ? glyph : glyph * characters.count / glyphs
        let character = characters[min(max(index, 0), characters.count - 1)]
        return schedule.opacity(of: first + Int(character), at: now)
    }
}
