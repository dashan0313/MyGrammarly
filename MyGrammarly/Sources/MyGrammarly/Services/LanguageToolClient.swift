import Foundation

struct LanguageToolClient: Sendable {
    let baseURL: String

    init(baseURL: String = "https://api.languagetool.org") {
        self.baseURL = baseURL
    }

    private static let disabledRules = [
        "WHITESPACE_RULE",
        "COMMA_PARENTHESIS_WHITESPACE",
        "DOUBLE_PUNCTUATION",
        "UPPERCASE_SENTENCE_START",
    ].joined(separator: ",")

    func check(text: String) async throws -> [GrammarError] {
        debugLog("[LT] checking \(text.count) chars...")
        var request = URLRequest(url: URL(string: "\(baseURL)/v2/check")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 10

        let body = "language=en-US&level=picky&disabledRules=\(Self.disabledRules)&text=\(text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text)"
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
            let start = originalText.index(originalText.startIndex, offsetBy: offset, limitedBy: originalText.endIndex)
            let end = start.flatMap { originalText.index($0, offsetBy: length, limitedBy: originalText.endIndex) }
            let original: String
            if let start, let end {
                original = String(originalText[start..<end])
            } else {
                original = "?"
            }

            // Skip errors on lines that look like code/technical content
            if let start {
                let line = Self.lineContaining(offset: start, in: originalText)
                if Self.isTechnicalLine(line) { return nil }
            }

            // Skip case-only changes (e.g. "https" → "HTTPS")
            if original.lowercased() == replacement.lowercased() { return nil }

            // Skip if original looks like a tech term (camelCase, has dots/dashes, all lowercase single word with no spaces)
            if Self.isTechTerm(original) { return nil }

            let reason = match.shortMessage.isEmpty ? String(match.message.prefix(40)) : match.shortMessage

            // Classify: style/redundancy categories → polish, everything else → grammar
            let styleCategories: Set<String> = ["STYLE", "REDUNDANCY", "PLAIN_ENGLISH", "TYPOGRAPHY"]
            let kind: GrammarError.Kind = styleCategories.contains(match.rule.category.id) ? .polish : .grammar

            return GrammarError(
                original: original,
                correction: replacement,
                reason: reason,
                offset: offset,
                length: length,
                kind: kind
            )
        }
    }

    // Extract the full line containing a given index
    private static func lineContaining(offset: String.Index, in text: String) -> String {
        let lineStart = text[...offset].lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
        let lineEnd = text[offset...].firstIndex(of: "\n") ?? text.endIndex
        return String(text[lineStart..<lineEnd])
    }

    // Detect words that look like tech terms / proper nouns
    private static func isTechTerm(_ word: String) -> Bool {
        let trimmed = word.trimmingCharacters(in: .whitespaces)
        // camelCase or PascalCase (e.g. tailscale, macOS, iPhone)
        if trimmed.range(of: #"[a-z][A-Z]"#, options: .regularExpression) != nil { return true }
        // Contains digits mixed with letters (e.g. http2, h264)
        if trimmed.range(of: #"[a-zA-Z]\d|\d[a-zA-Z]"#, options: .regularExpression) != nil { return true }
        // Contains dots, dashes, underscores (e.g. ts.net, my-app, my_var)
        if trimmed.contains(".") || trimmed.contains("_") { return true }
        if trimmed.contains("-") && !trimmed.contains(" ") { return true }
        // All lowercase single word that looks like a tool/command name (heuristic: short, no spaces)
        // We don't filter these broadly — let LanguageTool handle real misspellings
        return false
    }

    // Detect lines that are code, commands, URLs, IPs, etc.
    private static func isTechnicalLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        // URLs
        if trimmed.contains("://") { return true }
        // IP addresses
        if trimmed.range(of: #"\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}"#, options: .regularExpression) != nil { return true }
        // MAC addresses
        if trimmed.range(of: #"[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}"#, options: .regularExpression) != nil { return true }
        // Shell prompts / commands
        if trimmed.hasPrefix("$") || trimmed.hasPrefix("%") || trimmed.hasPrefix("(base)") { return true }
        if trimmed.hasPrefix("export ") || trimmed.hasPrefix("curl ") || trimmed.hasPrefix("sudo ") { return true }
        // Pipe commands
        if trimmed.contains("|--") || trimmed.contains("|-") { return true }
        // Lines starting with known tool names
        let firstWord = trimmed.split(separator: " ").first.map(String.init) ?? ""
        if trimmed.contains(" --") || trimmed.contains(" -") && firstWord.count > 1 { return true }
        // Looks like code (many special chars relative to length)
        let specialChars = trimmed.filter { "{}[]();=<>/\\|@#$&_".contains($0) }.count
        if trimmed.count > 5 && Double(specialChars) / Double(trimmed.count) > 0.15 { return true }
        return false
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
    let rule: LTRule
}

private struct LTRule: Decodable {
    let category: LTCategory
}

private struct LTCategory: Decodable {
    let id: String
}

private struct LTReplacement: Decodable {
    let value: String
}
