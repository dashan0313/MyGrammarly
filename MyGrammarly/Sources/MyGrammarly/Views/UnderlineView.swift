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
            let path = wavyPath(along: rect)
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
    }

    // Builds a wavy bezier path along the bottom edge of `rect`.
    private func wavyPath(along rect: CGRect) -> NSBezierPath {
        let path = NSBezierPath()
        let y = rect.minY + 1.5      // sit just below the text baseline
        let amplitude: CGFloat = 1.5
        let wavelength: CGFloat = 5.0

        var x = rect.minX
        path.move(to: NSPoint(x: x, y: y))

        var up = true
        while x < rect.maxX {
            let nextX = min(x + wavelength / 2, rect.maxX)
            let controlX = (x + nextX) / 2
            let controlY = up ? y + amplitude : y - amplitude
            path.curve(
                to: NSPoint(x: nextX, y: y),
                controlPoint1: NSPoint(x: controlX, y: controlY),
                controlPoint2: NSPoint(x: controlX, y: controlY)
            )
            x = nextX
            up.toggle()
        }

        return path
    }
}
