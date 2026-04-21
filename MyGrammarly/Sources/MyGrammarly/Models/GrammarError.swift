import Foundation

struct GrammarError: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case grammar   // red underline (LanguageTool)
        case polish    // tan/brown-yellow underline (LLM)
    }

    let original: String
    let correction: String
    let reason: String
    let offset: Int
    let length: Int
    var kind: Kind = .grammar

    var id: String { "\(kind.rawValue):\(offset):\(length):\(original)" }

    // Custom decoder: `kind` is optional in JSON (defaults to .grammar)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        original = try c.decode(String.self, forKey: .original)
        correction = try c.decode(String.self, forKey: .correction)
        reason = try c.decode(String.self, forKey: .reason)
        offset = try c.decode(Int.self, forKey: .offset)
        length = try c.decode(Int.self, forKey: .length)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .grammar
    }

    init(original: String, correction: String, reason: String, offset: Int, length: Int, kind: Kind = .grammar) {
        self.original = original
        self.correction = correction
        self.reason = reason
        self.offset = offset
        self.length = length
        self.kind = kind
    }
}
