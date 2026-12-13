import SwiftUI
import SmallThingsCore
import UniformTypeIdentifiers

struct FileEditor: View {
    let tool: MacTool
    @State var files: [URL]
    @State var image: Data?
    @AppStorage("namingPattern") private var pattern = "{class}_{title}_{name}_v{version}"
    @AppStorage("authorName") private var author = ""
    @State private var folder = ""
    @State private var title = ""
    @State private var version = ""
    @State private var pages = ""
    @State private var side = "1600"
    @State private var kb = ""
    @State private var format = ImageFormat.jpeg
    @State private var busy = false
    @State private var message = ""
    @State private var output: URL?

    private var filename: String {
        FileNaming.apply(template: pattern, values: ["class": folder, "title": title, "name": author, "version": version],
                         originalFilename: files.first?.lastPathComponent ?? "file")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(tool == .pdf ? "Choose PDFs…" : "Choose File…") {
                let picker = NSOpenPanel()
                picker.allowsMultipleSelection = tool == .pdf
                if tool == .pdf { picker.allowedContentTypes = [.pdf] }
                if tool == .image { picker.allowedContentTypes = [.image] }
                if picker.runModal() == .OK {
                    files = picker.urls
                    image = nil
                    message = ""
                    output = nil
                }
            }
            if tool == .pdf {
                ScrollView {
                    VStack {
                        ForEach(files.indices, id: \.self) { i in
                            HStack {
                                Text(files[i].lastPathComponent).lineLimit(1)
                                Spacer()
                                Button("Move up") { files.swapAt(i, i - 1) }.disabled(i == 0)
                                Button("Remove") { files.remove(at: i) }
                            }
                        }
                    }
                }.frame(height: 120)
            } else {
                Text(files.first?.lastPathComponent ?? (image != nil && tool == .image ? "Clipboard image" : "No file chosen"))
                    .lineLimit(1).truncationMode(.middle)
            }
            controls.disabled(files.isEmpty && !(tool == .image && image != nil))
            if !message.isEmpty { Text(message).fixedSize(horizontal: false, vertical: true) }
            if let output {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
            }
            if busy { ProgressView().controlSize(.small) }
        }.disabled(busy).padding().frame(width: 480)
    }

    @ViewBuilder private var controls: some View {
        if tool == .name {
            Form {
                TextField("Pattern", text: $pattern)
                Text("{class}  {title}  {name}  {version}").foregroundStyle(.secondary)
                TextField("Your name", text: $author)
                TextField("Class folder", text: $folder)
                TextField("Title", text: $title)
                TextField("Version", text: $version)
                Text(filename).lineLimit(2)
                Button("Save Copy") {
                    let root = Settings.classRoot
                    let name = filename
                    let category = folder.trimmingCharacters(in: .whitespaces)
                    save(name, category: category, root: root) { files, out in
                        try FileManager.default.copyItem(at: files[0], to: out)
                        return ""
                    }
                }
            }
        } else if tool == .pdf {
            HStack {
                Button("Merge in Order") {
                    save("merged.pdf") { try PDFTools.merge($0, to: $1); return "" }
                }.disabled(files.count < 2)
                Button("Compress First PDF") {
                    save(stem + "-compressed.pdf") {
                        try PDFTools.compress($0[0], to: $1) ? "" : "Already optimized. Saved an unchanged copy."
                    }
                }
            }
            HStack {
                TextField("Pages, e.g. 1-3, 5", text: $pages)
                Button("Extract from First PDF") {
                    let spec = pages
                    save(stem + "-pages.pdf") { try PDFTools.extract($0[0], pages: spec, to: $1); return "" }
                }.disabled(pages.isEmpty)
            }
        } else {
            Form {
                Picker("Format", selection: $format) {
                    Text("JPEG").tag(ImageFormat.jpeg)
                    Text("PNG").tag(ImageFormat.png)
                }
                TextField("Max side (pixels)", text: $side)
                TextField("Target KB (optional)", text: $kb)
            }
            HStack {
                Button("Resize") {
                    let limit = Int(side)
                    let size = Int(kb)
                    let type = format
                    guard (side.isEmpty || (limit ?? 0) > 0), (kb.isEmpty || (1...Int.max/1024).contains(size ?? 0)),
                          limit != nil || size != nil else {
                        message = "Enter a positive whole number for pixels or KB."
                        return
                    }
                    save(stem + "-small." + type.fileExtension) { files, out in
                        let result = try ImageTools.resize(files[0], to: out, format: type,
                                                           maxBytes: size.map { $0 * 1024 }, maxDimension: limit)
                        return result.metTarget ? "" : "Couldn’t meet the size target."
                    }
                }
                Button("Remove Background") {
                    save(stem + "-transparent.png") { try ImageTools.transparentPNG($0[0]).write(to: $1); return "" }
                }
            }
        }
    }

    private var stem: String { files.first?.deletingPathExtension().lastPathComponent ?? "Clipboard" }

    private func save(_ name: String, category: String = "", root: URL? = nil,
                      work: @escaping ([URL], URL) throws -> String) {
        let inputs = files
        let data = image
        busy = true
        message = ""
        output = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let (url, note) = try await Task.detached { () throws -> (URL, String) in
                    let manager = FileManager.default
                    var destination = FileNaming.downloads
                    if !category.isEmpty {
                        guard let root, let folder = FileNaming.safeComponent(category) else {
                            throw ToolError.invalidInput("Choose a class root in Settings and enter a valid class.")
                        }
                        destination = root.appendingPathComponent(folder, isDirectory: true)
                        try manager.createDirectory(at: destination, withIntermediateDirectories: true)
                    }
                    guard let safe = FileNaming.safeComponent(name) else { throw ToolError.invalidInput("Invalid filename.") }
                    let tmp = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try manager.createDirectory(at: tmp, withIntermediateDirectories: false)
                    defer { try? manager.removeItem(at: tmp) }
                    var sources = inputs
                    if sources.isEmpty, let data {
                        let source = tmp.appendingPathComponent("input")
                        try data.write(to: source)
                        sources = [source]
                    }
                    guard !sources.isEmpty else { throw ToolError.invalidInput("Select a file first.") }
                    for source in sources {
                        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                            throw ToolError.invalidInput("Choose a regular file.")
                        }
                    }
                    let staged = tmp.appendingPathComponent("result-" + safe)
                    let note = try work(sources, staged)
                    let output = FileNaming.uniqueURL(in: destination, filename: safe)
                    try manager.moveItem(at: staged, to: output)
                    return (output, note)
                }.value
                output = url
                message = "Saved \(url.lastPathComponent). \(note)"
            } catch { message = error.localizedDescription }
        }
    }
}
