import AppKit

@main struct QuickMenuTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let menu = QuickMenu(hud: HUD(), reminders: ReminderService(), showSettings: {})
        let screen = NSScreen.main!.visibleFrame
        let point = CGPoint(x: screen.midX, y: screen.midY)
        let cases: [(ClickTarget?, [String])] = [
            (.selection("A sentence"), ["Make Reminder", "Paste as Table", "Copy as Plain Text"]),
            (.selection("https://example.org"), ["Copy as Citation", "Copy Link", "Open Link"]),
            (.image(screen), ["Image Tools", "Remove Image Background", "Copy Text from Image"]),
            (.file(URL(fileURLWithPath: "/tmp/Example.pdf")), ["PDF Tools", "Name a File", "Default Apps", "Copy File Name", "Copy File Path"]),
            (.file(URL(fileURLWithPath: "/tmp/Example.txt")), ["Name a File", "Default Apps", "Copy File Name", "Copy File Path"]),
            (nil, ["Use Clipboard…"])
        ]
        for (target, expected) in cases {
            menu.showSection(at: point, target: target)
            let section = app.windows.first { $0.isVisible && $0.styleMask.contains(.nonactivatingPanel) }!
            let rows = section.contentView!.subviews.compactMap { $0 as? NSButton }.filter { $0.title != "×" }
            let titles = rows.map { $0.title.trimmingCharacters(in: .whitespaces) }
            precondition(titles == expected + ["More Tools…"], "Unexpected rows: \(titles)")
            if target != nil {
                rows.last!.performClick(nil)
                precondition(!section.isVisible)
                let full = app.windows.first { $0.isVisible && $0.title == "The Small Things" }!
                precondition(full.frame.height > 280)
                full.close()
            }
        }
        menu.showSection(at: nil, target: nil)
        print("6 contextual menus and 5 More Tools transitions passed")
    }
}
