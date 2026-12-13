import Foundation

public enum FileNaming {
    /// Makes a single safe path component. Returns nil when nothing usable is left.
    public static func safeComponent(_ raw: String) -> String? {
        let cleaned = raw
            .replacingOccurrences(of: #"[/\\:\x00-\x1F]"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != ".", cleaned != "..", !cleaned.hasPrefix(".") else { return nil }
        return cleaned
    }

    /// Fills a template like "{class}_{title}_{name}_v{version}". Empty values collapse their separators.
    public static func apply(template: String, values: [String: String], originalFilename: String) -> String {
        let original = originalFilename as NSString
        let ext = original.pathExtension
        var result = template
        var all = values
        if (all["title"] ?? "").isEmpty { all["title"] = original.deletingPathExtension }
        if (all["version"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result = result.replacingOccurrences(of: "_v{version}", with: "")
        }
        // Substitute once so braces in a filename are treated as literal text.
        result = result.replacing(#/\{([a-zA-Z]+)\}/#) { match in
            (all[String(match.1)] ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: "_")
        }
        result = result.replacingOccurrences(of: #"_{2,}"#, with: "_", options: .regularExpression)
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "_- "))
        let base = safeComponent(result) ?? "file"
        return ext.isEmpty ? base : "\(base).\(ext)"
    }

    /// The URL to write to, adding " 2", " 3"... rather than overwriting an existing file.
    public static func uniqueURL(in directory: URL, filename: String, fileManager: FileManager = .default) -> URL {
        let candidate = directory.appendingPathComponent(filename)
        guard fileManager.fileExists(atPath: candidate.path) else { return candidate }
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            let url = directory.appendingPathComponent(name)
            if !fileManager.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    /// The real home folder. Inside a sandbox, the usual APIs return the container instead.
    public static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    public static var downloads: URL { realHome.appendingPathComponent("Downloads", isDirectory: true) }
}
