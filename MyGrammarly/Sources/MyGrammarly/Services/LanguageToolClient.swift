import Foundation

struct LanguageToolClient: Sendable {
    let baseURL: String

    init(baseURL: String = "http://localhost:8081") {
        self.baseURL = baseURL
    }

    func check(text: String) async throws -> [GrammarError] {
        debugLog("[LT] checking \(text.count) chars...")
        var request = URLRequest(url: URL(string: "\(baseURL)/v2/check")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 10

        let body = "language=en-US&text=\(text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text)"
        request.httpBody = Data(body.utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw LanguageToolError.invalidResponse
        }

        return try Self.parseResponse(data: data, originalText: text)
    }

    static func parseResponse(data: Data, originalText: String) throws -> [GrammarError] {
        let decoded = try JSONDecoder().decode(LTResponse.self, from: data)
        return decoded.matches.compactMap { match in
            guard let replacement = match.replacements.first?.value else { return nil }
            let offset = match.offset
            let length = match.length
            // Extract original text from the source
            let start = originalText.index(originalText.startIndex, offsetBy: offset, limitedBy: originalText.endIndex)
            let end = start.flatMap { originalText.index($0, offsetBy: length, limitedBy: originalText.endIndex) }
            let original: String
            if let start, let end {
                original = String(originalText[start..<end])
            } else {
                original = "?"
            }
            let reason = match.shortMessage.isEmpty ? String(match.message.prefix(40)) : match.shortMessage
            return GrammarError(
                original: original,
                correction: replacement,
                reason: reason,
                offset: offset,
                length: length
            )
        }
    }
}

enum LanguageToolError: Error {
    case invalidResponse
}

// MARK: - LanguageTool API response types

private struct LTResponse: Decodable {
    let matches: [LTMatch]
}

private struct LTMatch: Decodable {
    let message: String
    let shortMessage: String
    let replacements: [LTReplacement]
    let offset: Int
    let length: Int
}

private struct LTReplacement: Decodable {
    let value: String
}
