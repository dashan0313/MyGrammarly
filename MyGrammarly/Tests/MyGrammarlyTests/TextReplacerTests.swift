import Testing
@testable import MyGrammarly

@Suite("TextReplacer")
struct TextReplacerTests {
    @Test func applySingleFix() {
        let text = "I buyed a car"
        let error = GrammarError(original: "buyed", correction: "bought", reason: "test", offset: 2, length: 5)
        let result = TextReplacer.applyFix(to: text, error: error)
        #expect(result == "I bought a car")
    }

    @Test func applyMultipleFixes() {
        let text = "I has buyed stuffs"
        let errors = [
            GrammarError(original: "has", correction: "have", reason: "t", offset: 2, length: 3),
            GrammarError(original: "buyed", correction: "bought", reason: "t", offset: 6, length: 5),
            GrammarError(original: "stuffs", correction: "stuff", reason: "t", offset: 12, length: 6),
        ]
        let result = TextReplacer.applyAllFixes(to: text, errors: errors)
        #expect(result == "I have bought stuff")
    }

    @Test func reverseOrderPreservesOffsets() {
        let text = "teh cat sat on teh mat"
        let errors = [
            GrammarError(original: "teh", correction: "the", reason: "t", offset: 0, length: 3),
            GrammarError(original: "teh", correction: "the", reason: "t", offset: 15, length: 3),
        ]
        let result = TextReplacer.applyAllFixes(to: text, errors: errors)
        #expect(result == "the cat sat on the mat")
    }

    @Test func outOfBoundsReturnsOriginal() {
        let text = "hello"
        let error = GrammarError(original: "xyz", correction: "abc", reason: "t", offset: 100, length: 3)
        let result = TextReplacer.applyFix(to: text, error: error)
        #expect(result == "hello")
    }

    @Test func correctionWithDifferentLength() {
        let text = "I doesnt like it"
        let error = GrammarError(original: "doesnt", correction: "don't", reason: "t", offset: 2, length: 6)
        let result = TextReplacer.applyFix(to: text, error: error)
        #expect(result == "I don't like it")
    }
}
