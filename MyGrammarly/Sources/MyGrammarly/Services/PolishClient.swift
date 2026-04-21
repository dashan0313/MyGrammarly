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

    init(apiKey: String, model: String = "nvidia/nemotron-3-super-120b-a12b:free") {
        self.apiKey = apiKey
        self.model = model
    }

    private static let systemPrompt = """
    You are an English writing style improver. Find SHORT phrases (2-6 words) that can be simplified. Do NOT report spelling or grammar errors.

    Rules:
    - Each "original" must be a SHORT phrase (2-6 words), not a full clause or sentence
    - "original" must appear EXACTLY in the source text (character-perfect match)
    - "correction" should be a direct drop-in replacement
    - Maximum 3 suggestions per text

    Return ONLY a JSON array. Each object:
    - "original": the exact short phrase to improve (2-6 words)
    - "correction": shorter/clearer replacement
    - "reason": brief explanation (under 8 words)

    Examples of GOOD suggestions:
    - "a large number of" → "many"
    - "was being discussed by" → "discussed by"
    - "in order to" → "to"
    - "at this point in time" → "now"

    If the text is already well-written, return [].
    No text outside the JSON array.
    """

    func check(text: String) async throws -> [GrammarError] {
        debugLog("[Polish] checking \(text.count) chars via OpenRouter...")

        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30

        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": Self.systemPrompt],
                ["role": "user", "content": text]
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
        var errors = try parseResponse(data: data)

        // Fix offsets by searching for original text (LLM offsets unreliable)
        errors = errors.compactMap { error in
            guard let range = text.range(of: error.original) else {
                debugLog("[Polish] couldn't find '\(error.original.prefix(30))' in text, skipping")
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

    private func parseResponse(data: Data) throws -> [GrammarError] {
        struct OpenRouterResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String
                }
                let message: Message
            }
            let choices: [Choice]?
            let error: ResponseError?
        }
        struct ResponseError: Decodable {
            let message: String
        }

        let decoded = try JSONDecoder().decode(OpenRouterResponse.self, from: data)
        if let err = decoded.error {
            throw PolishClientError.jsonParseError(err.message)
        }
        guard let content = decoded.choices?.first?.message.content else {
            throw PolishClientError.jsonParseError("No content in response")
        }

        let cleaned = stripMarkdownFences(content).trimmingCharacters(in: .whitespacesAndNewlines)
        debugLog("[Polish] raw output: \(cleaned.prefix(200))")

        guard let jsonData = cleaned.data(using: .utf8) else {
            throw PolishClientError.jsonParseError("Cannot encode as UTF-8")
        }

        // LLM returns without offset/length — decode a simpler struct
        struct Suggestion: Decodable {
            let original: String
            let correction: String
            let reason: String
        }
        let suggestions = try JSONDecoder().decode([Suggestion].self, from: jsonData)
        return suggestions.map {
            GrammarError(original: $0.original, correction: $0.correction, reason: $0.reason, offset: 0, length: 0)
        }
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
