import AppKit
import ApplicationServices

// Manages a transparent floating window that draws red wavy underlines
// beneath grammar errors in the target application's text field.
@MainActor
final class UnderlineOverlay {

    private var overlayWindow: NSWindow?
    private var underlineView: UnderlineView?
    private var trackingTimer: Timer?

    // Last known inputs — re-used by the polling timer.
    private var lastErrors: [GrammarError] = []
    private var lastElement: AXUIElement?

    // MARK: - Public API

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
        underlineView?.underlineRects = []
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
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.isReleasedWhenClosed = false

        let view = UnderlineView(frame: window.contentRect(forFrameRect: window.frame))
        view.autoresizingMask = [.width, .height]
        window.contentView = view

        overlayWindow = window
        underlineView = view
        debugLog("UnderlineOverlay: overlay window created")
    }

    // MARK: - Underline refresh

    private func refreshUnderlines(errors: [GrammarError], element: AXUIElement) {
        guard let window = overlayWindow,
              let view = underlineView,
              let screen = NSScreen.main
        else { return }

        let screenFrame = screen.frame
        // Expand overlay to cover full screen so any text field position works.
        window.setFrame(screenFrame, display: false)
        view.frame = CGRect(origin: .zero, size: screenFrame.size)

        var viewRects: [CGRect] = []

        for error in errors {
            guard let rect = axBoundsForRange(
                element: element,
                offset: error.offset,
                length: error.length
            ) else { continue }

            // AX coords: origin top-left of screen. Convert to AppKit bottom-left.
            let convertedY = screenFrame.height - rect.origin.y - rect.height
            let viewRect = CGRect(
                x: rect.origin.x - screenFrame.origin.x,
                y: convertedY - screenFrame.origin.y,
                width: rect.width,
                height: rect.height
            )
            viewRects.append(viewRect)
        }

        view.underlineRects = viewRects

        if !viewRects.isEmpty {
            window.orderFront(nil)
            debugLog("UnderlineOverlay: showing \(viewRects.count) underline(s)")
        } else {
            window.orderOut(nil)
            debugLog("UnderlineOverlay: no visible rects, hiding")
        }
    }

    // MARK: - AX bounds query

    private func axBoundsForRange(
        element: AXUIElement,
        offset: Int,
        length: Int
    ) -> CGRect? {
        var cfRange = CFRange(location: offset, length: length)
        guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else {
            debugLog("UnderlineOverlay: AXValueCreate failed for offset=\(offset)")
            return nil
        }

        var boundsRef: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsRef
        )

        guard result == .success, let boundsRef else {
            debugLog("UnderlineOverlay: kAXBoundsForRange failed (\(result.rawValue)) offset=\(offset)")
            return nil
        }

        var rect = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &rect) else {
            debugLog("UnderlineOverlay: AXValueGetValue failed for offset=\(offset)")
            return nil
        }

        return rect
    }

    // MARK: - Polling timer

    private func startTrackingTimer() {
        guard trackingTimer == nil else { return }
        trackingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self,
                      !self.lastErrors.isEmpty,
                      let element = self.lastElement
                else { return }
                self.refreshUnderlines(errors: self.lastErrors, element: element)
            }
        }
    }

    private func stopTrackingTimer() {
        trackingTimer?.invalidate()
        trackingTimer = nil
    }
}
