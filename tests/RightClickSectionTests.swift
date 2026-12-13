import AppKit

@main struct RightClickSectionTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        for origin in [CGPoint.zero, CGPoint(x: -1440, y: 80)] {
            let visible = CGRect(origin: origin, size: CGSize(width: 1440, height: 810))
            for x in [1, 180, 720, 1439] {
                for y in [1, 405, 809] {
                    let point = CGPoint(x: origin.x + CGFloat(x), y: origin.y + CGFloat(y))
                    let frame = RightClickSection.frame(at: point, visible: visible, count: 7)
                    precondition(visible.contains(frame) && !frame.contains(point))
                }
            }
        }
        let section = RightClickSection()
        var selected = false
        let screen = NSScreen.main!.visibleFrame
        section.show(at: CGPoint(x: screen.midX, y: screen.midY), items: [
            .init(title: "Test action", icon: "doc") { selected = true }
        ])
        let panel = app.windows.first { $0 is NSPanel && $0.isVisible }!
        precondition(!panel.isKeyWindow && panel.styleMask.contains(.nonactivatingPanel))
        let button = panel.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.title.contains("Test action") }!
        precondition(button.acceptsFirstMouse(for: nil))
        button.performClick(nil)
        precondition(selected && !panel.isVisible)
        print("24 placement cases, nonactivating panel, action and dismissal passed")
    }
}
