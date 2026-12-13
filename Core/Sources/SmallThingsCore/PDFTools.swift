import Foundation
import PDFKit

public enum ToolError: LocalizedError, Equatable {
    case unreadable(String)
    case invalidInput(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let what): return "Couldn't read \(what)."
        case .invalidInput(let why): return why
        case .failed(let why): return why
        }
    }
}

public enum PDFTools {
    private static func open(_ url: URL) throws -> PDFDocument {
        guard let doc = PDFDocument(url: url) else { throw ToolError.unreadable(url.lastPathComponent) }
        if doc.isLocked { throw ToolError.invalidInput("\(url.lastPathComponent) is password-protected.") }
        return doc
    }

    public static func merge(_ inputs: [URL], to output: URL) throws {
        guard inputs.count >= 2 else { throw ToolError.invalidInput("Add at least two PDFs to merge.") }
        let merged = PDFDocument()
        for input in inputs {
            let doc = try open(input)
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i)?.copy() as? PDFPage else {
                    throw ToolError.failed("Couldn't copy page \(i + 1) of \(input.lastPathComponent).")
                }
                merged.insert(page, at: merged.pageCount)
            }
        }
        guard merged.write(to: output) else { throw ToolError.failed("Couldn't write the merged PDF.") }
    }

    /// Parses "1-3, 5" into zero-based page indexes, in the order written.
    public static func parsePages(_ spec: String, pageCount: Int) throws -> [Int] {
        var result: [Int] = []
        for part in spec.split(separator: ",") {
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard bounds.count <= 2, let start = Int(bounds[0]), let end = Int(bounds.last ?? "") else {
                throw ToolError.invalidInput("Use page numbers like 1-3, 5.")
            }
            guard start >= 1, end >= 1, start <= pageCount, end <= pageCount else {
                throw ToolError.invalidInput("This PDF has \(pageCount) page\(pageCount == 1 ? "" : "s").")
            }
            result += start <= end ? Array(start...end) : Array((end...start).reversed())
        }
        guard !result.isEmpty else { throw ToolError.invalidInput("Enter the pages to keep, like 1-3, 5.") }
        return result.map { $0 - 1 }
    }

    public static func extract(_ input: URL, pages spec: String, to output: URL) throws {
        let doc = try open(input)
        let result = PDFDocument()
        for index in try parsePages(spec, pageCount: doc.pageCount) {
            guard let page = doc.page(at: index)?.copy() as? PDFPage else {
                throw ToolError.failed("Couldn't copy page \(index + 1).")
            }
            result.insert(page, at: result.pageCount)
        }
        guard result.write(to: output) else { throw ToolError.failed("Couldn't write the new PDF.") }
    }

    /// Re-saves with screen-resolution JPEG images. Text stays selectable.
    /// Returns false when that wouldn't shrink the file, in which case the original is copied as is.
    @discardableResult
    public static func compress(_ input: URL, to output: URL) throws -> Bool {
        let doc = try open(input)
        let options: [PDFDocumentWriteOption: Any] = [
            .saveImagesAsJPEGOption: true,
            .optimizeImagesForScreenOption: true,
        ]
        guard doc.write(to: output, withOptions: options) else {
            throw ToolError.failed("Couldn't write the compressed PDF.")
        }
        let before = try fileSize(input)
        let after = try fileSize(output)
        if after >= before {
            try FileManager.default.removeItem(at: output)
            try FileManager.default.copyItem(at: input, to: output)
            return false
        }
        return true
    }

    public static func fileSize(_ url: URL) throws -> Int {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        return values.fileSize ?? 0
    }
}
