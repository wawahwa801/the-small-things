import AppKit

enum ClickTarget {
    case file(URL)
    case selection(String)
    case image(CGRect)

    static func at(_ point: CGPoint) -> ClickTarget? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.04)
        defer { AXUIElementSetMessagingTimeout(system, 0) }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success, pid != getpid() else { return nil }
        let finder = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder"
        return HitTest(point: point, finder: finder).resolve(hit, app: AXUIElementCreateApplication(pid))
    }
}

// Bound cross-process calls so a slow app cannot stall the panel.
private struct HitTest {
    let point: CGPoint
    let finder: Bool
    private let deadline = ProcessInfo.processInfo.systemUptime + 0.11
    private var expired: Bool { ProcessInfo.processInfo.systemUptime >= deadline }

    private func read(_ element: AXUIElement, _ key: String, parameter: CFTypeRef? = nil) -> CFTypeRef? {
        guard !expired else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.02)
        var value: CFTypeRef?
        let result: AXError
        if let parameter {
            result = AXUIElementCopyParameterizedAttributeValue(element, key as CFString, parameter, &value)
        } else {
            result = AXUIElementCopyAttributeValue(element, key as CFString, &value)
        }
        return result == .success ? value : nil
    }

    private func element(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func unpack<T>(_ value: CFTypeRef?, _ type: AXValueType, into output: inout T) -> Bool {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return false }
        return withUnsafeMutablePointer(to: &output) { AXValueGetValue(value as! AXValue, type, $0) }
    }

    private func frame(_ item: AXUIElement) -> CGRect? {
        var rect = CGRect.zero
        if unpack(read(item, "AXFrame"), .cgRect, into: &rect) { return rect }
        guard unpack(read(item, kAXPositionAttribute), .cgPoint, into: &rect.origin),
              unpack(read(item, kAXSizeAttribute), .cgSize, into: &rect.size) else { return nil }
        return rect
    }

    private func file(_ item: AXUIElement) -> URL? {
        for key in finder ? [kAXURLAttribute, "AXFilename", kAXValueAttribute] : [kAXURLAttribute, "AXFilename"] {
            let raw = read(item, key)
            var url = raw as? URL
            if let string = raw as? String {
                if string.hasPrefix("/") { url = URL(fileURLWithPath: string, isDirectory: false) }
                else if string.hasPrefix("file:") { url = URL(string: string) }
            }
            if let url, url.isFileURL, !url.hasDirectoryPath, url.path != "/" { return url }
        }
        return nil
    }

    private func selection(_ item: AXUIElement) -> String? {
        // Web views can expose a text marker instead of a character range.
        let plain = read(item, kAXSelectedTextAttribute) as? String
        let marker = read(item, "AXSelectedTextMarkerRange")
        var bounds = CGRect.zero
        if let marker, unpack(read(item, "AXBoundsForTextMarkerRange", parameter: marker), .cgRect, into: &bounds),
           bounds.contains(point), let text = plain ?? (read(item, "AXStringForTextMarkerRange", parameter: marker) as? String),
           !text.isEmpty { return text }
        guard let plain, !plain.isEmpty else { return nil }
        if let range = read(item, kAXSelectedTextRangeAttribute) {
            var position = point
            var selected = CFRange()
            var clicked = CFRange()
            if let parameter = AXValueCreate(.cgPoint, &position),
               unpack(range, .cfRange, into: &selected),
               unpack(read(item, kAXRangeForPositionParameterizedAttribute, parameter: parameter), .cfRange, into: &clicked),
               clicked.location >= 0, selected.location >= 0 {
                return clicked.location >= selected.location && clicked.location - selected.location < selected.length ? plain : nil
            }
            if unpack(read(item, kAXBoundsForRangeParameterizedAttribute, parameter: range), .cgRect, into: &bounds),
               !bounds.isEmpty { return bounds.contains(point) ? plain : nil }
        }
        // Some controls only publish selected text and their own frame.
        if let rect = frame(item), rect.contains(point), rect.height <= 64 { return plain }
        return nil
    }

    func resolve(_ hit: AXUIElement, app: AXUIElement) -> ClickTarget? {
        var current: AXUIElement? = hit
        var image: CGRect?
        var link: URL?
        var checkedFocus = false
        let focused = element(read(app, kAXFocusedUIElementAttribute))
        for _ in 0..<10 {
            guard let item = current, !expired else { break }
            let role = read(item, kAXRoleAttribute) as? String ?? ""
            if [kAXWindowRole, kAXApplicationRole, kAXMenuRole, kAXMenuItemRole, kAXMenuBarRole].contains(role) { break }
            if read(item, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return nil }
            if let focused, CFEqual(item, focused) { checkedFocus = true }
            if let text = selection(item) { return .selection(text) }
            if let url = file(item) { return .file(url) }
            // Only links own a destination. Web areas also publish the page URL.
            if role == "AXLink", link == nil {
                let raw = read(item, kAXURLAttribute) ?? read(item, kAXValueAttribute)
                if let url = (raw as? URL) ?? (raw as? String).flatMap(URL.init(string:)),
                   ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                   url.host != nil, url.user == nil, url.password == nil {
                    link = url
                }
            }
            // Finder list view may put the URL in the name cell beside the clicked column.
            if finder && [kAXRowRole, kAXCellRole].contains(role),
               let children = read(item, kAXChildrenAttribute) as? [AXUIElement] {
                for child in children.prefix(8) {
                    if let url = file(child) { return .file(url) }
                    if let cells = read(child, kAXChildrenAttribute) as? [AXUIElement] {
                        for cell in cells.prefix(3) {
                            if let url = file(cell) { return .file(url) }
                        }
                    }
                }
            }
            if !finder, role == kAXImageRole, image == nil, let rect = frame(item),
               rect.contains(point), rect.width >= 24, rect.height >= 24 { image = rect }
            current = element(read(item, kAXParentAttribute))
        }
        if !checkedFocus, let focused, read(focused, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
           let text = selection(focused) { return .selection(text) }
        if let image { return .image(image) }
        return link.map { .selection($0.absoluteString) }
    }
}
