import AppKit
import SafariServices
import SmallThingsCore

/// Does the work a web extension can't: OCR, date parsing, clipboard, PDF and image processing.
/// Anything needing Reminders or folders outside Downloads is passed to the companion app.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]

        var reply: [String: Any]
        do {
            reply = try handle(message)
            reply["ok"] = true
        } catch {
            reply = ["ok": false, "error": error.localizedDescription]
        }

        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: reply]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }

    private func handle(_ m: [String: Any]) throws -> [String: Any] {
        switch m["op"] as? String {
        case "ping":
            return [:]

        case "clipboard.write":
            copy(try string(m, "text"), html: m["html"] as? String)
            return [:]

        case "clipboard.read":
            return ["text": NSPasteboard.general.string(forType: .string) ?? ""]

        case "date.parse":
            let parsed = DateParser.parse(try string(m, "text"))
            var out: [String: Any] = ["title": parsed.title, "hasTime": parsed.hasTime]
            if let due = parsed.due { out["due"] = ISO8601DateFormatter().string(from: due) }
            return out

        case "reminder.create":
            var query = ["title": try string(m, "title")]
            if let due = m["due"] as? String { query["due"] = due }
            try openApp("reminder", query)
            return [:]

        case "upload.start":
            purgeOldUploads()
            let id = UUID().uuidString
            try Data().write(to: uploadURL(id))
            return ["id": id]

        case "upload.append":
            guard let data = Data(base64Encoded: try string(m, "b64")) else {
                throw ToolError.invalidInput("A file chunk was corrupted.")
            }
            let handle = try FileHandle(forWritingTo: try upload(m, "id"))
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            return [:]

        case "ocr.region":
            let shot = try upload(m, "id")
            defer { try? FileManager.default.removeItem(at: shot) }
            let image = try ImageTools.loadImage(shot)
            guard let crop = ImageTools.crop(image, x: try number(m, "x"), y: try number(m, "y"),
                                             width: try number(m, "width"), height: try number(m, "height"),
                                             viewportWidth: try number(m, "viewportWidth"))
            else { throw ToolError.invalidInput("That area is outside the page.") }
            let text = try ImageTools.recognizeText(in: crop)
            if !text.isEmpty { copy(text) }
            return ["text": text]

        case "pdf.merge":
            let inputs = try (m["ids"] as? [String] ?? []).map(uploadURL)
            defer { remove(inputs) }
            return try produce(m, fallback: "merged.pdf") { try PDFTools.merge(inputs, to: $0); return [:] }

        case "pdf.extract":
            let input = try upload(m, "id")
            defer { remove([input]) }
            let pages = try string(m, "pages")
            return try produce(m, fallback: "pages.pdf") { try PDFTools.extract(input, pages: pages, to: $0); return [:] }

        case "pdf.compress":
            let input = try upload(m, "id")
            defer { remove([input]) }
            let before = try PDFTools.fileSize(input)
            return try produce(m, fallback: "compressed.pdf") {
                let shrank = try PDFTools.compress(input, to: $0)
                return ["shrank": shrank, "before": before, "after": try PDFTools.fileSize($0)]
            }

        case "image.resize":
            let input = try upload(m, "id")
            defer { remove([input]) }
            let format = ImageFormat(rawValue: m["format"] as? String ?? "") ?? .jpeg
            let maxBytes = (m["maxBytes"] as? NSNumber)?.intValue
            let maxDimension = (m["maxDimension"] as? NSNumber)?.intValue
            return try produce(m, fallback: "image.\(format.fileExtension)") {
                let r = try ImageTools.resize(input, to: $0, format: format, maxBytes: maxBytes, maxDimension: maxDimension)
                return ["bytes": r.bytes, "width": r.width, "height": r.height, "metTarget": r.metTarget]
            }

        case "image.transparent":
            let input = try upload(m, "id")
            defer { remove([input]) }
            return try produce(m, fallback: "image-transparent.png") {
                try ImageTools.transparentPNG(input).write(to: $0, options: .withoutOverwriting)
                return [:]
            }

        case "file.save":
            let input = try upload(m, "id")
            defer { remove([input]) }
            return try produce(m, fallback: "file") { try FileManager.default.copyItem(at: input, to: $0); return [:] }

        case "file.reveal":
            try openApp("reveal", ["file": try string(m, "file")])
            return [:]

        case "app.open":
            try openApp("settings", [:])
            return [:]

        default:
            throw ToolError.invalidInput("Unknown request.")
        }
    }

    /// Writes a tool's output to Downloads, then asks the app to file it if a class was chosen.
    private func produce(_ m: [String: Any], fallback: String, _ work: (URL) throws -> [String: Any]) throws -> [String: Any] {
        let name = FileNaming.safeComponent(m["outName"] as? String ?? "") ?? fallback
        let manager = FileManager.default
        let staging = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        let prepared = staging.appendingPathComponent(name)
        var result = try work(prepared)
        let output = FileNaming.uniqueURL(in: FileNaming.downloads, filename: name)
        try manager.moveItem(at: prepared, to: output)
        result["file"] = output.lastPathComponent
        if let folder = m["classFolder"] as? String, !folder.isEmpty {
            do {
                try openApp("move", ["file": output.lastPathComponent, "class": folder])
                result["moveRequested"] = true
            } catch {
                result["moveError"] = error.localizedDescription
            }
        }
        return result
    }

    private func openApp(_ action: String, _ query: [String: String]) throws {
        let token = Bundle.main.object(forInfoDictionaryKey: "SmallThingsToken") as? String ?? ""
        var parts = URLComponents()
        parts.scheme = "thesmallthings"
        parts.host = action
        parts.queryItems = (query.merging(["token": token]) { a, _ in a }).map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts.url, NSWorkspace.shared.open(url) else {
            throw ToolError.failed("Couldn't reach The Small Things app. Open it once from the build folder.")
        }
    }

    private func copy(_ text: String, html: String? = nil) {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let html { item.setString(html, forType: .html) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }

    private func string(_ m: [String: Any], _ key: String) throws -> String {
        guard let value = m[key] as? String else { throw ToolError.invalidInput("Missing \(key).") }
        return value
    }

    private func number(_ m: [String: Any], _ key: String) throws -> Double {
        guard let value = m[key] as? NSNumber else { throw ToolError.invalidInput("Missing \(key).") }
        return value.doubleValue
    }

    private func upload(_ m: [String: Any], _ key: String) throws -> URL {
        try uploadURL(try string(m, key))
    }

    private func uploadURL(_ id: String) throws -> URL {
        // Only IDs we minted are valid, so a message can't point at any other path.
        guard let uuid = UUID(uuidString: id) else { throw ToolError.invalidInput("Bad upload ID.") }
        return uploadsDirectory().appendingPathComponent(uuid.uuidString)
    }

    private func uploadsDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uploads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func remove(_ urls: [URL]) {
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    /// Clears uploads abandoned by a closed tab.
    private func purgeOldUploads() {
        let dir = uploadsDirectory()
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified.timeIntervalSinceNow < -3600 { try? FileManager.default.removeItem(at: file) }
        }
    }
}
