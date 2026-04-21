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
    var kind: Kind = .grammar  // default for backward compat

    var id: String { "\(kind.rawValue):\(offset):\(length):\(original)" }
}
