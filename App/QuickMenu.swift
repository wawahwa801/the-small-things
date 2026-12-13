import AppKit
import SmallThingsCore
import SwiftUI
import UniformTypeIdentifiers

final class QuickMenu: NSObject, NSWindowDelegate {
    private enum Input {
        case files([URL])
        case text(String)
        case image(Data)
        case screenImage(CGRect)
        case empty
    }

    private struct Action: Identifiable {
        let title: String
        let icon: String
        let perform: () -> Void

        var id: String { title }
    }

    private let reminders: ReminderService
    private var field: AXUIElement?
    private let hud: HUD
    private let showSettings: () -> Void
    private var panel: NSPanel?
    private let section = RightClickSection()

    func showSection(at point: CGPoint?, target: ClickTarget?) {
        section.dismiss()
        guard let point, panel?.attachedSheet == nil else { return }
        field = Self.focusedField()
        switch target {
        case .file(let url): show(.files([url]), nearPointer: true, sectionPoint: point)
        case .selection(let text): show(.text(text), nearPointer: true, sectionPoint: point)
        case .image(let rect): show(.screenImage(rect), nearPointer: true, sectionPoint: point)
        case nil: show(.empty, nearPointer: true, sectionPoint: point)
        }
    }

    init(hud: HUD, reminders: ReminderService, showSettings: @escaping () -> Void) {
        self.reminders = reminders
        self.hud = hud
        self.showSettings = showSettings
        super.init()
    }

    func showGlobal(nearPointer: Bool, target: ClickTarget?) {
        guard panel?.attachedSheet == nil else { return }
        field = Self.focusedField()
        if let target {
            switch target {
            case .file(let url): show(.files([url]), nearPointer: true)
            case .selection(let text): show(.text(text), nearPointer: true)
            case .image(let rect): show(.screenImage(rect), nearPointer: true)
            }
            return
        }
        var selected: CFTypeRef?
        if let field,
           AXUIElementCopyAttributeValue(field, kAXSelectedTextAttribute as CFString, &selected) == .success,
           let text = selected as? String, !text.isEmpty {
            show(.text(text), nearPointer: nearPointer)
        } else {
            show(read(.general), nearPointer: nearPointer)
        }
    }

