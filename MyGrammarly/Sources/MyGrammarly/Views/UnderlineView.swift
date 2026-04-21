import AppKit

// Pairs a visible underline rect with its error data.
struct UnderlineEntry {
    let rect: CGRect          // view-local coordinates for drawing
    let hitRect: CGRect       // expanded rect for mouse hit testing
    let error: GrammarError
}

// Draws red underlines and detects mouse hover over them.
final class UnderlineView: NSView {

    var entries: [UnderlineEntry] = [] {
        didSet {
            needsDisplay = true
            updateTrackingAreas()
        }
    }

    var onHoverError: ((GrammarError, NSRect) -> Void)?  // (error, screenRect)
    var onHoverExit: (() -> Void)?

    private var currentTrackingAreas: [NSTrackingArea] = []
    private var hoveredIndex: Int?

    override var isOpaque: Bool { false }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !entries.isEmpty else { return }

        for (i, entry) in entries.enumerated() {
            let color: NSColor = (i == hoveredIndex)
                ? NSColor.red.withAlphaComponent(1.0)
                : NSColor.red.withAlphaComponent(0.75)
            color.setStroke()

            let path = NSBezierPath()
            let y = entry.rect.midY
            path.move(to: NSPoint(x: entry.rect.minX, y: y))
            path.line(to: NSPoint(x: entry.rect.maxX, y: y))
            path.lineWidth = (i == hoveredIndex) ? 2.0 : 1.5
            path.stroke()
        }
    }

    // MARK: - Hit testing: only respond on underline areas

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = convert(point, from: superview)
        for entry in entries {
            if entry.hitRect.contains(localPoint) {
                return self
            }
        }
        return nil // pass-through
    }

    // MARK: - Tracking areas for hover

    override func updateTrackingAreas() {
        for area in currentTrackingAreas {
            removeTrackingArea(area)
        }
        currentTrackingAreas.removeAll()

        for (i, entry) in entries.enumerated() {
            let area = NSTrackingArea(
                rect: entry.hitRect,
                options: [.mouseEnteredAndExited, .activeAlways],
                owner: self,
                userInfo: ["index": i]
            )
            addTrackingArea(area)
            currentTrackingAreas.append(area)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard let index = event.trackingArea?.userInfo?["index"] as? Int,
              index < entries.count else { return }

        hoveredIndex = index
        needsDisplay = true

        let entry = entries[index]
        // Convert hit rect to screen coordinates for tooltip positioning
        let screenRect = window?.convertToScreen(entry.hitRect) ?? entry.hitRect
        onHoverError?(entry.error, screenRect)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        needsDisplay = true
        onHoverExit?()
    }

    // MARK: - Cursor

    override func resetCursorRects() {
        for entry in entries {
            addCursorRect(entry.hitRect, cursor: .pointingHand)
        }
    }

    // MARK: - Click

    override func mouseDown(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        for entry in entries {
            if entry.hitRect.contains(localPoint) {
                onHoverError?(entry.error, window?.convertToScreen(entry.hitRect) ?? entry.hitRect)
                return
            }
        }
    }
}
