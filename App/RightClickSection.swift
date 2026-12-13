import AppKit

/// An independent menu surface. Showing it must leave the source app active.
final class RightClickSection: NSObject {
    struct Item {
        let title: String
        let icon: String
        let perform: () -> Void
    }

    private final class Row: NSButton {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private var panel: NSPanel?
    private var items: [Item] = []
    private var timeout: Timer?

    @objc func dismiss() {
        timeout?.invalidate()
        timeout = nil
        panel?.orderOut(nil)
        panel = nil
        items = []
    }

    static func frame(at point: CGPoint, visible: CGRect, count: Int) -> CGRect {
        let width: CGFloat = 242
        let height = CGFloat(count * 27 + 48)
        // AppKit normally opens to the right and flips near the screen edge.
        let left = point.x - width - 12
        let right = point.x + 12
        let roomOnRight = visible.maxX - point.x
        var x = left
        var y = point.y - height + 5
        if left < visible.minX || roomOnRight < 300 {
            x = right
            // Near an edge, put the section on the opposite vertical side
            // from a typical menu so it never covers the click itself.
            if left < visible.minX || roomOnRight < width + 12 {
                y = point.y + height + 12 <= visible.maxY ? point.y + 12 : point.y - height - 12
            }
        }
        return CGRect(x: max(visible.minX, min(x, visible.maxX - width)),
                      y: max(visible.minY, min(y, visible.maxY - height)),
                      width: width, height: height)
    }

    func show(at point: CGPoint, items: [Item], context: String? = nil) {
        dismiss()
        guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(point) }) else { return }
        self.items = items
        let frame = Self.frame(at: point, visible: screen.visibleFrame, count: items.count)
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        let view = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
        view.material = .menu
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 11
        view.layer?.masksToBounds = true
        let header = NSTextField(labelWithString: context.map { "The Small Things · " + $0 } ?? "The Small Things")
        header.font = .systemFont(ofSize: 12, weight: .semibold)
        header.textColor = .secondaryLabelColor
        header.frame = CGRect(x: 13, y: frame.height - 25, width: 190, height: 17)
        view.addSubview(header)
        let close = Row(title: "×", target: self, action: #selector(dismiss))
        close.isBordered = false
        close.setAccessibilityLabel("Dismiss The Small Things")
        close.frame = CGRect(x: frame.width - 31, y: frame.height - 28, width: 23, height: 23)
        view.addSubview(close)
        let divider = NSBox(frame: CGRect(x: 12, y: 38, width: frame.width - 24, height: 1))
        divider.boxType = .separator
        if items.count > 1 { view.addSubview(divider) }
        for (index, item) in items.enumerated() {
            let button = Row(title: "  " + item.title, target: self, action: #selector(choose(_:)))
            button.tag = index
            button.bezelStyle = .inline
            button.isBordered = false
            button.alignment = .left
            button.font = .systemFont(ofSize: 13)
            button.image = NSImage(systemSymbolName: item.icon, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.frame = CGRect(x: 12, y: index == items.count - 1 ? 8 : frame.height - 32 - CGFloat(index + 1) * 27,
                                  width: frame.width - 24, height: 27)
            view.addSubview(button)
        }
        window.contentView = view
        panel = window
        window.orderFrontRegardless()
        timeout = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in self?.dismiss() }
    }

    @objc private func choose(_ button: NSButton) {
        guard items.indices.contains(button.tag) else { return }
        let item = items[button.tag]
        dismiss()
        item.perform()
    }
}
