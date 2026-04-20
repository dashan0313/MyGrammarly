import ApplicationServices
import AppKit

// MARK: - C callback (must be a free function, not a method)

private func axObserverCallback(
    observer: AXObserver,
    element: AXUIElement,
    notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let monitor = Unmanaged<AXMonitor>.fromOpaque(refcon).takeUnretainedValue()
    monitor.handleNotification(element: element, notification: notification as String)
}

// MARK: - AXMonitor

final class AXMonitor {

    // MARK: Callbacks

    var onTextChanged: ((String) -> Void)?
    var onFocusChanged: ((String, Bool) -> Void)?  // (appName, hasTextField)

    // MARK: State

    private(set) var currentElement: AXUIElement?

    private var appObserver: AXObserver?
    private var valueObserver: AXObserver?
    private var currentAppPID: pid_t?
    private var notificationObserver: NSObjectProtocol?

    // MARK: - Roles to monitor

    private static let textRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField"
    ]

    // MARK: - Public API

    func start() {
        debugLog("start() — AXIsProcessTrusted: \(AXIsProcessTrusted())")
        notificationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication
            else { return }
            self?.switchToApp(app)
        }

        // Bootstrap with the currently active app (if any)
        if let active = NSWorkspace.shared.frontmostApplication {
            switchToApp(active)
        }
    }

    func stop() {
        if let obs = notificationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            notificationObserver = nil
        }
        tearDownAppObserver()
        tearDownValueObserver()
        currentElement = nil
    }

    func readCurrentText() -> String? {
        guard let element = currentElement else { return nil }
        return axStringAttribute(element, kAXValueAttribute as CFString)
    }

    // MARK: - App switch

    private func switchToApp(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid != currentAppPID else {
            debugLog("switchToApp: same app, skip")
            return
        }

        tearDownAppObserver()
        tearDownValueObserver()
        currentElement = nil
        currentAppPID = pid

        let appName = app.localizedName ?? "Unknown"
        var observer: AXObserver?
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        let createResult = AXObserverCreate(pid, axObserverCallback, &observer)
        guard createResult == .success, let observer else {
            debugLog("AXObserverCreate FAILED (\(createResult.rawValue)) for \(appName)")
            return
        }

        let appElement = AXUIElementCreateApplication(pid)

        let result = AXObserverAddNotification(
            observer,
            appElement,
            kAXFocusedUIElementChangedNotification as CFString,
            refcon
        )

        guard result == .success || result == .notificationAlreadyRegistered else {
            debugLog("AddNotification FAILED (\(result.rawValue)) for \(appName)")
            return
        }

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )
        appObserver = observer

        // Check whether the currently focused element is already a text field
        let textEl = focusedTextElement(pid: pid)
        let hasTextField = textEl != nil
        debugLog("switchToApp: \(appName) hasTextField=\(hasTextField)")
        onFocusChanged?(appName, hasTextField)
        if let el = textEl {
            attachValueObserver(to: el, pid: pid)
            if let text = axStringAttribute(el, kAXValueAttribute as CFString) {
                debugLog("Initial text: \(text.prefix(80))")
                onTextChanged?(text)
            }
        }
    }

    // MARK: - Focus change handler (called from C callback)

    func handleNotification(element: AXUIElement, notification: String) {
        let focusChanged = kAXFocusedUIElementChangedNotification as String
        let valueChanged = kAXValueChangedNotification as String

        switch notification {
        case focusChanged:
            tearDownValueObserver()
            currentElement = nil

            guard let pid = currentAppPID else { return }
            let appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "Unknown"

            // First try the element passed by the callback directly
            let role = axStringAttribute(element, kAXRoleAttribute as CFString)

            if let role, AXMonitor.textRoles.contains(role) {
                debugLog("focusChanged: attaching to \(role)")
                attachValueObserver(to: element, pid: pid)
                onFocusChanged?(appName, true)
                // Read initial text from newly focused field
                if let text = axStringAttribute(element, kAXValueAttribute as CFString) {
                    debugLog("focusChanged initial text: \(text.prefix(60))")
                    onTextChanged?(text)
                }
            } else if let textEl = focusedTextElement(pid: pid) {
                debugLog("focusChanged: fallback found text element")
                attachValueObserver(to: textEl, pid: pid)
                onFocusChanged?(appName, true)
                if let text = axStringAttribute(textEl, kAXValueAttribute as CFString) {
                    onTextChanged?(text)
                }
            } else {
                // Not a text field — ignore silently (don't spam logs)
                onFocusChanged?(appName, false)
            }

        case valueChanged:
            guard let text = axStringAttribute(element, kAXValueAttribute as CFString) else {
                debugLog("valueChanged but no text")
                return
            }
            debugLog("valueChanged: \(text.prefix(80))")
            onTextChanged?(text)

        default:
            break
        }
    }

    // MARK: - Value observer

    private func attachValueObserver(to element: AXUIElement, pid: pid_t) {
        currentElement = element

        var observer: AXObserver?
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard AXObserverCreate(pid, axObserverCallback, &observer) == .success,
              let observer
        else { return }

        let result = AXObserverAddNotification(
            observer,
            element,
            kAXValueChangedNotification as CFString,
            refcon
        )

        guard result == .success || result == .notificationAlreadyRegistered else { return }

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )
        valueObserver = observer
    }

    // MARK: - Teardown helpers

    private func tearDownAppObserver() {
        if let obs = appObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(obs),
                .defaultMode
            )
            appObserver = nil
        }
        currentAppPID = nil
    }

    private func tearDownValueObserver() {
        if let obs = valueObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(obs),
                .defaultMode
            )
            valueObserver = nil
        }
    }

    // MARK: - AX helpers

    private func focusedTextElement(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        let copyResult = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value)
        guard copyResult == .success, let element = value else {
            debugLog("focusedTextElement: CopyAttribute failed (\(copyResult.rawValue))")
            return nil
        }

        let axElement = element as! AXUIElement  // swiftlint:disable:this force_cast
        let role = axStringAttribute(axElement, kAXRoleAttribute as CFString)
        debugLog("focusedTextElement: role=\(role ?? "nil")")
        guard let role, AXMonitor.textRoles.contains(role) else { return nil }

        return axElement
    }

    private func axStringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let str = value as? String
        else { return nil }
        return str
    }
}
