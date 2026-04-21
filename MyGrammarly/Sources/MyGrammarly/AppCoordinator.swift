import Foundation

@MainActor
final class AppCoordinator {
    let appState: AppState
    let axMonitor = AXMonitor()
    let grammarEngine: GrammarEngine
    let polishEngine: GrammarEngine
    private let underlineOverlay = UnderlineOverlay()

    init(appState: AppState) {
        self.appState = appState
        let ltClient = LanguageToolClient()
        self.grammarEngine = GrammarEngine(
            debounceInterval: appState.debounceInterval,
            checker: { text in try await ltClient.check(text: text) }
        )
        let geminiKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"] ?? "AIzaSyDizMyg-a4Uzq_FXaj6KEDDFvA5puwT4uA"
        let polishClient = PolishClient(apiKey: geminiKey)
        self.polishEngine = GrammarEngine(
            debounceInterval: 3.0,
            checker: { text in try await polishClient.check(text: text) }
        )
        setupBindings()
        setupOverlayCallbacks()
        axMonitor.start()
    }

    private func refreshOverlay() {
        underlineOverlay.update(
            grammarErrors: appState.errors,
            polishErrors: appState.polishErrors,
            element: axMonitor.currentElement
        )
    }

    private func setupBindings() {
        axMonitor.onTextChanged = { [weak self] text in
            guard let self, !self.appState.isPaused else { return }
            self.grammarEngine.textDidChange(text)
            self.polishEngine.textDidChange(text)
        }

        axMonitor.onFocusChanged = { [weak self] appName, hasTextField in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.appState.currentAppName = appName
                self.appState.isMonitoring = hasTextField
                if !hasTextField {
                    await self.grammarEngine.reset()
                    await self.polishEngine.reset()
                    self.appState.errors = []
                    self.appState.polishErrors = []
                    self.underlineOverlay.hide()
                }
            }
        }

        Task { [weak self] in
            guard let self else { return }
            await grammarEngine.setOnErrorsChanged { [weak self] errors in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.appState.errors = errors
                    self.refreshOverlay()
                }
            }
            await grammarEngine.setOnCheckingChanged { [weak self] isChecking in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    self?.appState.isChecking = isChecking
                }
            }
        }

        Task { [weak self] in
            guard let self else { return }
            await polishEngine.setOnErrorsChanged { [weak self] suggestions in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.appState.polishErrors = suggestions
                    self.refreshOverlay()
                }
            }
            await polishEngine.setOnCheckingChanged { [weak self] isPolishing in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    self?.appState.isPolishing = isPolishing
                }
            }
        }
    }

    private func setupOverlayCallbacks() {
        underlineOverlay.onFix = { [weak self] error in
            self?.fixOne(error)
        }
        underlineOverlay.onIgnore = { [weak self] error in
            guard let self else { return }
            // Remove from the appropriate list based on kind
            if error.kind == .polish {
                self.appState.polishErrors.removeAll { $0.id == error.id }
            } else {
                self.appState.errors.removeAll { $0.id == error.id }
            }
            self.refreshOverlay()
        }
    }

    func fixOne(_ error: GrammarError) {
        guard let text = axMonitor.readCurrentText(),
              let element = axMonitor.currentElement else { return }
        _ = TextReplacer.replaceInApp(element: element, currentText: text, error: error)
        if error.kind == .polish {
            appState.polishErrors.removeAll { $0.id == error.id }
        } else {
            appState.errors.removeAll { $0.id == error.id }
        }
        refreshOverlay()
    }

    func fixAll() {
        guard let text = axMonitor.readCurrentText(),
              let element = axMonitor.currentElement else { return }
        let allErrors = appState.errors + appState.polishErrors
        _ = TextReplacer.replaceAllInApp(element: element, currentText: text, errors: allErrors)
        appState.errors = []
        appState.polishErrors = []
        underlineOverlay.hide()
    }
}
