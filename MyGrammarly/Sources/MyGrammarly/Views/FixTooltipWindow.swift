import AppKit
import SwiftUI

@MainActor
final class FixTooltipWindow {

    private var window: NSWindow?
    private var hideTask: Task<Void, Never>?
    private var trackingWrapper: TooltipTrackingView?

    func show(error: GrammarError, near screenRect: NSRect, onFix: @escaping (GrammarError) -> Void, onIgnore: @escaping (GrammarError) -> Void) {
        hideTask?.cancel()

        let tooltipView = FixTooltipView(error: error, onFix: { [weak self] in
            onFix(error)
            self?.hideNow()
        }, onIgnore: { [weak self] in
            onIgnore(error)
            self?.hideNow()
        })

        let hostingView = NSHostingView(rootView: tooltipView)
        let size = hostingView.fittingSize

        let origin = NSPoint(
            x: screenRect.origin.x,
            y: screenRect.origin.y - size.height - 4
        )

        if window == nil {
            let w = ClickablePanel(
                contentRect: NSRect(origin: origin, size: size),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.backgroundColor = .clear
            w.isOpaque = false
            w.hasShadow = true
            w.level = .floating + 1
            w.collectionBehavior = [.transient, .ignoresCycle]
            w.isReleasedWhenClosed = false
            window = w
        }

        // Wrap hosting view in tracking view for mouse enter/exit
        let wrapper = TooltipTrackingView(frame: NSRect(origin: .zero, size: size))
        wrapper.onMouseEntered = { [weak self] in self?.cancelHide() }
        wrapper.onMouseExited = { [weak self] in self?.hide() }
        wrapper.addSubview(hostingView)
        hostingView.frame = wrapper.bounds
        hostingView.autoresizingMask = [.width, .height]

        window?.contentView = wrapper
        window?.setFrame(NSRect(origin: origin, size: size), display: true)
        window?.orderFront(nil)
        trackingWrapper = wrapper
    }

    func hide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self.window?.orderOut(nil)
        }
    }

    func hideNow() {
        hideTask?.cancel()
        window?.orderOut(nil)
    }

    func cancelHide() {
        hideTask?.cancel()
    }

    var isVisible: Bool { window?.isVisible ?? false }
    var tooltipWindow: NSWindow? { window }
}

// Panel that accepts clicks without stealing focus from the target app
private class ClickablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        // Add nonactivatingPanel so clicking doesn't activate our app
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: backingStoreType, defer: flag)
        self.becomesKeyOnlyIfNeeded = true
    }
}

// NSView wrapper that handles mouse tracking for the tooltip
private class TooltipTrackingView: NSView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        onMouseEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        onMouseExited?()
    }
}

// SwiftUI tooltip content
private struct FixTooltipView: View {
    let error: GrammarError
    let onFix: () -> Void
    let onIgnore: () -> Void

    private var isPolish: Bool { error.kind == .polish }

    private var accentColor: Color {
        isPolish ? Color(red: 0.8, green: 0.6, blue: 0.2) : .accentColor
    }

    private var reasonLabel: String {
        isPolish ? "Style suggestion" : error.reason
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(reasonLabel)
                .font(.system(size: 12))
                .foregroundStyle(isPolish ? Color(red: 0.8, green: 0.6, blue: 0.2) : Color.secondary)

            Button(action: onFix) {
                Text(error.correction)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(accentColor.opacity(0.1))
                    )
            }
            .buttonStyle(.plain)

            Divider()

            Button(action: onIgnore) {
                HStack(spacing: 4) {
                    Image(systemName: "hand.raised")
                        .font(.system(size: 10))
                    Text("Ignore")
                        .font(.system(size: 11))
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .frame(width: 180)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(accentColor.opacity(0.3), lineWidth: 0.5)
        )
    }
}
