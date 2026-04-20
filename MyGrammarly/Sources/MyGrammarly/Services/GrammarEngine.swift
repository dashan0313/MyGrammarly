import Foundation

actor GrammarEngine {
    typealias Checker = @Sendable (String) async throws -> [GrammarError]

    private let debounceInterval: TimeInterval
    private let checker: Checker
    private var lastCheckedText: String = ""
    private var debounceTask: Task<Void, Never>?
    private var checkVersion: UInt64 = 0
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
        lastCheckedText = ""
        checkVersion &+= 1
        currentErrors = []
        isChecking = false
    }

    // MARK: - Private

    private func scheduleCheck(text: String) {
        debounceTask?.cancel()

        // Empty / whitespace-only: clear errors immediately, no check
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            currentErrors = []
            lastCheckedText = ""
            onErrorsChanged?(currentErrors)
            return
        }

        // Same text as last successful check — skip
        guard text != lastCheckedText else { return }

        debounceTask = Task {
            do {
                try await Task.sleep(for: .seconds(debounceInterval))
            } catch {
                return // cancelled by newer text
            }
            // Debounce passed — fire off check
            await self.fireCheck(text: text)
        }
    }

    private func fireCheck(text: String) {
        // Double-check: text might match now if multiple events delivered same content
        guard text != lastCheckedText else {
            debugLog("[Engine] text unchanged after debounce, skip")
            return
        }

        checkVersion &+= 1
        let myVersion = checkVersion
        let checker = self.checker

        debugLog("[Engine] v\(myVersion) launching check for \(text.count) chars...")
        setChecking(true)

        // Detached so it survives debounce cancellation
        Task.detached { [weak self] in
            do {
                let errors = try await checker(text)
                await self?.handleResult(version: myVersion, text: text, errors: errors)
            } catch {
                debugLog("[Engine] v\(myVersion) FAILED: \(error)")
                await self?.handleFailure(version: myVersion)
            }
        }
    }

    private func handleResult(version: UInt64, text: String, errors: [GrammarError]) {
        guard version == checkVersion else {
            debugLog("[Engine] v\(version) stale (current v\(checkVersion)), discarding")
            return
        }
        debugLog("[Engine] v\(version) got \(errors.count) errors")
        lastCheckedText = text
        currentErrors = errors
        onErrorsChanged?(currentErrors)
        setChecking(false)
    }

    private func handleFailure(version: UInt64) {
        guard version == checkVersion else { return }
        setChecking(false)
    }

    private func setChecking(_ value: Bool) {
        isChecking = value
        onCheckingChanged?(value)
    }
}
