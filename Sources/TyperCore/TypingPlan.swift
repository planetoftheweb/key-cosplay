/// Each step is a single literal insertion, never part of a grapheme.
public struct TypingPlan: Sendable {
    public struct Step: Equatable, Sendable {
        public let text: String
        public let pauseAfter: Bool
    }

    public let text: String
    public let steps: [Step]
    /// False if a line break can't be delivered to a browser as plain text.
    public private(set) var keyboardSafe = true

    /// With keyboard delivery, a line break always travels with the next
    /// visible character. ProseMirror turns a break followed only by whitespace
    /// into Enter, which would send. macOS drops longer strings that start with
    /// a break. A trailing break has nothing to travel with, so leave it off.
    public init(_ raw: String, grouped: Bool = true, keyboard: Bool = false) {
        // Swift treats CRLF as one Character. Leave all other whitespace intact.
        var characters: [Character] = raw.map { $0 == "\r\n" || $0 == "\r" ? "\n" : $0 }
        if keyboard {
            let content = (characters.lastIndex { !$0.isWhitespace } ?? -1) + 1
            if characters[content...].contains(where: \.isNewline) {
                characters.removeSubrange(content...)
            }
        }
        text = String(characters)
        let pauses = Self.sentenceEnds(in: characters)
        var result = [Step]()
        var start = 0
        for index in characters.indices {
            let end = index + 1
            if keyboard && characters[start].isNewline {
                guard !characters[index].isWhitespace else { continue }
                let text = String(characters[start..<end])
                // A byte order mark after a break also made ProseMirror press Enter.
                let invisible = characters[index].unicodeScalars.allSatisfy(\.properties.isDefaultIgnorableCodePoint)
                if characters[start] != "\n" || text.utf16.count > 3 || invisible { keyboardSafe = false }
                result.append(Step(text: text, pauseAfter: pauses.contains(index)))
                start = end
                continue
            }
            // Keep a visible rhythm without a separate AX transaction per letter.
            // End before whitespace so a word pause never lands inside a group.
            let boundary = pauses.contains(index)
            let endsWord = end < characters.count && !characters[index].isWhitespace && characters[end].isWhitespace
            let beforeBreak = keyboard && end < characters.count && characters[end].isNewline
            // Tab is a command key to a browser unless it arrives by itself.
            let tab = keyboard && (characters[index] == "\t" || (end < characters.count && characters[end] == "\t"))
            if !grouped || end - start == 2 || boundary || endsWord || beforeBreak || tab || end == characters.count {
                result.append(Step(text: String(characters[start..<end]), pauseAfter: boundary))
                start = end
            }
        }
        steps = result
    }

    private static let unspaced = Set("。｡！？")
    private static let terminators = Set(".?!…‽⁉‼؟۔।॥").union(unspaced)
    private static let closers = Set("\"'”’»›)]}」』】）")
    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "etc", "fig"
    ]

    /// Pause after the punctuation and closing quotes, before any whitespace.
    /// Require a separator except for CJK marks, so decimals, URLs and member
    /// access stay together. Trailing whitespace never needs its own Continue.
    private static func sentenceEnds(in characters: [Character]) -> Set<Int> {
        guard let last = characters.lastIndex(where: { !$0.isWhitespace }) else { return [] }
        var pauses = Set<Int>()
        var index = 0
        while index < last {
            guard terminators.contains(characters[index]) else {
                index += 1
                continue
            }
            let start = index
            var allowsNoSpace = false
            while index < characters.count, terminators.contains(characters[index]) {
                allowsNoSpace = allowsNoSpace || unspaced.contains(characters[index])
                index += 1
            }
            let singlePeriod = index == start + 1 && characters[start] == "."
            while index < characters.count, closers.contains(characters[index]) {
                index += 1
            }
            guard index <= last, allowsNoSpace || characters[index].isWhitespace else { continue }
            // Skip standalone operators in code such as "a ? b : c" or "a ?? b".
            if characters[start] == "?", start == 0 || characters[start - 1].isWhitespace { continue }
            if singlePeriod && isAbbreviation(characters[..<start]) { continue }
            pauses.insert(index - 1)
        }
        return pauses
    }

    private static func isAbbreviation(_ prefix: ArraySlice<Character>) -> Bool {
        let token = prefix.reversed().prefix { $0.isLetter || $0 == "." }.reversed()
        if abbreviations.contains(String(token).lowercased()) { return true }
        // Dotted initials such as e.g., i.e. and U.S.
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count > 1 && parts.allSatisfy { $0.count == 1 }
    }
}
