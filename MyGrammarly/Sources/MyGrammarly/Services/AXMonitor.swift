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
        guard pid != currentAppPID else { return }

        tearDownAppObserver()
        tearDownValueObserver()
        currentElement = nil
        currentAppPID = pid

        let appName = app.localizedName ?? "Unknown"
        var observer: AXObserver?
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard AXObserverCreate(pid, axObserverCallback, &observer) == .success,
              let observer
        else { return }

        let appElement = AXUIElementCreateApplication(pid)

        let result = AXObserverAddNotification(
            observer,
            appElement,
            kAXFocusedUIElementChangedNotification as CFString,
            refcon
        )

        guard result == .success || result == .notificationAlreadyRegistered else { return }

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )
        appObserver = observer

        // Check whether the currently focused element is already a text field
        let hasTextField = focusedTextElement(pid: pid) != nil
        onFocusChanged?(appName, hasTextField)
        if let el = focusedTextElement(pid: pid) {
            attachValueObserver(to: el, pid: pid)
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

            if let textEl = focusedTextElement(pid: pid) {
                attachValueObserver(to: textEl, pid: pid)
                onFocusChanged?(appName, true)
            } else {
                onFocusChanged?(appName, false)
            }

        case valueChanged:
            guard let text = axStringAttribute(element, kAXValueAttribute as CFString) else { return }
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
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let element = value
        else { return nil }

        let axElement = element as! AXUIElement  // swiftlint:disable:this force_cast
        guard let role = axStringAttribute(axElement, kAXRoleAttribute as CFString),
              AXMonitor.textRoles.contains(role)
        else { return nil }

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
