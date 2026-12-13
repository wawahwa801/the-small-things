import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public enum ImageFormat: String {
    case jpeg, png

    var type: CFString { (self == .jpeg ? UTType.jpeg : UTType.png).identifier as CFString }
    public var fileExtension: String { self == .jpeg ? "jpg" : "png" }
}

public struct ResizeResult: Equatable {
    public var bytes: Int
    public var width: Int
    public var height: Int
    public var metTarget: Bool
}

public enum ImageTools {
    private static func thumbnail(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func encode(_ image: CGImage, as format: ImageFormat, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, format.type, 1, nil) else { return nil }
        // JPEG has no transparency, so flatten onto white rather than letting it turn black.
        let drawn = format == .jpeg ? flattened(image) ?? image : image
        CGImageDestinationAddImage(dest, drawn, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    private static func flattened(_ image: CGImage) -> CGImage? {
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        ctx?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx?.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx?.makeImage()
    }

    /// Writes the image under `maxBytes` if given, lowering JPEG quality first and then the dimensions.
    public static func resize(_ input: URL, to output: URL, format: ImageFormat, maxBytes: Int?, maxDimension: Int?) throws -> ResizeResult {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int
        else { throw ToolError.unreadable(input.lastPathComponent) }

        let original = max(width, height)
        var side = min(maxDimension ?? original, original)
        guard side > 0 else { throw ToolError.invalidInput("Enter a size above 0.") }

        var best: (data: Data, image: CGImage)?
        for _ in 0..<12 {
            guard let image = thumbnail(source, maxPixel: side) else { throw ToolError.unreadable(input.lastPathComponent) }
            let qualities: [Double] = format == .jpeg && maxBytes != nil ? [0.9, 0.75, 0.6, 0.45] : [0.9]
            for quality in qualities {
                guard let data = encode(image, as: format, quality: quality) else {
                    throw ToolError.failed("Couldn't encode the image.")
                }
                if best == nil || data.count < best!.data.count { best = (data, image) }
                if let maxBytes, data.count > maxBytes { continue }
                try data.write(to: output)
                return ResizeResult(bytes: data.count, width: image.width, height: image.height, metTarget: true)
            }
            guard side > 32 else { break }
            side = Int(Double(side) * 0.8)
        }
        guard let best else { throw ToolError.failed("Couldn't encode the image.") }
        try best.data.write(to: output)
        return ResizeResult(bytes: best.data.count, width: best.image.width, height: best.image.height, metTarget: false)
    }

    /// Crops a screenshot to a rectangle given in page (CSS pixel) coordinates.
    public static func crop(_ image: CGImage, x: Double, y: Double, width: Double, height: Double, viewportWidth: Double) -> CGImage? {
        guard viewportWidth > 0 else { return nil }
        let scale = Double(image.width) / viewportWidth
        let rect = CGRect(x: x * scale, y: y * scale, width: width * scale, height: height * scale)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !rect.isEmpty else { return nil }
        return image.cropping(to: rect.integral)
    }

    public static func loadImage(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ToolError.unreadable("the screenshot") }
        return image
    }

    /// Extracts all foreground subjects and retains the original canvas in the PNG.
    public static func transparentPNG(_ input: URL) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let image = thumbnail(source, maxPixel: max(width, height))
        else { throw ToolError.unreadable(input.lastPathComponent) }

        let handler = VNImageRequestHandler(cgImage: image)
        let request = VNGenerateForegroundInstanceMaskRequest()
        let masked: CIImage
        do {
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
                throw ToolError.invalidInput("No foreground subject was found in this image.")
            }
            let buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler,
                                                             croppedToInstancesExtent: false)
            masked = CIImage(cvPixelBuffer: buffer)
        } catch let error as ToolError {
            if let data = removeSolidBackground(image) { return data }
            throw error
        } catch {
            if let data = removeSolidBackground(image) { return data }
            throw ToolError.failed("macOS couldn't remove the background. Try another image.")
        }
        guard let rendered = CIContext().createCGImage(masked, from: masked.extent),
              let data = encode(rendered, as: .png, quality: 1)
        else { throw ToolError.failed("Couldn't save the transparent PNG.") }
        return data
    }

    /// Fallback for images with a uniform border, such as logos on a solid background.
    static func removeSolidBackground(_ image: CGImage) -> Data? {
        let width = image.width
        let height = image.height
        let count = width * height
        guard width > 2, height > 2, count <= 20_000_000,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = context.data else { return nil }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let rgba = data.bindMemory(to: UInt8.self, capacity: count * 4)
        let background = (Int(rgba[0]), Int(rgba[1]), Int(rgba[2]))

        func matches(_ pixel: Int) -> Bool {
            let index = pixel * 4
            return rgba[index + 3] == 255 && abs(Int(rgba[index]) - background.0) <= 24 &&
                abs(Int(rgba[index + 1]) - background.1) <= 24 && abs(Int(rgba[index + 2]) - background.2) <= 24
        }
        guard [0, width - 1, count - width, count - 1].allSatisfy(matches) else { return nil }
        var edge: [Int] = []
        for x in 0..<width { edge.append(x); edge.append(count - width + x) }
        for y in 1..<(height - 1) { edge.append(y * width); edge.append((y + 1) * width - 1) }
        guard edge.filter(matches).count * 10 >= edge.count * 9 else { return nil }

        var pending: [Int32] = []
        func clear(_ pixel: Int) {
            guard matches(pixel) else { return }
            let index = pixel * 4
            for channel in 0..<4 { rgba[index + channel] = 0 }
            pending.append(Int32(pixel))
        }
        edge.forEach(clear)
        var cursor = 0
        while cursor < pending.count {
            let pixel = Int(pending[cursor])
            cursor += 1
            let x = pixel % width
            if x > 0 { clear(pixel - 1) }
            if x < width - 1 { clear(pixel + 1) }
            if pixel >= width { clear(pixel - width) }
            if pixel < count - width { clear(pixel + width) }
        }
        guard pending.count < count, let result = context.makeImage() else { return nil }
        return encode(result, as: .png, quality: 1)
    }

    /// On-device text recognition, returned top to bottom.
    public static func recognizeText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let observations = request.results ?? []
        return observations
            .sorted { $0.boundingBox.minY > $1.boundingBox.minY }
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}
