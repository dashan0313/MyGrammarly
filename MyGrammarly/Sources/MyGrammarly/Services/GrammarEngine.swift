import Foundation

actor GrammarEngine {
    typealias Checker = @Sendable (String) async throws -> [GrammarError]

    private let debounceInterval: TimeInterval
    private let checker: Checker
    private var lastText: String = ""
    private var debounceTask: Task<Void, Never>?
    private(set) var currentErrors: [GrammarError] = []
    private(set) var isChecking: Bool = false

    private var onErrorsChanged: (([GrammarError]) -> Void)?
    private var onCheckingChanged: ((Bool) -> Void)?

    init(debounceInterval: TimeInterval = 0.5, checker: @escaping Checker) {
        self.debounceInterval = debounceInterval
        self.checker = checker
    }

    // MARK: - Public API

    func setOnErrorsChanged(_ callback: (([GrammarError]) -> Void)?) {
        onErrorsChanged = callback
    }

    func setOnCheckingChanged(_ callback: ((Bool) -> Void)?) {
        onCheckingChanged = callback
    }

    nonisolated func textDidChange(_ text: String) {
        Task { await self.scheduleCheck(text: text) }
    }

    func reset() {
        debounceTask?.cancel()
        debounceTask = nil
        lastText = ""
        currentErrors = []
        isChecking = false
    }

    // MARK: - Private

    private func scheduleCheck(text: String) {
        debounceTask?.cancel()

        // Empty / whitespace-only: clear errors immediately, no check
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            currentErrors = []
            lastText = ""
            onErrorsChanged?(currentErrors)
            return
        }

        debounceTask = Task {
            do {
                try await Task.sleep(for: .seconds(debounceInterval))
            } catch {
                return // cancelled
            }
            await performCheck(text: text)
        }
    }

    private func performCheck(text: String) async {
        guard text != lastText else { return }
        lastText = text

        setChecking(true)
        defer { setChecking(false) }

        do {
            let errors = try await checker(text)
            currentErrors = errors
            onErrorsChanged?(currentErrors)
        } catch {
            // Keep previous errors on failure — don't clear
        }
    }

    private func setChecking(_ value: Bool) {
        isChecking = value
        onCheckingChanged?(value)
    }
}
