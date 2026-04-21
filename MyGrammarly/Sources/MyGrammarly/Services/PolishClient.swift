import Foundation

enum PolishClientError: Error, LocalizedError {
    case connectionFailed(String)
    case invalidResponse(Int)
    case jsonParseError(String)
    case rateLimited

    var errorDescription: String? {
        switch self {
        case .connectionFailed(let msg): "Connection failed: \(msg)"
        case .invalidResponse(let code): "Invalid response (HTTP \(code))"
        case .jsonParseError(let msg): "JSON parse error: \(msg)"
        case .rateLimited: "Rate limited — will retry later"
        }
    }
}

struct PolishClient: Sendable {
    let apiKey: String
    let model: String

    init(apiKey: String, model: String = "gemini-2.0-flash") {
        self.apiKey = apiKey
        self.model = model
    }

    private static let systemPrompt = """
    You are an English writing style improver. Find phrases that can be written more clearly, concisely, or naturally. Do NOT report spelling or grammar errors.

    Return ONLY a JSON array. Each object:
    - "original": exact text to improve (must match source exactly)
    - "correction": improved version
    - "reason": brief explanation (under 10 words)
    - "offset": character offset from start
    - "length": character length of original

    Focus on: wordiness, awkward phrasing, passive voice, redundancy.
    If the text is already well-written, return [].
    No text outside the JSON array.
    """

    func check(text: String) async throws -> [GrammarError] {
        debugLog("[Polish] checking \(text.count) chars via Gemini...")
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)")!

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": "\(Self.systemPrompt)\n\nText to improve:\n\(text)"]]]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            debugLog("[Polish] connection failed: \(error)")
            throw PolishClientError.connectionFailed(error.localizedDescription)
        }

        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
        if statusCode == 429 {
            debugLog("[Polish] rate limited")
            throw PolishClientError.rateLimited
        }
        guard statusCode == 200 else {
            debugLog("[Polish] bad status: \(statusCode)")
            throw PolishClientError.invalidResponse(statusCode)
        }

        debugLog("[Polish] got response: \(data.count) bytes")
        var errors = try parseGeminiResponse(data: data)

        // Fix offsets by searching for original text (LLM offsets unreliable)
        errors = errors.compactMap { error in
            guard let range = text.range(of: error.original) else {
                debugLog("[Polish] couldn't find '\(error.original)' in text, skipping")
                return nil
            }
            return GrammarError(
                original: error.original,
                correction: error.correction,
                reason: error.reason,
                offset: text.distance(from: text.startIndex, to: range.lowerBound),
                length: text.distance(from: range.lowerBound, to: range.upperBound),
                kind: .polish
            )
        }

        debugLog("[Polish] parsed \(errors.count) suggestions")
        return errors
    }

    private func parseGeminiResponse(data: Data) throws -> [GrammarError] {
        struct GeminiResponse: Decodable {
            struct Candidate: Decodable {
                struct Content: Decodable {
                    struct Part: Decodable {
                        let text: String
                    }
                    let parts: [Part]
                }
                let content: Content
            }
            let candidates: [Candidate]?
        }

        let gemini = try JSONDecoder().decode(GeminiResponse.self, from: data)
        guard let text = gemini.candidates?.first?.content.parts.first?.text else {
            throw PolishClientError.jsonParseError("No text in Gemini response")
        }

        let cleaned = stripMarkdownFences(text).trimmingCharacters(in: .whitespacesAndNewlines)
        debugLog("[Polish] raw output: \(cleaned.prefix(200))")

        guard let jsonData = cleaned.data(using: .utf8) else {
            throw PolishClientError.jsonParseError("Cannot encode as UTF-8")
        }

        return try JSONDecoder().decode([GrammarError].self, from: jsonData)
    }

    private func stripMarkdownFences(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```json") {
            result = String(result.dropFirst("```json".count))
        } else if result.hasPrefix("```") {
            result = String(result.dropFirst("```".count))
        }
        if result.hasSuffix("```") {
            result = String(result.dropLast("```".count))
        }
        return result
    }
}
