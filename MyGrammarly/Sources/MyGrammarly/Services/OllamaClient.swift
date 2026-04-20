import Foundation

enum OllamaClientError: Error, LocalizedError {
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

struct OllamaClient: Sendable {
    let baseURL: String
    let model: String

    func check(text: String) async throws -> [GrammarError] {
        debugLog("[Ollama] checking text: \(text.prefix(60))...")
        let request = OllamaClient.buildRequest(text: text, baseURL: baseURL, model: model)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            debugLog("[Ollama] connection failed: \(error)")
            throw OllamaClientError.connectionFailed(error.localizedDescription)
        }
        guard let httpResponse = response as? HTTPURLResponse,
              (200 ..< 300).contains(httpResponse.statusCode) else {
            debugLog("[Ollama] bad status: \((response as? HTTPURLResponse)?.statusCode ?? -1)")
            throw OllamaClientError.invalidResponse
        }
        debugLog("[Ollama] got response: \(data.count) bytes")
        let result = try OllamaClient.parseResponse(data: data)
        debugLog("[Ollama] parsed \(result.count) errors")
        return result
    }

    static func buildRequest(text: String, baseURL: String, model: String) -> URLRequest {
        let url = URL(string: "\(baseURL)/api/generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let systemPrompt = """
        You are a strict English grammar and spelling checker.
        Check the following text and return ONLY a JSON array of errors.
        Each error object has these fields:
        - "original": the exact wrong text as it appears
        - "correction": the corrected text
        - "reason": brief explanation (under 10 words)
        - "offset": character offset from start of text
        - "length": character length of the error

        If no errors found, return [].
        Do not include any text outside the JSON array.
        """

        let body: [String: Any] = [
            "model": model,
            "prompt": "\(systemPrompt)\n\nText to check:\n\(text)",
            "stream": false
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func parseResponse(data: Data) throws -> [GrammarError] {
        struct OllamaResponse: Decodable {
            let response: String
        }

        let ollamaResponse: OllamaResponse
        do {
            ollamaResponse = try JSONDecoder().decode(OllamaResponse.self, from: data)
        } catch {
            throw OllamaClientError.jsonParseError("Failed to decode Ollama envelope: \(error.localizedDescription)")
        }

        let rawResponse = stripMarkdownFences(ollamaResponse.response).trimmingCharacters(in: .whitespacesAndNewlines)

        guard let jsonData = rawResponse.data(using: .utf8) else {
            throw OllamaClientError.jsonParseError("Cannot encode response string as UTF-8")
        }

        do {
            return try JSONDecoder().decode([GrammarError].self, from: jsonData)
        } catch {
            throw OllamaClientError.jsonParseError("Failed to decode grammar errors: \(error.localizedDescription)")
        }
    }

    private static func stripMarkdownFences(_ text: String) -> String {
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
