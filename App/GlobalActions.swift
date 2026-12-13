import AppKit
import SafariServices
import Carbon.HIToolbox

final class GlobalActions: NSObject {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var mouseMonitor: Any?
    private let contextMenu: (CGPoint?, ClickTarget?) -> Void
    private let permission = NSMenuItem(title: "Allow Access to Clicked Items…", action: #selector(requestSetupIfNeeded), keyEquivalent: "")
    private var activation = 0
    private let gesture = NSMenuItem(title: "Right-Click Tools", action: #selector(toggleGesture), keyEquivalent: "")
    private let shortcut = NSMenuItem(title: "", action: #selector(openPopup), keyEquivalent: "")
    private let popup: (Bool, ClickTarget?) -> Void
    private let settings: () -> Void

    init(popup: @escaping (Bool, ClickTarget?) -> Void, contextMenu: @escaping (CGPoint?, ClickTarget?) -> Void, settings: @escaping () -> Void) {
        self.popup = popup
        self.contextMenu = contextMenu
        self.settings = settings
        super.init()
        status.button?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "The Small Things")
        status.button?.toolTip = "The Small Things"
        let menu = NSMenu()
        menu.addItem(shortcut)
        menu.addItem(gesture)
        menu.addItem(permission)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Quit The Small Things", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items where !item.isSeparatorItem { item.target = self }
        status.menu = menu

        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x54535447, id.id == 1 else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<GlobalActions>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { owner.openPopup() }
            return noErr
        }, 1, &type, context, &handler)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshShortcut),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        refreshShortcut()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshGesture),
            name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func openPopup() { popup(false, nil) }
    @objc private func openSettings() { settings() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func refreshShortcut() {
        refreshGesture()
        // Leave Safari's page-aware palette in charge of Control-S.
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        activation += 1
        let current = activation
        guard app == "com.apple.Safari" || app == "com.apple.SafariTechnologyPreview" else {
            routeShortcut(toExtension: false)
            return
        }
        routeShortcut(toExtension: true)
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: ExtensionInfo.identifier) { [weak self] state, _ in
            DispatchQueue.main.async {
                guard let self, current == self.activation else { return }
                self.routeShortcut(toExtension: state?.isEnabled == true)
            }
        }
    }

    private func routeShortcut(toExtension enabled: Bool) {
        if enabled {
            if let hotKey { UnregisterEventHotKey(hotKey) }
            hotKey = nil
            shortcut.title = "Open Quick Actions"
            return
        }
        if hotKey == nil, handler != nil {
            let id = EventHotKeyID(signature: 0x54535447, id: 1)
            RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(controlKey), id, GetApplicationEventTarget(), 0, &hotKey)
        }
        shortcut.title = hotKey == nil ? "Open Quick Actions (shortcut unavailable)" : "Open Quick Actions    ⌃S"
    }

    private var wantsGesture: Bool {
        get { UserDefaults.standard.object(forKey: "optionRightClick") as? Bool != false }
        set { UserDefaults.standard.set(newValue, forKey: "optionRightClick") }
    }

    @objc func requestSetupIfNeeded() {
        guard !AXIsProcessTrusted() else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleGesture() {
        wantsGesture = mouseMonitor == nil
        refreshGesture()
    }

    @objc private func refreshGesture() {
        permission.isHidden = AXIsProcessTrusted()
        if !wantsGesture, let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
            contextMenu(nil, nil)
        }
        if wantsGesture && mouseMonitor == nil {
            // Observe the click without suppressing the other app's menu.
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.rightMouseDown, .leftMouseDown, .otherMouseDown, .scrollWheel]
            ) { [weak self] event in self?.handleMouse(event) }
        }
        gesture.state = mouseMonitor == nil ? .off : .on
        gesture.title = wantsGesture && mouseMonitor == nil ? "Retry Right-Click Tools…" : "Right-Click Tools"
    }

    private func handleMouse(_ event: NSEvent) {
        contextMenu(nil, nil)
        let flags = event.modifierFlags.intersection([.option, .control, .command, .shift])
        let force = event.type == .rightMouseDown && flags == .option
        guard force || (event.type == .rightMouseDown && flags.isEmpty) ||
                (event.type == .leftMouseDown && flags == .control) else { return }
        let point = NSEvent.mouseLocation
        guard NSScreen.screens.contains(where: { $0.visibleFrame.contains(point) }) else { return }
        let target = AXIsProcessTrusted() ? event.cgEvent.flatMap { ClickTarget.at($0.location) } : nil
        if force { popup(true, target) }
        else { contextMenu(point, target) }
    }
}
