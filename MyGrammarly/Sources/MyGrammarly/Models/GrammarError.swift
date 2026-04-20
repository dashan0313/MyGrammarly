import Foundation

struct GrammarError: Codable, Identifiable, Equatable, Sendable {
    let original: String
    let correction: String
    let reason: String
    let offset: Int
    let length: Int

    var id: String { "\(offset):\(length):\(original)" }
}
