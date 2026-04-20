import Testing
import Foundation
@testable import MyGrammarly

@Suite("OllamaClient Tests")
struct OllamaClientTests {

    // MARK: - parseResponse

    @Test("Parses valid Ollama JSON response into [GrammarError]")
    func testParseValidResponse() throws {
        let errorsJSON = """
        [{"original":"teh","correction":"the","reason":"typo","offset":0,"length":3}]
        """
        let ollamaResponse = """
        {"model":"gemma3:12b","response":\(jsonString(errorsJSON)),"done":true}
        """
        let data = Data(ollamaResponse.utf8)
        let errors = try OllamaClient.parseResponse(data: data)
        #expect(errors.count == 1)
        #expect(errors[0].original == "teh")
        #expect(errors[0].correction == "the")
        #expect(errors[0].reason == "typo")
        #expect(errors[0].offset == 0)
        #expect(errors[0].length == 3)
    }

    @Test("Parses empty error array")
    func testParseEmptyArray() throws {
        let ollamaResponse = """
        {"model":"gemma3:12b","response":"[]","done":true}
        """
        let data = Data(ollamaResponse.utf8)
        let errors = try OllamaClient.parseResponse(data: data)
        #expect(errors.isEmpty)
    }

    @Test("Handles markdown-wrapped JSON (```json ... ```)")
    func testParseMarkdownWrappedJSON() throws {
        let errorsJSON = "[{\"original\":\"recieve\",\"correction\":\"receive\",\"reason\":\"spelling error\",\"offset\":4,\"length\":7}]"
        let markdownWrapped = "```json\n\(errorsJSON)\n```"
        let ollamaResponse = "{\"model\":\"gemma3:12b\",\"response\":\(jsonString(markdownWrapped)),\"done\":true}"
        let data = Data(ollamaResponse.utf8)
        let errors = try OllamaClient.parseResponse(data: data)
        #expect(errors.count == 1)
        #expect(errors[0].original == "recieve")
        #expect(errors[0].correction == "receive")
    }

    @Test("Throws on malformed/non-JSON response")
    func testThrowsOnMalformedResponse() {
        let data = Data("this is not json at all".utf8)
        #expect(throws: (any Error).self) {
            try OllamaClient.parseResponse(data: data)
        }
    }

    @Test("Throws when response field contains non-JSON text")
    func testThrowsOnNonJSONResponseField() {
        let ollamaResponse = """
        {"model":"gemma3:12b","response":"I cannot process this request.","done":true}
        """
        let data = Data(ollamaResponse.utf8)
        #expect(throws: (any Error).self) {
            try OllamaClient.parseResponse(data: data)
        }
    }

    // MARK: - buildRequest

    @Test("buildRequest creates correct URL")
    func testBuildRequestURL() {
        let request = OllamaClient.buildRequest(
            text: "Hello world",
            baseURL: "http://localhost:11434",
            model: "gemma3:12b"
        )
        #expect(request.url?.absoluteString == "http://localhost:11434/api/generate")
    }

    @Test("buildRequest uses POST method")
    func testBuildRequestMethod() {
        let request = OllamaClient.buildRequest(
            text: "Hello world",
            baseURL: "http://localhost:11434",
            model: "gemma3:12b"
        )
        #expect(request.httpMethod == "POST")
    }

    @Test("buildRequest body contains text and model")
    func testBuildRequestBodyContainsTextAndModel() throws {
        let request = OllamaClient.buildRequest(
            text: "Hello world",
            baseURL: "http://localhost:11434",
            model: "gemma3:12b"
        )
        let body = try #require(request.httpBody)
        let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let prompt = try #require(json?["prompt"] as? String)
        #expect(prompt.contains("Hello world"))
        #expect(json?["model"] as? String == "gemma3:12b")
        let stream = json?["stream"] as? Bool
        #expect(stream == false)
    }

    @Test("buildRequest sets Content-Type header")
    func testBuildRequestContentType() {
        let request = OllamaClient.buildRequest(
            text: "Hello world",
            baseURL: "http://localhost:11434",
            model: "gemma3:12b"
        )
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    }

    // MARK: - Helpers

    private func jsonString(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }
}
