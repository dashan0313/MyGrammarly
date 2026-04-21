import Foundation

enum PolishClientError: Error, LocalizedError {
    case connectionFailed(String)
    case invalidResponse
    case jsonParseError(String)

    var errorDescription: String? {
        switch self {
        case .connectionFailed(let msg): "Connection failed: \(msg)"
        case .invalidResponse: "Invalid response from Ollama"
        case .jsonParseError(let msg): "JSON parse error: \(msg)"
        }
    }
}

struct PolishClient: Sendable {
    let baseURL: String
    let model: String

    init(baseURL: String = "http://localhost:11434", model: String = "gemma3:4b") {
        self.baseURL = baseURL
        self.model = model
    }

    func check(text: String) async throws -> [GrammarError] {
        debugLog("[Polish] checking text: \(text.prefix(60))...")
        let request = buildRequest(text: text)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            debugLog("[Polish] connection failed: \(error)")
            throw PolishClientError.connectionFailed(error.localizedDescription)
        }
        guard let httpResponse = response as? HTTPURLResponse,
              (200 ..< 300).contains(httpResponse.statusCode) else {
            debugLog("[Polish] bad status: \((response as? HTTPURLResponse)?.statusCode ?? -1)")
            throw PolishClientError.invalidResponse
        }
        debugLog("[Polish] got response: \(data.count) bytes")
        var errors = try parseResponse(data: data)
        // Tag as polish + fix offsets by searching for original text
        errors = errors.compactMap { error in
            var e = error
            e.kind = .polish
            // Don't trust LLM offsets — find the actual position
            if let range = text.range(of: e.original) {
                e = GrammarError(
                    original: e.original,
                    correction: e.correction,
                    reason: e.reason,
                    offset: text.distance(from: text.startIndex, to: range.lowerBound),
                    length: text.distance(from: range.lowerBound, to: range.upperBound),
                    kind: .polish
                )
            }
            return e
        }
        debugLog("[Polish] parsed \(errors.count) suggestions")
        return errors
    }

    private func buildRequest(text: String) -> URLRequest {
        let url = URL(string: "\(baseURL)/api/generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let systemPrompt = """
        You are an English writing style improver. Find phrases that can be written more clearly, concisely, or naturally. Do NOT report spelling or grammar errors.

        Return ONLY a JSON array. Each object:
        - "original": exact text to improve
        - "correction": improved version
        - "reason": brief explanation (under 10 words)
        - "offset": character offset from start
        - "length": character length of original

        Focus on: wordiness, awkward phrasing, passive voice, redundancy.
        If the text is already well-written, return [].
        No text outside the JSON array.
        """

        let body: [String: Any] = [
            "model": model,
            "prompt": "\(systemPrompt)\n\nText to improve:\n\(text)",
            "stream": false
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    private func parseResponse(data: Data) throws -> [GrammarError] {
        struct OllamaResponse: Decodable {
            let response: String
        }

        let ollamaResponse: OllamaResponse
        do {
            ollamaResponse = try JSONDecoder().decode(OllamaResponse.self, from: data)
        } catch {
            throw PolishClientError.jsonParseError("Failed to decode Ollama envelope: \(error.localizedDescription)")
        }

        let rawResponse = stripMarkdownFences(ollamaResponse.response).trimmingCharacters(in: .whitespacesAndNewlines)
        debugLog("[Polish] raw LLM output: \(rawResponse.prefix(300))")

        guard let jsonData = rawResponse.data(using: .utf8) else {
            throw PolishClientError.jsonParseError("Cannot encode response string as UTF-8")
        }

        do {
            return try JSONDecoder().decode([GrammarError].self, from: jsonData)
        } catch {
            throw PolishClientError.jsonParseError("Failed to decode polish suggestions: \(error.localizedDescription)")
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
