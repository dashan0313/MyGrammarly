import Testing
@testable import MyGrammarly

@Suite("MyGrammarly Tests")
struct MyGrammarlyTests {
    @Test("AppState default values")
    func testAppStateDefaults() {
        let state = AppState()
        #expect(state.errors.isEmpty)
        #expect(!state.isChecking)
        #expect(!state.isPaused)
        #expect(!state.isMonitoring)
        #expect(state.currentAppName == "")
        #expect(state.ollamaBaseURL == "http://localhost:11434")
        #expect(state.modelName == "gemma3:12b")
        #expect(state.debounceInterval == 0.5)
    }

    @Test("AppState menuBarIcon when paused")
    func testMenuBarIconPaused() {
        let state = AppState()
        state.isPaused = true
        #expect(state.menuBarIcon == "circle.dashed")
    }

    @Test("AppState menuBarIcon when not monitoring")
    func testMenuBarIconNotMonitoring() {
        let state = AppState()
        state.isMonitoring = false
        #expect(state.menuBarIcon == "circle.dashed")
    }

    @Test("AppState menuBarIcon when checking")
    func testMenuBarIconChecking() {
        let state = AppState()
        state.isMonitoring = true
        state.isChecking = true
        #expect(state.menuBarIcon == "circle.dotted.circle")
    }

    @Test("AppState menuBarIcon when no errors")
    func testMenuBarIconNoErrors() {
        let state = AppState()
        state.isMonitoring = true
        state.isChecking = false
        state.errors = []
        #expect(state.menuBarIcon == "checkmark.circle")
    }

    @Test("AppState menuBarIcon when has errors")
    func testMenuBarIconHasErrors() {
        let state = AppState()
        state.isMonitoring = true
        state.isChecking = false
        state.errors = [GrammarError(original: "teh", correction: "the", reason: "typo", offset: 0, length: 3)]
        #expect(state.menuBarIcon == "exclamationmark.circle")
    }

    @Test("AppState errorCount")
    func testErrorCount() {
        let state = AppState()
        #expect(state.errorCount == 0)
        state.errors = [GrammarError(original: "teh", correction: "the", reason: "typo", offset: 0, length: 3)]
        #expect(state.errorCount == 1)
    }

    @Test("GrammarError id is stable")
    func testGrammarErrorID() {
        let error = GrammarError(original: "teh", correction: "the", reason: "typo", offset: 5, length: 3)
        #expect(error.id == "grammar:5:3:teh")
    }
}
