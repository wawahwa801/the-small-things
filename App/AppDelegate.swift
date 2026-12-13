import AppKit
import EventKit
import SafariServices
import SmallThingsCore
import SwiftUI

#if !MENU_TESTS
@main
#endif
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private var window: NSWindow?
    private var globalActions: GlobalActions?
    private let reminders = ReminderService()
    private let hud = HUD()
    private lazy var quickMenu = QuickMenu(hud: hud, reminders: reminders) { [weak self] in self?.showWindow() }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Menu-bar apps have no default Edit menu for the tool text fields.
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit The Small Things", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(NSMenuItem())
        main.items[0].submenu = appMenu
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(NSMenuItem())
        main.items[1].submenu = edit
        NSApp.mainMenu = main
        NSApp.servicesProvider = quickMenu
        // Registered here so a URL that launched the app arrives before didFinishLaunching.
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        globalActions = GlobalActions(popup: { [weak self] nearPointer, target in
            self?.quickMenu.showGlobal(nearPointer: nearPointer, target: target)
        }, contextMenu: { [weak self] point, target in
            self?.quickMenu.showSection(at: point, target: target)
        }, settings: { [weak self] in self?.showWindow() })
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsServiceItem)) == nil &&
            event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) == nil
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        quickMenu.showClipboard()
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        quickMenu.showClipboard()
        return false
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    private func showWindow() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "The Small Things"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = NSHostingView(rootView: SettingsView(reminders: reminders))
            w.center()
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let raw = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let parts = URLComponents(string: raw)
        else { return }
        var query: [String: String] = [:]
        parts.queryItems?.forEach { query[$0.name] = $0.value }

        // Any website can open a thesmallthings:// link, so requests need the token only our extension has.
        let expected = Bundle.main.object(forInfoDictionaryKey: "SmallThingsToken") as? String
        guard let expected, !expected.isEmpty, query["token"] == expected else { return }

        switch parts.host {
        case "settings":
            showWindow()
        case "reminder":
            addReminder(query)
        case "move":
            moveFile(query)
        case "reveal":
            reveal(query)
        default:
            break
        }
    }

    private func addReminder(_ query: [String: String]) {
        let due = query["due"].flatMap { ISO8601DateFormatter().date(from: $0) }
        Task { @MainActor in
            do {
                try await reminders.add(title: query["title"] ?? "Reminder", due: due)
                hud.show("Added to Reminders")
            } catch {
                hud.show(error.localizedDescription)
            }
        }
    }

    private func moveFile(_ query: [String: String]) {
        guard let file = query["file"].flatMap(FileNaming.safeComponent),
              let folder = query["class"].flatMap(FileNaming.safeComponent)
        else { return }
        guard let root = Settings.classRoot else {
            hud.show("Choose a class folder in The Small Things. Your file is in Downloads.")
            showWindow()
            return
        }
        do {
            let directory = root.appendingPathComponent(folder, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let target = FileNaming.uniqueURL(in: directory, filename: file)
            try FileManager.default.moveItem(at: FileNaming.downloads.appendingPathComponent(file), to: target)
            hud.show("Moved to \(folder)")
        } catch {
            hud.show("Couldn't move the file. It's still in Downloads.")
        }
    }

    private func reveal(_ query: [String: String]) {
        guard let file = query["file"].flatMap(FileNaming.safeComponent) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([FileNaming.downloads.appendingPathComponent(file)])
    }
}

enum Settings {
    private static let key = "classRootPath"

    static var classRoot: URL? {
        get { UserDefaults.standard.string(forKey: key).map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { UserDefaults.standard.set(newValue?.path, forKey: key) }
    }
}

final class ReminderService {
    private let store = EKEventStore()

    var status: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .reminder) }

    @discardableResult
    func requestAccess() async throws -> Bool {
        try await store.requestFullAccessToReminders()
    }

    func add(title: String, due: Date?) async throws {
        guard try await requestAccess() else {
            throw ToolError.failed("Allow Reminders for The Small Things in System Settings.")
        }
        guard let list = store.defaultCalendarForNewReminders() else {
            throw ToolError.failed("No default Reminders list was found.")
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = list
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .timeZone], from: due)
            reminder.addAlarm(EKAlarm(absoluteDate: due))
        }
        try store.save(reminder, commit: true)
    }
}

/// A brief confirmation that doesn't take focus away from Safari.
final class HUD {
    private var panel: NSPanel?
    private var hideTask: DispatchWorkItem?

    func show(_ message: String) {
        panel?.orderOut(nil)
        let label = NSTextField(wrappingLabelWithString: message)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.alignment = .center
        label.textColor = .labelColor
        label.frame = NSRect(x: 20, y: 14, width: 280, height: 40)
        label.sizeToFit()
        let height = label.frame.height + 28
        label.frame = NSRect(x: 20, y: 14, width: 280, height: label.frame.height)

        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: height),
                        styleMask: [.nonactivatingPanel, .hudWindow, .utilityWindow], backing: .buffered, defer: false)
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView?.addSubview(label)
        if let screen = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: screen.midX - 160, y: screen.maxY - height - 24))
        }
        p.orderFrontRegardless()
        panel = p

        hideTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.panel?.orderOut(nil)
            self.hideTask = nil
        }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: task)
    }
}

enum ExtensionInfo {
    static let identifier = "local.thesmallthings.app.extension"
}
