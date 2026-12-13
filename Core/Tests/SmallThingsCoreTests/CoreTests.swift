import CoreGraphics
import CoreText
import PDFKit
import XCTest
@testable import SmallThingsCore

final class DateParserTests: XCTestCase {
    private let cal = Calendar.current

    private func parts(_ date: Date?) -> DateComponents {
        cal.dateComponents([.weekday, .hour, .minute], from: date ?? .distantPast)
    }

    func testBareHourMeansAfternoonAndTitleIsCleaned() {
        let r = DateParser.parse("Call Sam next Thursday at 3")
        XCTAssertEqual(r.title, "Call Sam")
        XCTAssertTrue(r.hasTime)
        XCTAssertEqual(parts(r.due).weekday, 5)
        XCTAssertEqual(parts(r.due).hour, 15)
    }

    func testExplicitMorningStaysMorning() {
        let r = DateParser.parse("Dentist on Friday at 9am")
        XCTAssertEqual(r.title, "Dentist")
        XCTAssertEqual(parts(r.due).weekday, 6)
        XCTAssertEqual(parts(r.due).hour, 9)
    }

    func testBareHourKeepsMinutes() {
        let r = DateParser.parse("Standup tomorrow at 2:30")
        XCTAssertEqual(parts(r.due).hour, 14)
        XCTAssertEqual(parts(r.due).minute, 30)
    }

    func testDayOnlyDefaultsToMorning() {
        let r = DateParser.parse("Physics lab due tomorrow")
        XCTAssertFalse(r.hasTime)
        XCTAssertEqual(parts(r.due).hour, 9)
        XCTAssertTrue(cal.isDate(r.due!, inSameDayAs: cal.date(byAdding: .day, value: 1, to: Date())!))
    }

    func testNoDateKeepsWholeTextAsTitle() {
        let r = DateParser.parse("buy more oat milk")
        XCTAssertEqual(r.title, "buy more oat milk")
        XCTAssertNil(r.due)
    }

    func testOnlyDateStillHasATitle() {
        let r = DateParser.parse("next Thursday at 3")
        XCTAssertEqual(r.title, "next Thursday at 3")
        XCTAssertNotNil(r.due)
    }
}

final class FileNamingTests: XCTestCase {
    func testLiteralTitleSurvivesTemplate() {
        let name = FileNaming.apply(template: "{title}_v{version}", values: ["name": "Ada"],
                                    originalFilename: "Notes_{name}_v.pdf")
        XCTAssertEqual(name, "Notes_{name}_v.pdf")
    }

    func testTemplate() {
        let name = FileNaming.apply(template: "{class}_{title}_{name}_v{version}",
                                    values: ["class": "Physics", "title": "Lab 3", "name": "Jonas", "version": "2"],
                                    originalFilename: "scan0001.pdf")
        XCTAssertEqual(name, "Physics_Lab_3_Jonas_v2.pdf")
    }

    func testEmptyValuesCollapse() {
        let name = FileNaming.apply(template: "{class}_{title}_{name}_v{version}",
                                    values: ["class": "Physics", "title": "Lab", "name": "", "version": ""],
                                    originalFilename: "a.docx")
        XCTAssertEqual(name, "Physics_Lab.docx")
    }

    func testBlankTitleFallsBackToOriginalName() {
        let name = FileNaming.apply(template: "{class}_{title}", values: ["class": "Bio"], originalFilename: "notes.txt")
        XCTAssertEqual(name, "Bio_notes.txt")
    }

    func testTraversalCannotEscape() {
        XCTAssertNil(FileNaming.safeComponent("../../etc/passwd"))
        XCTAssertNil(FileNaming.safeComponent(".."))
        XCTAssertNil(FileNaming.safeComponent(".hidden"))
        XCTAssertNil(FileNaming.safeComponent("   "))
        XCTAssertFalse(FileNaming.safeComponent("a/b")!.contains("/"))
    }

    func testUniqueURLDoesNotOverwrite() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(FileNaming.uniqueURL(in: dir, filename: "a.pdf").lastPathComponent, "a.pdf")
        try Data().write(to: dir.appendingPathComponent("a.pdf"))
        XCTAssertEqual(FileNaming.uniqueURL(in: dir, filename: "a.pdf").lastPathComponent, "a 2.pdf")
    }

    func testRealHomeIsNotAContainer() {
        XCTAssertFalse(FileNaming.realHome.path.contains("/Library/Containers/"))
    }
}

