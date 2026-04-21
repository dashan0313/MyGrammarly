import Foundation

enum PolishClientError: Error, LocalizedError {
    case connectionFailed(String)
    case invalidResponse(Int)
    case rateLimited

    var errorDescription: String? {
        switch self {
        case .connectionFailed(let msg): "Connection failed: \(msg)"
        case .invalidResponse(let code): "Invalid response (HTTP \(code))"
        case .rateLimited: "Rate limited"
        }
    }
}

struct PolishClient: Sendable {
    let apiKey: String
    let model: String

    init(apiKey: String, model: String = "qwen/qwen-turbo") {
        self.apiKey = apiKey
        self.model = model
    }

    func check(text: String) async throws -> [GrammarError] {
        if apiKey.isEmpty {
            debugLog("[Polish] No API key configured, skipping")
            return []
        }
        let sentences = splitSentences(text)
        var results: [GrammarError] = []

        for sentence in sentences {
            let trimmed = sentence.text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Skip short, non-English, or technical-looking lines
            if trimmed.count < 20 { continue }
            if trimmed.filter({ $0.isASCII && $0.isLetter }).count < trimmed.count / 3 { continue }
            if trimmed.contains("://") || trimmed.hasPrefix("$") || trimmed.hasPrefix("%") { continue }

            guard let rewritten = try await rewrite(trimmed) else { continue }
            let cleanRewritten = rewritten.trimmingCharacters(in: .whitespacesAndNewlines)

            // Skip if unchanged
            if cleanRewritten == trimmed { continue }
            // Skip if only case/punctuation difference
            let normOrig = trimmed.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
            let normNew = cleanRewritten.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
            if normOrig == normNew { continue }
            // Skip if rewrite is longer (should be more concise, allow 10% growth)
            if cleanRewritten.count > Int(Double(trimmed.count) * 1.1) { continue }
            // Skip if change is too minor (less than 15% of chars changed)
            let editDistance = Self.levenshteinRatio(normOrig, normNew)
            if editDistance > 0.85 { continue }  // >85% similar = trivial change, skip

            results.append(GrammarError(
                original: trimmed,
                correction: cleanRewritten,
                reason: "Style",
                offset: sentence.offset,
                length: trimmed.count,
                kind: .polish
            ))
        }

        debugLog("[Polish] found \(results.count) style suggestions from \(sentences.count) sentences")
        return results
    }

    // MARK: - LLM rewrite

    private func rewrite(_ text: String) async throws -> String? {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20

        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": "You are a strict writing editor. Only rewrite if the text has CLEAR problems: wordiness, passive voice, redundancy, or awkward phrasing. If the text is already concise, clear, and professional, output it EXACTLY unchanged. Do not rephrase good writing. Output ONLY the text, nothing else."],
                ["role": "user", "content": text]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw PolishClientError.connectionFailed(error.localizedDescription)
        }

        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
        if statusCode == 429 { throw PolishClientError.rateLimited }
        guard statusCode == 200 else { throw PolishClientError.invalidResponse(statusCode) }

        struct Response: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]?
        }

        let decoded = try JSONDecoder().decode(Response.self, from: data)
        return decoded.choices?.first?.message.content
    }

    // MARK: - Sentence splitting

    struct Sentence {
        let text: String
        let offset: Int
    }

    private func splitSentences(_ text: String) -> [Sentence] {
        var sentences: [Sentence] = []
        var current = ""
        var offset = 0

        for (i, char) in text.enumerated() {
            current.append(char)
            if char == "." || char == "!" || char == "?" || char == "\n" {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    sentences.append(Sentence(text: trimmed, offset: offset))
                }
                current = ""
                offset = i + 1
            }
        }
        let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            sentences.append(Sentence(text: trimmed, offset: offset))
        }
        return sentences
    }

    // MARK: - Similarity check

    /// Returns ratio 0.0 (completely different) to 1.0 (identical)
    static func levenshteinRatio(_ a: String, _ b: String) -> Double {
        let a = Array(a), b = Array(b)
        let m = a.count, n = b.count
        if m == 0 && n == 0 { return 1.0 }
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in 0...m { dp[i][0] = i }
        for j in 0...n { dp[0][j] = j }
        for i in 1...m {
            for j in 1...n {
                dp[i][j] = a[i-1] == b[j-1]
                    ? dp[i-1][j-1]
                    : 1 + min(dp[i-1][j], dp[i][j-1], dp[i-1][j-1])
            }
        }
        return 1.0 - Double(dp[m][n]) / Double(max(m, n))
    }
}
