/// A snapshot of the plain text, with one insertion per extended grapheme cluster.
public struct TypingPlan: Sendable {
    public struct Step: Equatable, Sendable {
        public let text: String
        public let pauseAfter: Bool
    }

    public let text: String
    public let steps: [Step]

    public init(_ raw: String) {
        // Swift treats CRLF as one Character. Leave all other whitespace intact.
        let characters: [Character] = raw.map { $0 == "\r\n" || $0 == "\r" ? "\n" : $0 }
        text = String(characters)
        let pauses = Self.sentenceEnds(in: characters)
        steps = characters.enumerated().map { index, character in
            Step(text: String(character), pauseAfter: pauses.contains(index))
        }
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
