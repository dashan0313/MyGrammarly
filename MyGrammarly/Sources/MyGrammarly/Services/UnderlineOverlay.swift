import AppKit
import ApplicationServices

@MainActor
final class UnderlineOverlay {

    private var overlayWindow: NSWindow?
    private var underlineView: UnderlineView?
    private var trackingTimer: Timer?
    private var mouseMonitor: Any?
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
        stopMouseMonitor()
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
        window.ignoresMouseEvents = true  // click-through; we use global mouse monitor instead
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.isReleasedWhenClosed = false

        let view = UnderlineView(frame: window.contentRect(forFrameRect: window.frame))
        view.autoresizingMask = [.width, .height]
        // No hover callbacks on view — we use global mouse monitor instead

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
            let rects = boundsPerLine(element: element, offset: error.offset, length: error.length, primaryHeight: primaryHeight, screenFrame: screenFrame)

            for (drawRect, hitRect) in rects {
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

    // MARK: - Per-line bounds calculation

    private func boundsPerLine(element: AXUIElement, offset: Int, length: Int, primaryHeight: CGFloat, screenFrame: CGRect) -> [(drawRect: CGRect, hitRect: CGRect)] {
        // For short ranges (single word), just query directly
        if length <= 30 {
            guard let axRect = axBoundsForRange(element: element, offset: offset, length: length) else { return [] }
            return [convertToViewRects(axRect: axRect, primaryHeight: primaryHeight, screenFrame: screenFrame)].compactMap { $0 }
        }

        // For long ranges, sample single chars to find line boundaries by Y position
        struct LineSpan { var startOffset: Int; var endOffset: Int; var y: CGFloat }
        var lines: [LineSpan] = []

        let step = max(1, length / 40) // sample ~40 points
        var i = offset
        while i < offset + length {
            if let r = axBoundsForRange(element: element, offset: i, length: 1) {
                if let last = lines.last, abs(last.y - r.origin.y) < 3 {
                    lines[lines.count - 1].endOffset = i
                } else {
                    lines.append(LineSpan(startOffset: i, endOffset: i, y: r.origin.y))
                }
            }
            i += step
        }
        // Make sure last char is included
        if let r = axBoundsForRange(element: element, offset: offset + length - 1, length: 1) {
            if let last = lines.last, abs(last.y - r.origin.y) < 3 {
                lines[lines.count - 1].endOffset = offset + length - 1
            }
        }

        // Query full bounds per line
        var result: [(CGRect, CGRect)] = []
        for line in lines {
            let len = line.endOffset - line.startOffset + 1
            guard len > 0, let axRect = axBoundsForRange(element: element, offset: line.startOffset, length: len) else { continue }
            if let rects = convertToViewRects(axRect: axRect, primaryHeight: primaryHeight, screenFrame: screenFrame) {
                result.append(rects)
            }
        }
        return result
    }

    private func convertToViewRects(axRect: CGRect, primaryHeight: CGFloat, screenFrame: CGRect) -> (drawRect: CGRect, hitRect: CGRect)? {
        let appKitY = primaryHeight - axRect.origin.y - axRect.size.height
        let localX = axRect.origin.x - screenFrame.origin.x
        let localY = appKitY - screenFrame.origin.y

        guard localY >= -50 && localY <= screenFrame.size.height + 50 &&
              localX >= -50 && localX <= screenFrame.size.width + 50 else { return nil }

        let drawRect = CGRect(x: localX, y: localY - 2, width: axRect.size.width, height: 3)
        let hitRect = CGRect(x: localX - 2, y: localY - 6, width: axRect.size.width + 4, height: axRect.size.height + 8)
        return (drawRect, hitRect)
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

    // MARK: - Global mouse monitor (hover detection without blocking clicks)

    private var hoveredEntry: UnderlineEntry?

    private func startMouseMonitor() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleGlobalMouseMove(event)
            }
        }
    }

    private func stopMouseMonitor() {
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
        hoveredEntry = nil
    }

    private func handleGlobalMouseMove(_ event: NSEvent) {
        guard let view = underlineView, let window = overlayWindow else { return }

        let screenPoint = NSEvent.mouseLocation

        // Check if mouse is over the tooltip window — don't hide
        if let tooltipWin = tooltip.tooltipWindow, tooltipWin.isVisible {
            let tooltipFrame = tooltipWin.frame
            // Add generous padding around tooltip for easier interaction
            let padded = tooltipFrame.insetBy(dx: -10, dy: -10)
            if padded.contains(screenPoint) {
                tooltip.cancelHide()
                return
            }
        }

        // Convert screen point to view-local
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        let localPoint = view.convert(windowPoint, from: nil)

        // Check if mouse is over any hit rect
        var found: UnderlineEntry?
        for entry in view.entries {
            if entry.hitRect.contains(localPoint) {
                found = entry
                break
            }
        }

        if let entry = found {
            if hoveredEntry?.error.id != entry.error.id {
                hoveredEntry = entry
                let screenRect = window.convertToScreen(entry.hitRect)
                tooltip.cancelHide()
                tooltip.show(
                    error: entry.error,
                    near: screenRect,
                    onFix: { [weak self] e in self?.onFix?(e) },
                    onIgnore: { [weak self] e in self?.onIgnore?(e) }
                )
            }
        } else if hoveredEntry != nil {
            hoveredEntry = nil
            tooltip.hide()
        }
    }

    // MARK: - Polling

    private func startTrackingTimer() {
        guard trackingTimer == nil else { return }
        startMouseMonitor()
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
