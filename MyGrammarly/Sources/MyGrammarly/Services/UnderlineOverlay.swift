import AppKit
import ApplicationServices

@MainActor
final class UnderlineOverlay {

    private var overlayWindow: NSWindow?
    private var underlineView: UnderlineView?
    private var trackingTimer: Timer?
    private let tooltip = FixTooltipWindow()

    private var lastErrors: [GrammarError] = []
    private var lastElement: AXUIElement?

    var onFix: ((GrammarError) -> Void)?
    var onIgnore: ((GrammarError) -> Void)?

    // MARK: - Public API

    func update(grammarErrors: [GrammarError], polishErrors: [GrammarError], element: AXUIElement?) {
        let combined = grammarErrors + polishErrors
        lastErrors = combined
        lastElement = element

        guard !combined.isEmpty, let element else {
            hide()
            return
        }

        ensureOverlayWindowExists()
        refreshUnderlines(errors: combined, element: element)
        startTrackingTimer()
    }

    // Convenience overload for single error list (backward compat)
    func update(errors: [GrammarError], element: AXUIElement?) {
        lastErrors = errors
        lastElement = element

        guard !errors.isEmpty, let element else {
            hide()
            return
        }

        ensureOverlayWindowExists()
        refreshUnderlines(errors: errors, element: element)
        startTrackingTimer()
    }

    func hide() {
        stopTrackingTimer()
        overlayWindow?.orderOut(nil)
        underlineView?.entries = []
        tooltip.hideNow()
        lastErrors = []
        lastElement = nil
    }

    // MARK: - Window setup

    private func ensureOverlayWindowExists() {
        guard overlayWindow == nil else { return }

        let window = NSWindow(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .floating
        window.ignoresMouseEvents = false  // need mouse for hover
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.isReleasedWhenClosed = false

        let view = UnderlineView(frame: window.contentRect(forFrameRect: window.frame))
        view.autoresizingMask = [.width, .height]

        view.onHoverError = { [weak self] error, screenRect in
            self?.tooltip.cancelHide()
            self?.tooltip.show(
                error: error,
                near: screenRect,
                onFix: { [weak self] e in self?.onFix?(e) },
                onIgnore: { [weak self] e in self?.onIgnore?(e) }
            )
        }
        view.onHoverExit = { [weak self] in
            self?.tooltip.hide()
        }

        window.contentView = view
        overlayWindow = window
        underlineView = view
    }

    // MARK: - Underline refresh

    private func refreshUnderlines(errors: [GrammarError], element: AXUIElement) {
        guard let window = overlayWindow, let view = underlineView else { return }

        let primaryScreen = NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.main!
        let primaryHeight = primaryScreen.frame.size.height

        // Find target screen from first error's position
        var targetScreen = primaryScreen
        if let firstError = errors.first,
           let axRect = axBoundsForRange(element: element, offset: firstError.offset, length: firstError.length) {
            let appKitY = primaryHeight - axRect.origin.y - axRect.size.height
            let testPoint = NSPoint(x: axRect.origin.x, y: appKitY)
            for s in NSScreen.screens where s.frame.contains(testPoint) {
                targetScreen = s
                break
            }
        }

        let screenFrame = targetScreen.frame
        window.setFrame(screenFrame, display: false)
        view.frame = CGRect(origin: .zero, size: screenFrame.size)

        var entries: [UnderlineEntry] = []

        for error in errors {
            guard let axRect = axBoundsForRange(
                element: element,
                offset: error.offset,
                length: error.length
            ) else { continue }

            let appKitY = primaryHeight - axRect.origin.y - axRect.size.height
            let localX = axRect.origin.x - screenFrame.origin.x
            let localY = appKitY - screenFrame.origin.y

            // Underline rect: thin line below text with 2pt gap
            let drawRect = CGRect(x: localX, y: localY - 2, width: axRect.size.width, height: 3)

            // Hit rect: taller area for easier hovering (extends into text area)
            let hitRect = CGRect(x: localX - 2, y: localY - 6, width: axRect.size.width + 4, height: axRect.size.height + 8)

            if localY >= -50 && localY <= screenFrame.size.height + 50 &&
               localX >= -50 && localX <= screenFrame.size.width + 50 {
                entries.append(UnderlineEntry(rect: drawRect, hitRect: hitRect, error: error))
            }
        }

        view.entries = entries

        if !entries.isEmpty {
            window.orderFront(nil)
        } else {
            window.orderOut(nil)
        }
    }

    // MARK: - AX bounds

    private func axBoundsForRange(element: AXUIElement, offset: Int, length: Int) -> CGRect? {
        var cfRange = CFRange(location: offset, length: length)
        guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else { return nil }

        var boundsRef: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsRef
        )
        guard result == .success, let boundsRef else { return nil }

        var rect = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &rect) else { return nil }
        return rect
    }

    // MARK: - Polling

    private func startTrackingTimer() {
        guard trackingTimer == nil else { return }
        trackingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.lastErrors.isEmpty, let element = self.lastElement else { return }
                self.refreshUnderlines(errors: self.lastErrors, element: element)
            }
        }
    }

    private func stopTrackingTimer() {
        trackingTimer?.invalidate()
        trackingTimer = nil
    }
}
