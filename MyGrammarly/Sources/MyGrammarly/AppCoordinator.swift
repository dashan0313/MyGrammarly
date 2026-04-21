import AppKit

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
        let openRouterKey = ProcessInfo.processInfo.environment["OPENROUTER_API_KEY"] ?? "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"
        let polishClient = PolishClient(apiKey: openRouterKey)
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
            guard let self, !self.appState.isPaused, !self.isAppExcluded() else { return }
            self.grammarEngine.textDidChange(text)
            // Polish disabled: needs GPT-4o/Claude level model for reliable short-phrase suggestions
            // self.polishEngine.textDidChange(text)
        }

        axMonitor.onFocusChanged = { [weak self] appName, hasTextField in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.appState.currentAppName = appName

                // Check if this app is excluded
                let isExcluded = self.isAppExcluded()
                self.appState.isMonitoring = hasTextField && !isExcluded

                if !hasTextField || isExcluded {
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
            await grammarEngine.setOnErrorsChanged { [weak self] allErrors in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // Split LanguageTool results by kind
                    self.appState.errors = allErrors.filter { $0.kind == .grammar }
                    self.appState.polishErrors = allErrors.filter { $0.kind == .polish }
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
                debugLog("[Coordinator] polishEngine returned \(suggestions.count) suggestions")
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    for s in suggestions {
                        debugLog("[Coordinator] polish: '\(s.original.prefix(30))' → '\(s.correction.prefix(30))' offset=\(s.offset) len=\(s.length) kind=\(s.kind)")
                    }
                    // Filter out suggestions that overlap with existing grammar or LT-style errors
                    let existingRanges = (self.appState.errors + self.appState.polishErrors).map { $0.offset ..< ($0.offset + $0.length) }
                    let filtered = suggestions.filter { s in
                        let sRange = s.offset ..< (s.offset + s.length)
                        return !existingRanges.contains { $0.overlaps(sRange) }
                    }
                    // Append to polishErrors (LT style rules are already there from grammarEngine)
                    self.appState.polishErrors += filtered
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

    private func isAppExcluded() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier else { return false }
        // Exact match or prefix match (covers com.jetbrains.*)
        return appState.excludedBundleIDs.contains(bundleID) ||
               appState.excludedBundleIDs.contains(where: { bundleID.hasPrefix($0) })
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
