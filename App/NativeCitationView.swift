import JavaScriptCore
import SwiftUI

struct NativeCitation {
    let text: String
    let html: String

    static func webLink(_ text: String) -> URL? {
        let candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.contains(where: \.isWhitespace), let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil
        else { return nil }
        return url
    }
}

struct NativeCitationView: View {
    @State private var url: String
    @State private var style = "apa"
    @State private var title = ""
    @State private var site = ""
    @State private var author = ""
    @State private var date = ""
    @State private var publisher = ""
    @State private var organization = false
    @State private var citation: NativeCitation?
    @State private var error = ""
    @FocusState private var field: Field?

    private enum Field { case url, title }
    private let copy: (NativeCitation) -> Void
    private let onCancel: () -> Void

    init(link: URL?, copy: @escaping (NativeCitation) -> Void, onCancel: @escaping () -> Void) {
        _url = State(initialValue: link?.absoluteString ?? "")
        self.copy = copy
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                TextField("Web link", text: $url, prompt: Text("https://example.com/page"))
                    .focused($field, equals: .url)
                Picker("Style", selection: $style) {
                    Text("APA 7").tag("apa")
                    Text("MLA 9").tag("mla")
                }
                TextField("Page title", text: $title).focused($field, equals: .title)
                TextField("Website", text: $site)
                TextField("Author", text: $author, prompt: Text("Last, First"))
                    .help("Separate multiple authors with a semicolon.")
                Toggle("Author is an organization", isOn: $organization)
                TextField("Publication date", text: $date, prompt: Text("YYYY-MM-DD"))
                if style == "mla" { TextField("Publisher", text: $publisher) }
            }
            .formStyle(.columns)

            ScrollView {
                Text(citation?.text ?? (error.isEmpty ? "Enter a link and title to preview the citation." : error))
                    .foregroundStyle(citation == nil ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 58)
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))

            HStack {
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Copy Citation") { if let citation { copy(citation) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(citation == nil)
            }
        }
        .padding(16)
        .frame(width: 430)
        .onAppear { field = url.isEmpty ? .url : .title }
        .onChange(of: values, initial: true) { _, fields in update(fields) }
    }

    private var values: [String: String] {
        ["url": url, "style": style, "title": title, "site": site, "author": author, "date": date,
         "publisher": publisher, "organization": organization ? "yes" : ""]
    }

    private func update(_ fields: [String: String]) {
        citation = nil
        error = ""
        guard !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard let link = NativeCitation.webLink(url) else {
            error = "Enter a complete web link beginning with https:// or http://."
            return
        }
        guard let formatter = Self.formatter, let context = formatter.context else {
            error = "The citation formatter could not be loaded."
            return
        }
        context.exception = nil
        let result = formatter.call(withArguments: [fields, link.absoluteString])
        if let exception = context.exception {
            error = exception.forProperty("message")?.toString() ?? "Check the source details."
            context.exception = nil
        } else if let text = result?.forProperty("text")?.toString(),
                  let html = result?.forProperty("html")?.toString() {
            citation = NativeCitation(text: text, html: html)
        }
    }

    private static let formatter: JSValue? = {
        guard let script = Bundle.main.url(forResource: "citation", withExtension: "js"),
              let source = try? String(contentsOf: script, encoding: .utf8),
              let context = JSContext() else { return nil }
        context.evaluateScript(source)
        return context.evaluateScript("SmallThingsCitation.format")
    }()
}
