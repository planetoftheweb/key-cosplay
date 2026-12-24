
import Foundation

struct TypingPlanTests {
    func manualRehearsalClip() throws {
        let raw = try String(contentsOfFile: "Tests/Fixtures/Demo.swift", encoding: .utf8)
        let code = "\n\nif true {\n\tprint(\"Café 👋🏽  $5\")\n}\n"
        let expected = "// First  sentence. Ready?" + code
        expect(raw.utf8.elementsEqual(expected.replacingOccurrences(of: "\n", with: "\r\n").utf8))
        expect(chunks(raw) == ["// First  sentence.", " Ready?", code])
        expect(TypingPlan(raw).text.utf8.elementsEqual(expected.utf8))
    }

    func preservesWhitespaceAndNormalizesLineEndings() {
        let plan = TypingPlan("  \tAlpha\r\n\r\n\t  Beta\rGamma\n\n\u{00a0}\u{2028} \t")
        let expected = "  \tAlpha\n\n\t  Beta\nGamma\n\n\u{00a0}\u{2028} \t"
        expect(plan.text == expected)
        expect(plan.steps.map(\.text).joined() == expected)
        expect(TypingPlan("").steps.isEmpty)
        expect(TypingPlan(" \n\t").steps.count == 2)
    }

    func keepsGraphemesAndOriginalUnicodeScalars() {
        let glyphs = ["👩🏽‍💻", "🇵🇷", "e\u{301}", "é", "界", "क", "م"]
        let source = glyphs.joined()
        let plan = TypingPlan(source)
        let output = plan.steps.map(\.text)
        expect(output.flatMap { $0.map(String.init) } == glyphs)
        // String equality alone allows composed and decomposed forms to compare equal.
        expect(Array(output.joined().utf8) == Array(source.utf8))
    }

    func preservesCodeAndSpecialCharacters() {
        let code = "let x = obj?.value ?? 3.14\n\tprint(\"$&<>\\\\{}[]%#@\")\n\n// https://a.b/?q=test"
        expect(chunks(code) == [code])
    }

    func waitsAfterClosersAndKeepsEverySeparator() {
        let text = "He said “Really?!”\r\n\r\nYes...  No.\tLast one!  \n"
        expect(chunks(text) == ["He said “Really?!”", "\n\nYes...", "  No.", "\tLast one!  \n"])
        expect(chunks("One sentence.  ") == ["One sentence.  "])
        expect(chunks("A\n\nB") == ["A\n\nB"])
    }

    func skipsCommonAbbreviationsAndDecimals() {
        let first = "Dr. Li teaches in the U.S. about e.g. version 1.2.3."
        expect(chunks(first + " Next!") == [first, " Next!"])
    }

    func recognizesMultilingualSentenceMarks() {
        expect(chunks("「你好！」次です。Ready… ماذا؟ Done") == ["「你好！」", "次です。", "Ready…", " ماذا؟", " Done"])
    }

    private func chunks(_ text: String) -> [String] {
        var result = [""]
        for step in TypingPlan(text).steps {
            result[result.count - 1] += step.text
            if step.pauseAfter { result.append("") }
        }
        return result
    }
}