    private static func focusedField() -> AXUIElement? {
        var focused: CFTypeRef?
        guard AXIsProcessTrusted(),
              AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &role)
        return role as? String == kAXSecureTextFieldSubrole ? nil : element
    }

    func showClipboard() {
        field = nil
        show(read(.general), nearPointer: false)
    }

    @objc func showTools(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        field = Self.focusedField()
        show(read(pasteboard), nearPointer: true)
    }

    @objc func showClipboardTools(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        showClipboard()
    }

    func windowWillClose(_ notification: Notification) {
        panel = nil
    }

    private func read(_ pasteboard: NSPasteboard) -> Input {
        let files = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty { return .files(files) }
        if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) { return .image(data) }
        if let text = pasteboard.string(forType: .string) ?? pasteboard.string(forType: .URL), !text.isEmpty { return .text(text) }
        return .empty
    }

    private func show(_ input: Input, nearPointer: Bool, sectionPoint: CGPoint? = nil) {
        let title: String
        let detail: String?
        var actions: [Action] = []
        var tools: [MacTool] = []
        switch input {
        case .files(let urls):
            let isImage = urls.contains(where: Self.isImage)
            let isPDF = urls.contains { $0.pathExtension.lowercased() == "pdf" }
            title = urls.count == 1 ? (isImage ? "Image" : isPDF ? "PDF" : "File") : "\(urls.count) files"
            if isImage { tools.append(.image) }
            if isPDF { tools.append(.pdf) }
            tools.append(.name)
            if !isImage { tools.append(.apps) }
            detail = urls.map(\.lastPathComponent).joined(separator: ", ")
            if isImage {
                actions.append(Action(title: "Remove Image Background", icon: "person.crop.rectangle") { [weak self] in
                    self?.removeBackground(input)
                })
            }
            actions.append(Action(title: "Copy File Name" + (urls.count == 1 ? "" : "s"), icon: "doc.on.doc") { [weak self] in
                self?.copy(urls.map(\.lastPathComponent).joined(separator: "\n"))
            })
            actions.append(Action(title: "Copy File Path" + (urls.count == 1 ? "" : "s"), icon: "folder") { [weak self] in
                self?.copy(urls.map(\.path).joined(separator: "\n"))
            })
        case .text(let text):
            if let url = NativeCitation.webLink(text) {
                tools = [.citation]
                title = "Link"
                detail = url.absoluteString
                actions.append(Action(title: "Copy Link", icon: "link") { [weak self] in self?.copy(url.absoluteString) })
                actions.append(Action(title: "Open Link", icon: "arrow.up.right.square") { [weak self] in
                    self?.panel?.close()
                    NSWorkspace.shared.open(url)
                })
            } else {
                tools = [.reminder, .table]
                title = nearPointer ? "Selected Text" : "Text"
                detail = text.trimmingCharacters(in: .whitespacesAndNewlines)
                actions.append(Action(title: "Copy as Plain Text", icon: "text.alignleft") { [weak self] in self?.copy(text) })
            }
        case .screenImage:
            tools = [.image]
            actions.append(Action(title: "Remove Image Background", icon: "person.crop.rectangle") { [weak self] in
                self?.captureImage(input, removeBackground: true)
            })
            title = "On-screen Image"
            detail = "Image Tools captures the visible pixels of this image."
        case .image:
            tools = [.image]
            title = "Image"
            detail = nil
            actions.append(Action(title: "Remove Image Background", icon: "person.crop.rectangle") { [weak self] in
                self?.removeBackground(input)
            })
        case .empty:
            title = "Quick Actions"
            detail = "Press a letter or choose a tool."
        }

        if nearPointer && tools.contains(.image) {
            actions.append(Action(title: "Copy Text from Image", icon: "text.viewfinder") { [weak self] in
                self?.copyImageText(input)
            })
        }
        if sectionPoint != nil && tools.isEmpty {
            actions.append(Action(title: "Use Clipboard…", icon: "doc.on.clipboard") { [weak self] in
                self?.showClipboard()
            })
        }
        if nearPointer && (!tools.isEmpty || sectionPoint != nil) {
            actions.append(Action(title: "More Tools…", icon: "square.grid.2x2") { [weak self] in
                if case .empty = input { self?.showGlobal(nearPointer: false, target: nil) }
                else { self?.show(input, nearPointer: false) }
            })
        } else {
            tools = MacTool.allCases
            actions.append(Action(title: "Choose Files…", icon: "plus.circle") { [weak self] in self?.chooseFiles() })
        }

        if let sectionPoint {
            let items = tools.map { tool in
                RightClickSection.Item(title: tool.title, icon: tool.icon) { [weak self] in self?.open(tool, input: input) }
            } + actions.map { RightClickSection.Item(title: $0.title, icon: $0.icon, perform: $0.perform) }
            section.show(at: sectionPoint, items: items, context: tools.isEmpty ? nil : title)
            return
        }
        let view = QuickActionsView(title: title, detail: detail, tools: tools, actions: actions,
                                    open: { [weak self] tool in self?.open(tool, input: input) }) { [weak self] in self?.panel?.close() }
        showPanel(view, title: "The Small Things", nearPointer: nearPointer)
    }

    private func open(_ tool: MacTool, input: Input) {
        var text = ""
        var files: [URL] = []
        var image: Data?
        switch input {
        case .text(let value): text = value
        case .files(let urls): files = urls
        case .image(let data): image = data
        case .screenImage:
            if tool == .image { captureImage(input, removeBackground: false); return }
        case .empty: break
        }
        switch tool {
        case .citation: showCitation(link: NativeCitation.webLink(text))
        case .settings, .apps:
            panel?.close()
            showSettings()
        case .ocr:
            panel?.close()
            captureText()
        case .reminder:
            showPanel(ReminderEditor(text: text, service: reminders, done: { [weak self] message in
                self?.complete(message)
            }), title: tool.title, nearPointer: false)
        case .table:
            showPanel(TableEditor(text: text, copy: { [weak self] in self?.copy($0) }), title: tool.title, nearPointer: false)
        case .profile:
            showPanel(ProfileEditor { [weak self] value in
                guard let self else { return }
                if let field = self.field,
                   AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, value as CFString) == .success {
                    self.complete("Filled field")
                } else {
                    self.copy(value)
                    self.hud.show("Field unavailable. Copied for pasting.")
                }
            }, title: tool.title, nearPointer: false)
        case .name, .pdf, .image:
            showPanel(FileEditor(tool: tool, files: files, image: image), title: tool.title, nearPointer: false)
        }
    }

    private func complete(_ message: String) {
        panel?.close()
        hud.show(message)
    }

    private func captureImage(_ input: Input, removeBackground: Bool) {
        guard case .screenImage(let rect) = input else { return }
        panel?.close()
        Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(180))
                let data = try await Task.detached { try ScreenText.image(in: rect) }.value
                if removeBackground { self.removeBackground(.image(data)) }
                else { self.open(.image, input: .image(data)) }
            } catch { hud.show(error.localizedDescription) }
        }
    }

    private func copyImageText(_ input: Input) {
        panel?.close()
        Task { @MainActor in
            do {
                if case .screenImage = input { try await Task.sleep(for: .milliseconds(180)) }
                let text = try await Task.detached { () throws -> String in
                    let data: Data
                    switch input {
                    case .files(let urls):
                        guard let file = urls.first(where: Self.isImage) else { throw ToolError.unreadable("the image") }
                        return try ImageTools.recognizeText(in: ImageTools.loadImage(file))
                    case .image(let bytes): data = bytes
                    case .screenImage(let rect): data = try ScreenText.image(in: rect)
                    default: throw ToolError.unreadable("the image")
                    }
                    guard let image = NSBitmapImageRep(data: data)?.cgImage else { throw ToolError.unreadable("the image") }
                    return try ImageTools.recognizeText(in: image)
                }.value
                if text.isEmpty { hud.show("No text found") }
                else { copy(text) }
            } catch { hud.show(error.localizedDescription) }
        }
    }

    private func captureText() {
        Task { @MainActor in
            do {
                let text = try await Task.detached { try ScreenText.capture() }.value
                guard let text else { return }
                if text.isEmpty { hud.show("No text found") }
                else {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    hud.show("Copied screen text")
                }
            } catch { hud.show(error.localizedDescription) }
        }
    }

    private func showPanel<Content: View>(_ content: Content, title: String, nearPointer: Bool) {
        section.dismiss()
        panel?.close()
        let window = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow],
                             backing: .buffered, defer: false)
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isFloatingPanel = true
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        let view = NSHostingView(rootView: content)
        window.contentView = view
        window.setContentSize(view.fittingSize)
        panel = window

        if nearPointer, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            let pointer = NSEvent.mouseLocation
            let visible = screen.visibleFrame
            let x = max(visible.minX, min(pointer.x, visible.maxX - window.frame.width))
            let top = max(visible.minY + window.frame.height, min(pointer.y, visible.maxY))
            window.setFrameTopLeftPoint(NSPoint(x: x, y: top))
        } else {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func showCitation(link: URL? = nil) {
        let content = NativeCitationView(link: link) { [weak self] citation in
            self?.copy(citation.text, html: citation.html)
        } onCancel: { [weak self] in self?.panel?.close() }
        showPanel(content, title: "Copy as Citation", nearPointer: false)
    }

    private func chooseFiles() {
        guard let panel else { return }
        let chooser = NSOpenPanel()
        chooser.canChooseDirectories = false
        chooser.allowsMultipleSelection = true
        chooser.prompt = "Choose Files"
        chooser.beginSheetModal(for: panel) { [weak self] response in
            if response == .OK { self?.show(.files(chooser.urls), nearPointer: false) }
        }
    }

    private static func isImage(_ url: URL) -> Bool {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: url.pathExtension)
        return type?.conforms(to: .image) == true
    }

    private func copy(_ value: String, html: String? = nil) {
        panel?.close()
        let pasteboard = NSPasteboard.general
        let item = NSPasteboardItem()
        item.setString(value, forType: .string)
        if let html { item.setString(html, forType: .html) }
        pasteboard.clearContents()
        if pasteboard.writeObjects([item]) { hud.show("Copied") }
    }

    private func removeBackground(_ input: Input) {
        panel?.close()
        hud.show("Removing image background…")
        Task { @MainActor in
            do {
                let files = try await Task.detached(priority: .userInitiated) {
                    try Self.saveTransparentPNGs(from: input)
                }.value
                if files.count == 1, let file = files.first {
                    hud.show("Saved \(file.lastPathComponent) to Downloads")
                } else {
                    hud.show("Saved \(files.count) transparent PNGs to Downloads")
                }
            } catch {
                hud.show(error.localizedDescription)
            }
        }
    }

    private struct QuickActionsView: View {
        let title: String
        let detail: String?
        let tools: [MacTool]
        let actions: [Action]
        let open: (MacTool) -> Void
        let close: () -> Void
        @State private var selected = 0
        @FocusState private var keyboardFocus: Bool

        private var count: Int { tools.count + actions.count }

        private func row(_ name: String, icon: String, key: String, index: Int,
                         perform: @escaping () -> Void) -> some View {
            Button(action: perform) {
                HStack(spacing: 10) {
                    Image(systemName: icon).frame(width: 18)
                    Text(name)
                    Spacer()
                    Text(key.uppercased()).font(.callout.monospaced()).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .background(index == selected ? Color.accentColor.opacity(0.15) : .clear,
                            in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { inside in if inside { selected = index } }
            .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                if let detail, !detail.isEmpty {
                    Text(String(detail.prefix(180)))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                Divider()
                VStack(spacing: 2) {
                    ForEach(Array(tools.enumerated()), id: \.element) { index, tool in
                        row(tool.title, icon: tool.icon, key: tool.rawValue, index: index) { open(tool) }
                    }
                    Divider().padding(.vertical, 3)
                    ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                        row(action.title, icon: action.icon, key: String(index + 1),
                            index: tools.count + index, perform: action.perform)
                    }
                }
            }
            .padding(14)
            .frame(width: 320)
            .focusable()
            .focused($keyboardFocus)
            .focusEffectDisabled()
            .onAppear { keyboardFocus = true }
            .onKeyPress(.upArrow) {
                selected = (selected + count - 1) % count
                return .handled
            }
            .onKeyPress(.downArrow) {
                selected = (selected + 1) % count
                return .handled
            }
            .onKeyPress(.return) {
                if selected < tools.count { open(tools[selected]) }
                else { actions[selected - tools.count].perform() }
                return .handled
            }
            .onExitCommand(perform: close)
        }
    }

    private static func saveTransparentPNGs(from input: Input) throws -> [URL] {
        let sources: [URL]
        var temporary: URL?
        defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }
        switch input {
        case .files(let urls):
            sources = urls.filter(isImage)
        case .image(let data):
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            temporary = directory
            let file = directory.appendingPathComponent("Clipboard image")
            try data.write(to: file)
            sources = [file]
        default:
            return []
        }

        var outputs: [URL] = []
        for source in sources {
            do {
                let data = try ImageTools.transparentPNG(source)
                let stem = source.deletingPathExtension().lastPathComponent
                let filename = FileNaming.safeComponent(stem + "-transparent.png") ?? "image-transparent.png"
                let output = FileNaming.uniqueURL(in: FileNaming.downloads, filename: filename)
                try data.write(to: output, options: .withoutOverwriting)
                outputs.append(output)
            } catch {
                guard !outputs.isEmpty else { throw error }
                throw ToolError.failed("Saved \(outputs.count) PNGs to Downloads. \(error.localizedDescription)")
            }
        }
        return outputs
    }
}
