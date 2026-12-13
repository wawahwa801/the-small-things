import SwiftUI
import JavaScriptCore
import SmallThingsCore

enum MacTool: String, CaseIterable {
    case reminder = "r", table = "t", citation = "c", ocr = "o", profile = "f"
    case name = "n", pdf = "p", image = "i", apps = "d", settings = "s"

    var title: String {
        switch self {
        case .reminder: return "Make Reminder"
        case .table: return "Paste as Table"
        case .citation: return "Copy as Citation"
        case .ocr: return "Copy Text from Screen"
        case .profile: return "Fill from Profile"
        case .name: return "Name a File"
        case .pdf: return "PDF Tools"
        case .image: return "Image Tools"
        case .apps: return "Default Apps"
        case .settings: return "Settings"
        }
    }
}

extension MacTool {
    var icon: String {
        switch self {
        case .reminder: return "bell"
        case .table: return "tablecells"
        case .citation: return "quote.bubble"
        case .ocr: return "text.viewfinder"
        case .profile: return "person.crop.rectangle"
        case .name: return "pencil"
        case .pdf: return "doc.on.doc"
        case .image: return "photo"
        case .apps: return "square.grid.2x2"
        case .settings: return "gearshape"
        }
    }
}

struct ReminderEditor: View {
    @State private var title: String
    @State private var scheduled: Bool
    @State private var due: Date
    @State private var error = ""
    @State private var busy = false
    let service: ReminderService
    let done: (String) -> Void

    init(text: String, service: ReminderService, done: @escaping (String) -> Void) {
        let draft = DateParser.parse(text)
        _title = State(initialValue: draft.title)
        _scheduled = State(initialValue: draft.due != nil)
        _due = State(initialValue: draft.due ?? Date().addingTimeInterval(3600))
        self.service = service
        self.done = done
    }

    var body: some View {
        Form {
            TextField("Reminder", text: $title, axis: .vertical).lineLimit(1...4)
            Toggle("Set alert", isOn: $scheduled)
            if scheduled { DatePicker("Due", selection: $due) }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            Button("Add Reminder") {
                busy = true
                Task { @MainActor in
                    defer { busy = false }
                    do {
                        try await service.add(title: title, due: scheduled ? due : nil)
                        done("Added to Reminders")
                    } catch { self.error = error.localizedDescription }
                }
            }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.disabled(busy).padding().frame(width: 430)
    }
}

struct TableEditor: View {
    @State var text: String
    let copy: (String) -> Void
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading) {
            Text("Edit the rows, then paste the result into a spreadsheet.")
            TextEditor(text: $text).font(.body.monospaced()).frame(height: 200)
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            Button("Copy as Table") {
                guard let url = Bundle.main.url(forResource: "table", withExtension: "js"),
                      let script = try? String(contentsOf: url, encoding: .utf8), let js = JSContext() else {
                    error = "The table formatter could not be loaded."
                    return
                }
                js.evaluateScript(script)
                let formatter = js.evaluateScript("(text => SmallThingsTable.toTSV(SmallThingsTable.parseTable(text).rows))")
                guard let result = formatter?.call(withArguments: [text]), result.isString,
                      let output = result.toString(), !output.isEmpty else {
                    error = "Couldn’t read rows from this text."
                    return
                }
                copy(output)
            }
        }.padding().frame(width: 480)
    }
}

enum ScreenText {
    static func image(in rect: CGRect) throws -> Data {
        let area = rect.integral
        guard !area.isEmpty, !area.isInfinite, !area.isNull, area.width <= 16384, area.height <= 16384,
              abs(area.minX) < 100000, abs(area.minY) < 100000 else {
            throw ToolError.invalidInput("This image cannot be captured.")
        }
        let region = [area.minX, area.minY, area.width, area.height].map { String(Int($0)) }.joined(separator: ",")
        guard let data = try screenshot(["-R" + region]) else { throw ToolError.failed("Couldn’t capture this image.") }
        return data
    }

    static func capture() throws -> String? {
        guard let data = try screenshot(["-i", "-s"]) else { return nil }
        guard let image = NSBitmapImageRep(data: data)?.cgImage else { throw ToolError.unreadable("the screenshot") }
        return try ImageTools.recognizeText(in: image)
    }

    private static func screenshot(_ options: [String]) throws -> Data? {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw ToolError.failed("Allow Screen Recording in System Settings, then reopen The Small Things.")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = options + ["-x", "-t", "png", url.path]
        try process.run()
        process.waitUntilExit()
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }
}
