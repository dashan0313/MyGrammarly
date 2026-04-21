import AppKit

// Draws red wavy underlines for each rect (view-local coordinates).
final class UnderlineView: NSView {

    var underlineRects: [CGRect] = [] {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard !underlineRects.isEmpty else { return }

        NSColor.red.withAlphaComponent(0.85).setStroke()

        for rect in underlineRects {
            let path = NSBezierPath()
            let y = rect.midY
            path.move(to: NSPoint(x: rect.minX, y: y))
            path.line(to: NSPoint(x: rect.maxX, y: y))
            path.lineWidth = 1.5
            path.stroke()
        }
    }
}
