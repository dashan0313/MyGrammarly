import AppKit
import ApplicationServices

struct AXBoundsHelper {

    // MARK: - Per-line bounds calculation

    static func boundsPerLine(element: AXUIElement, offset: Int, length: Int, primaryHeight: CGFloat, screenFrame: CGRect) -> [(drawRect: CGRect, hitRect: CGRect)] {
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

    static func convertToViewRects(axRect: CGRect, primaryHeight: CGFloat, screenFrame: CGRect) -> (drawRect: CGRect, hitRect: CGRect)? {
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

    static func axBoundsForRange(element: AXUIElement, offset: Int, length: Int) -> CGRect? {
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
}
