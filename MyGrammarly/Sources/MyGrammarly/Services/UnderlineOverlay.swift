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
              let screen = NSScreen.screens.first(where: { screen in
                  // Find the screen that contains the text element
                  // by checking which screen the first error's AX rect falls in
                  true // we'll use the screen that contains the window
              })
        else { return }

        // Use the screen that contains the target app's text
        // For multi-monitor: find correct screen from AX coordinates
        let primaryScreen = NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.main!
        let primaryHeight = primaryScreen.frame.size.height

        // Find which screen to overlay on by checking AX bounds of first error
        var targetScreen = primaryScreen
        if let firstError = errors.first,
           let axRect = axBoundsForRange(element: element, offset: firstError.offset, length: firstError.length) {
            // AX Y origin is top of primary screen. Convert to AppKit to find screen.
            let appKitY = primaryHeight - axRect.origin.y - axRect.size.height
            let testPoint = NSPoint(x: axRect.origin.x, y: appKitY)
            for s in NSScreen.screens {
                if s.frame.contains(testPoint) {
                    targetScreen = s
                    break
                }
            }
        }

        let screenFrame = targetScreen.frame
        window.setFrame(screenFrame, display: false)
        view.frame = CGRect(origin: .zero, size: screenFrame.size)

        var viewRects: [CGRect] = []

        for error in errors {
            guard let axRect = axBoundsForRange(
                element: element,
                offset: error.offset,
                length: error.length
            ) else { continue }

            // AX coords: origin at TOP-LEFT of PRIMARY screen (Y=0 at top).
            // AppKit coords: origin at BOTTOM-LEFT of PRIMARY screen (Y=0 at bottom).
            // Step 1: Convert AX Y to AppKit global Y
            let appKitY = primaryHeight - axRect.origin.y - axRect.size.height

            // Step 2: Convert global AppKit coords to view-local (relative to overlay window)
            let localX = axRect.origin.x - screenFrame.origin.x
            let localY = appKitY - screenFrame.origin.y

            // Thin rect below the text, with 2pt gap from text bottom
            let underlineRect = CGRect(
                x: localX,
                y: localY - 2,
                width: axRect.size.width,
                height: 3
            )

            debugLog("UnderlineOverlay: '\(error.original)' ax=(\(Int(axRect.origin.x)),\(Int(axRect.origin.y)),\(Int(axRect.width))x\(Int(axRect.height))) → local=(\(Int(localX)),\(Int(localY))) primary=\(Int(primaryHeight)) screen=(\(Int(screenFrame.origin.x)),\(Int(screenFrame.origin.y)),\(Int(screenFrame.width))x\(Int(screenFrame.height)))")

            // Only include if reasonably on screen
            if localY >= -50 && localY <= screenFrame.size.height + 50 &&
               localX >= -50 && localX <= screenFrame.size.width + 50 {
                viewRects.append(underlineRect)
            }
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
