#if os(macOS)
import ApplicationServices
import Foundation

public enum Accessibility {
    public static var isTrusted: Bool { AXIsProcessTrusted() }

    @discardableResult
    public static func requestTrust() -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}

struct AXNode {
    let element: AXUIElement

    static func application(_ pid: pid_t) -> AXNode {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 1.0)
        return AXNode(element: element)
    }

    func wakeWebContent() {
        AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    func string(_ attribute: String) -> String {
        value(attribute) as? String ?? ""
    }

    var role: String { string(kAXRoleAttribute) }
    var subrole: String { string(kAXSubroleAttribute) }
    var title: String { string(kAXTitleAttribute) }
    var label: String { string(kAXDescriptionAttribute) }
    var domID: String { string("AXDOMIdentifier") }
    var nodeID: String { string("ChromeAXNodeId") }
    var classes: [String] { value("AXDOMClassList") as? [String] ?? [] }

    var children: [AXNode] {
        (value(kAXChildrenAttribute) as? [AXUIElement] ?? []).map(AXNode.init)
    }

    var windows: [AXNode] {
        (value(kAXWindowsAttribute) as? [AXUIElement] ?? []).map(AXNode.init)
    }

    var height: Double {
        guard let raw = value(kAXSizeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return 0 }
        var size = CGSize.zero
        AXValueGetValue(raw as! AXValue, .cgSize, &size)
        return size.height
    }

    var texts: [String] {
        var found: [String] = []
        walk(limit: 200) { node in
            if node.role == kAXStaticTextRole {
                let text = node.string(kAXValueAttribute).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { found.append(text) }
            }
            return false
        }
        return found
    }

    func first(limit: Int = 6_000, where matches: (AXNode) -> Bool) -> AXNode? {
        var found: AXNode?
        walk(limit: limit) { node in
            if matches(node) { found = node }
            return found != nil
        }
        return found
    }

    private func walk(limit: Int, _ visit: (AXNode) -> Bool) {
        var queue = [self]
        var index = 0
        while index < queue.count, index < limit {
            let node = queue[index]
            index += 1
            if visit(node) { return }
            queue.append(contentsOf: node.children)
        }
    }
}
#endif