final class FileToolTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: dir)
    }

    /// A noisy image, which compresses poorly and so makes size targets meaningful.
    private func noisyImage(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        var generator = SystemRandomNumberGenerator()
        for y in stride(from: 0, to: height, by: 4) {
            for x in stride(from: 0, to: width, by: 4) {
                ctx.setFillColor(red: .random(in: 0...1, using: &generator), green: .random(in: 0...1, using: &generator),
                                 blue: .random(in: 0...1, using: &generator), alpha: 1)
                ctx.fill(CGRect(x: x, y: y, width: 4, height: 4))
            }
        }
        return ctx.makeImage()!
    }

    private func writePNG(_ image: CGImage, name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func makePDF(pages: Int, name: String, image: CGImage? = nil) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for _ in 0..<pages {
            ctx.beginPDFPage(nil)
            if let image { ctx.draw(image, in: box) }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    func testMergeKeepsAllPages() throws {
        let a = try makePDF(pages: 2, name: "a.pdf"), b = try makePDF(pages: 3, name: "b.pdf")
        let out = dir.appendingPathComponent("out.pdf")
        try PDFTools.merge([a, b], to: out)
        XCTAssertEqual(PDFDocument(url: out)?.pageCount, 5)
    }

    func testMergeNeedsTwoFiles() throws {
        let a = try makePDF(pages: 1, name: "a.pdf")
        XCTAssertThrowsError(try PDFTools.merge([a], to: dir.appendingPathComponent("o.pdf")))
    }

    func testPageSpecs() throws {
        XCTAssertEqual(try PDFTools.parsePages("1-3, 5", pageCount: 5), [0, 1, 2, 4])
        XCTAssertEqual(try PDFTools.parsePages("3-1", pageCount: 3), [2, 1, 0])
        XCTAssertThrowsError(try PDFTools.parsePages("9", pageCount: 3))
        XCTAssertThrowsError(try PDFTools.parsePages("0", pageCount: 3))
        XCTAssertThrowsError(try PDFTools.parsePages("abc", pageCount: 3))
        XCTAssertThrowsError(try PDFTools.parsePages("1-2-3", pageCount: 3))
        XCTAssertThrowsError(try PDFTools.parsePages("", pageCount: 3))
    }

    func testExtract() throws {
        let a = try makePDF(pages: 5, name: "a.pdf")
        let out = dir.appendingPathComponent("out.pdf")
        try PDFTools.extract(a, pages: "2, 4-5", to: out)
        XCTAssertEqual(PDFDocument(url: out)?.pageCount, 3)
    }

    func testCompressShrinksImagePDF() throws {
        let input = try makePDF(pages: 1, name: "big.pdf", image: noisyImage(width: 2400, height: 3200))
        let out = dir.appendingPathComponent("small.pdf")
        let shrank = try PDFTools.compress(input, to: out)
        XCTAssertTrue(shrank)
        XCTAssertLessThan(try PDFTools.fileSize(out), try PDFTools.fileSize(input))
        XCTAssertEqual(PDFDocument(url: out)?.pageCount, 1)
    }

    func testResizeMeetsByteTarget() throws {
        let input = try writePNG(noisyImage(width: 2000, height: 1500), name: "in.png")
        let out = dir.appendingPathComponent("out.jpg")
        let target = 200_000
        let result = try ImageTools.resize(input, to: out, format: .jpeg, maxBytes: target, maxDimension: nil)
        XCTAssertTrue(result.metTarget)
        XCTAssertLessThanOrEqual(try PDFTools.fileSize(out), target)
        XCTAssertEqual(result.bytes, try PDFTools.fileSize(out))
    }

    func testResizeMaxDimensionNeverUpscales() throws {
        let input = try writePNG(noisyImage(width: 400, height: 200), name: "in.png")
        let smaller = try ImageTools.resize(input, to: dir.appendingPathComponent("a.png"), format: .png, maxBytes: nil, maxDimension: 100)
        XCTAssertEqual(smaller.width, 100)
        XCTAssertEqual(smaller.height, 50)
        let same = try ImageTools.resize(input, to: dir.appendingPathComponent("b.png"), format: .png, maxBytes: nil, maxDimension: 5000)
        XCTAssertEqual(same.width, 400)
    }

    func testCropScalesFromCSSPixels() {
        let image = noisyImage(width: 2000, height: 1000)
        let crop = ImageTools.crop(image, x: 100, y: 50, width: 200, height: 100, viewportWidth: 1000)
        XCTAssertEqual(crop?.width, 400)
        XCTAssertEqual(crop?.height, 200)
        XCTAssertNil(ImageTools.crop(image, x: 5000, y: 0, width: 10, height: 10, viewportWidth: 1000))
    }

    func testTransparentPNGPreservesCanvasAndForeground() throws {
        let side = 192
        let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.setFillColor(red: 0.8, green: 0, blue: 0, alpha: 1)
        context.fillEllipse(in: CGRect(x: 40, y: 40, width: 112, height: 112))
        let source = try writePNG(XCTUnwrap(context.makeImage()), name: "solid-background.png")
        let data = try ImageTools.transparentPNG(source)
        let output = dir.appendingPathComponent("transparent.png")
        try data.write(to: output)
        let image = try ImageTools.loadImage(output)
        XCTAssertEqual(image.width, side)
        XCTAssertEqual(image.height, side)
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let rgba = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(rgba[3], 0)
        XCTAssertEqual(rgba[(side * (side / 2) + side / 2) * 4 + 3], 255)
    }

    func testOCRReadsRenderedTextTopToBottom() throws {
        let ctx = CGContext(data: nil, width: 1200, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 400))
        let font = CTFontCreateWithName("Helvetica" as CFString, 64, nil)
        for (text, y) in [("Hello small things", 260.0), ("Second line here", 90.0)] {
            let attr = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
            ])
            ctx.textPosition = CGPoint(x: 40, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
        }
        let text = try ImageTools.recognizeText(in: ctx.makeImage()!)
        XCTAssertEqual(text, "Hello small things\nSecond line here")
    }
}
