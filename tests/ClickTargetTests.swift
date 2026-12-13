// Compile with App/ClickTarget.swift only. Fixtures replace AX calls in this
// executable so the tests can run without reading another app's contents.
import AppKit

private let hit = AXUIElementCreateApplication(1001)
private let parent = AXUIElementCreateApplication(1002)
private let child = AXUIElementCreateApplication(1003)
private var attributes: [CFHashCode: [String: CFTypeRef]] = [:]
private var isFinder = false

func AXUIElementCopyElementAtPosition(_ system: AXUIElement, _ x: Float, _ y: Float,
                                     _ result: UnsafeMutablePointer<AXUIElement?>) -> AXError {
    result.pointee = hit
    return .success
}

func AXUIElementGetPid(_ item: AXUIElement, _ pid: UnsafeMutablePointer<pid_t>) -> AXError {
    if isFinder {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            fatalError("Run Finder to test the Finder-specific branch")
        }
        pid.pointee = finder.processIdentifier
    } else {
        pid.pointee = 1
    }
    return .success
}

func AXUIElementCopyAttributeValue(_ item: AXUIElement, _ key: CFString,
                                   _ value: UnsafeMutablePointer<CFTypeRef?>) -> AXError {
    value.pointee = attributes[CFHash(item)]?[key as String]
    return value.pointee == nil ? .attributeUnsupported : .success
}

func AXUIElementCopyParameterizedAttributeValue(_ item: AXUIElement, _ key: CFString, _ parameter: CFTypeRef,
                                                _ value: UnsafeMutablePointer<CFTypeRef?>) -> AXError {
    AXUIElementCopyAttributeValue(item, key, value)
}

@main struct ClickTargetTests {
    static func main() {
        let point = CGPoint(x: 50, y: 50)
        var origin = CGPoint(x: 10, y: 10)
        var size = CGSize(width: 80, height: 80)
        var rect = CGRect(origin: origin, size: size)
        let frame = AXValueCreate(.cgRect, &rect)!
        let file = URL(fileURLWithPath: "/tmp/Report.pdf", isDirectory: false)
        precondition(ClickTarget.at(point) == nil)
        attributes[CFHash(hit)] = ["AXURL": file as NSURL]
        guard case .file(let url) = ClickTarget.at(point), url == file else { fatalError("file") }
        attributes[CFHash(hit)] = ["AXRole": "AXImage" as NSString,
            "AXPosition": AXValueCreate(.cgPoint, &origin)!, "AXSize": AXValueCreate(.cgSize, &size)!]
        guard case .image(let image) = ClickTarget.at(point), image == rect else { fatalError("image") }
        attributes[CFHash(hit)] = ["AXParent": parent]
        attributes[CFHash(parent)] = ["AXSelectedText": "sample" as NSString,
            "AXSelectedTextRange": frame, "AXBoundsForRange": frame]
        guard case .selection("sample") = ClickTarget.at(point) else { fatalError("selection") }
        precondition(ClickTarget.at(.zero) == nil)
        attributes[CFHash(parent)] = ["AXSelectedTextMarkerRange": frame,
            "AXBoundsForTextMarkerRange": frame, "AXStringForTextMarkerRange": "web text" as NSString]
        guard case .selection("web text") = ClickTarget.at(point) else { fatalError("web selection") }
        attributes[CFHash(hit)] = ["AXSubrole": "AXSecureTextField" as NSString]
        precondition(ClickTarget.at(point) == nil)
        let destination = "https://example.org/article"
        attributes[CFHash(hit)] = ["AXRole": "AXLink" as NSString, "AXURL": destination as NSString]
        guard case .selection(let link) = ClickTarget.at(point), link == destination else { fatalError("link") }
        attributes[CFHash(hit)] = ["AXRole": "AXWebArea" as NSString, "AXURL": destination as NSString]
        precondition(ClickTarget.at(point) == nil)
        attributes[CFHash(parent)] = ["AXRole": "AXLink" as NSString, "AXURL": destination as NSString]
        attributes[CFHash(hit)] = ["AXRole": "AXImage" as NSString, "AXFrame": frame, "AXParent": parent]
        guard case .image = ClickTarget.at(point) else { fatalError("linked image") }
        isFinder = true
        attributes[CFHash(hit)] = ["AXRole": "AXRow" as NSString, "AXChildren": [child] as NSArray]
        attributes[CFHash(child)] = ["AXFilename": file.path as NSString]
        guard case .file(let row) = ClickTarget.at(point), row == file else { fatalError("Finder row") }
        print("11 click target checks passed")
    }
}
