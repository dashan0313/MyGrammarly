import Testing
import Foundation
@testable import MyGrammarly

@Suite("GrammarEngine Tests")
struct GrammarEngineTests {

    // MARK: - Helpers

    static let sampleErrors: [GrammarError] = [
        GrammarError(original: "teh", correction: "the", reason: "typo", offset: 0, length: 3)
    ]

    /// Makes a checker that records calls and returns fixed results.
    static func makeChecker(
        returning result: [GrammarError] = [],
        callCount: ActorCounter = ActorCounter()
    ) -> (ActorCounter, GrammarEngine.Checker) {
        let checker: GrammarEngine.Checker = { _ in
            await callCount.increment()
            return result
        }
        return (callCount, checker)
    }

    // MARK: - Diff detection

    @Test("Skips check when text is unchanged")
    func testSkipsCheckOnSameText() async throws {
        let counter = ActorCounter()
        let (_, checker) = Self.makeChecker(returning: [], callCount: counter)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        engine.textDidChange("Hello world")
        try await Task.sleep(for: .milliseconds(80))

        engine.textDidChange("Hello world") // same text
        try await Task.sleep(for: .milliseconds(80))

        let count = await counter.value
        #expect(count == 1)
    }

    @Test("Checks again when text changes")
    func testChecksOnDifferentText() async throws {
        let counter = ActorCounter()
        let (_, checker) = Self.makeChecker(returning: [], callCount: counter)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        engine.textDidChange("Hello world")
        try await Task.sleep(for: .milliseconds(80))

        engine.textDidChange("Hello worlds") // changed
        try await Task.sleep(for: .milliseconds(80))

        let count = await counter.value
        #expect(count == 2)
    }

    // MARK: - Debounce

    @Test("Debounces rapid calls — 3 rapid calls yields 1 check")
    func testDebounce() async throws {
        let counter = ActorCounter()
        let (_, checker) = Self.makeChecker(returning: [], callCount: counter)
        let engine = GrammarEngine(debounceInterval: 0.05, checker: checker)

        engine.textDidChange("a")
        engine.textDidChange("ab")
        engine.textDidChange("abc")

        try await Task.sleep(for: .milliseconds(200))

        let count = await counter.value
        #expect(count == 1)
    }

    // MARK: - Error updates

    @Test("Updates currentErrors when checker returns results")
    func testUpdatesCurrentErrors() async throws {
        let (_, checker) = Self.makeChecker(returning: Self.sampleErrors)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        engine.textDidChange("teh cat sat")
        try await Task.sleep(for: .milliseconds(100))

        let errors = await engine.currentErrors
        #expect(errors == Self.sampleErrors)
    }

    @Test("Clears errors when empty text is received")
    func testClearsErrorsOnEmptyText() async throws {
        let (_, checker) = Self.makeChecker(returning: Self.sampleErrors)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        // First get some errors
        engine.textDidChange("teh cat sat")
        try await Task.sleep(for: .milliseconds(100))

        // Now send empty text
        engine.textDidChange("")
        try await Task.sleep(for: .milliseconds(100))

        let errors = await engine.currentErrors
        #expect(errors.isEmpty)
    }

    @Test("Clears errors when whitespace-only text is received")
    func testClearsErrorsOnWhitespaceText() async throws {
        let (_, checker) = Self.makeChecker(returning: Self.sampleErrors)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        engine.textDidChange("teh cat sat")
        try await Task.sleep(for: .milliseconds(100))

        engine.textDidChange("   ")
        try await Task.sleep(for: .milliseconds(100))

        let errors = await engine.currentErrors
        #expect(errors.isEmpty)
    }

    @Test("Does not call checker for empty text")
    func testDoesNotCallCheckerForEmptyText() async throws {
        let counter = ActorCounter()
        let (_, checker) = Self.makeChecker(returning: [], callCount: counter)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        engine.textDidChange("")
        try await Task.sleep(for: .milliseconds(80))

        let count = await counter.value
        #expect(count == 0)
    }

    // MARK: - reset()

    @Test("reset() clears errors and resets state")
    func testResetClearsState() async throws {
        let (_, checker) = Self.makeChecker(returning: Self.sampleErrors)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        engine.textDidChange("teh cat sat")
        try await Task.sleep(for: .milliseconds(100))

        await engine.reset()

        let errors = await engine.currentErrors
        let isChecking = await engine.isChecking
        #expect(errors.isEmpty)
        #expect(!isChecking)
    }

    @Test("After reset, same text is re-checked (lastText cleared)")
    func testAfterResetSameTextIsRechecked() async throws {
        let counter = ActorCounter()
        let (_, checker) = Self.makeChecker(returning: [], callCount: counter)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        engine.textDidChange("Hello world")
        try await Task.sleep(for: .milliseconds(100))

        await engine.reset()

        engine.textDidChange("Hello world") // same text but reset clears lastText
        try await Task.sleep(for: .milliseconds(100))

        let count = await counter.value
        #expect(count == 2)
    }

    // MARK: - Callbacks

    @Test("onErrorsChanged is called when errors update")
    func testOnErrorsChangedCallback() async throws {
        let (_, checker) = Self.makeChecker(returning: Self.sampleErrors)
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)
        let received = ActorStorage<[GrammarError]>(initial: [])

        await engine.setOnErrorsChanged { errors in
            Task { await received.set(errors) }
        }

        engine.textDidChange("teh cat sat")
        try await Task.sleep(for: .milliseconds(150))

        let value = await received.value
        #expect(value == Self.sampleErrors)
    }

    @Test("onCheckingChanged is called with true then false")
    func testOnCheckingChangedCallback() async throws {
        let (_, checker) = Self.makeChecker(returning: [])
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)
        let states = ActorStorage<[Bool]>(initial: [])

        await engine.setOnCheckingChanged { isChecking in
            Task { await states.append(isChecking) }
        }

        engine.textDidChange("Some text")
        try await Task.sleep(for: .milliseconds(150))

        let recorded = await states.value
        #expect(recorded.contains(true))
        #expect(recorded.last == false)
    }

    // MARK: - Error resilience

    @Test("Keeps previous errors when checker throws")
    func testKeepsPreviousErrorsOnCheckerFailure() async throws {
        enum TestError: Error { case boom }

        let counter = ActorCounter()
        let checker: GrammarEngine.Checker = { _ in
            let count = await counter.incrementAndGet()
            if count == 1 { return Self.sampleErrors }
            throw TestError.boom
        }
        let engine = GrammarEngine(debounceInterval: 0.01, checker: checker)

        engine.textDidChange("first text")
        try await Task.sleep(for: .milliseconds(100))

        engine.textDidChange("second text that throws")
        try await Task.sleep(for: .milliseconds(100))

        let errors = await engine.currentErrors
        #expect(errors == Self.sampleErrors)
    }
}

// MARK: - Test Utilities

/// Thread-safe counter using an actor.
actor ActorCounter {
    private(set) var value: Int = 0
    func increment() { value += 1 }
    func incrementAndGet() -> Int { value += 1; return value }
}

/// Thread-safe generic storage using an actor.
actor ActorStorage<T: Sendable> {
    private(set) var value: T

    init(initial: T) { value = initial }

    func set(_ newValue: T) { value = newValue }
}

extension ActorStorage where T == [Bool] {
    func append(_ element: Bool) { value.append(element) }
}

extension ActorStorage where T == [GrammarError] {
}
