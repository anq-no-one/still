#if os(macOS)
import AppKit
import ApplicationServices
import Foundation
import StillCore

public protocol CaptionReader: AnyObject {
    var source: Cue.Source { get }
    func rows() -> [CaptionRow]
    func turnCaptionsOn()
}

public final class TeamsCaptionReader: CaptionReader {
    public let source = Cue.Source.teamsCaptions
    private static let entryClass = "fui-ChatMessageCompact__body"
    private static let panelIDs: Set<String> = [
        "captions-panel-dismiss-button",
        "closed-captions-pop-out-button",
        "captions-settings-menu-trigger-button-non-overflow",
    ]

    private let pid: pid_t
    private var container: AXNode?

    public init(pid: pid_t) {
        self.pid = pid
        AXNode.application(pid).wakeWebContent()
    }

    public func rows() -> [CaptionRow] {
        if container == nil || container?.children.isEmpty == true {
            container = findContainer()
        }
        guard let container else { return [] }
        return container.children.compactMap { entry in
            guard entry.classes.contains(Self.entryClass) else { return nil }
            let texts = entry.texts
            guard texts.count >= 2, !entry.nodeID.isEmpty else { return nil }
            return CaptionRow(id: entry.nodeID, speaker: texts[0], text: texts.dropFirst().joined(separator: " "))
        }
    }

    public func turnCaptionsOn() {
        let app = AXNode.application(pid)
        guard app.first(where: { Self.panelIDs.contains($0.domID) }) == nil else { return }
        let previous = NSWorkspace.shared.frontmostApplication
        NSRunningApplication(processIdentifier: pid)?.activate()
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
            event?.flags = [.maskCommand, .maskShift]
            event?.postToPid(pid)
        }
        if let previous, previous.processIdentifier != pid {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { previous.activate() }
        }
    }

    private func findContainer() -> AXNode? {
        let app = AXNode.application(pid)
        let isEntry: (AXNode) -> Bool = { $0.classes.contains(Self.entryClass) }
        let poppedOut = app.windows.first { $0.subrole != "AXStandardWindow" && $0.first(where: isEntry) != nil }
        let entry = (poppedOut ?? app).first(where: isEntry)
        return entry.flatMap { node in node.value(kAXParentAttribute).map { AXNode(element: $0 as! AXUIElement) } }
    }
}

public final class MeetCaptionReader: CaptionReader {
    public let source = Cue.Source.meetCaptions
    private let pid: pid_t
    private var container: AXNode?

    public init(pid: pid_t) {
        self.pid = pid
        AXNode.application(pid).wakeWebContent()
    }

    public static func meetingTabOpen(pid: pid_t) -> Bool {
        AXNode.application(pid).windows.contains { $0.title.hasPrefix("Meet - ") || $0.title.contains("Google Meet") }
    }

    public func rows() -> [CaptionRow] {
        if container == nil || container?.children.isEmpty == true {
            container = AXNode.application(pid).first { $0.role == kAXGroupRole && $0.label == "Captions" }
        }
        guard let blocks = container?.children, !blocks.isEmpty else { return [] }
        let texts = blocks.map(\.texts)
        let names = MeetCaptionLayout.nameBlocks(lines: texts.map(\.count), heights: blocks.map { $0.texts.count == 1 ? $0.height : 0 })

        var speaker = ""
        var rows: [CaptionRow] = []
        for (index, block) in blocks.enumerated() {
            if names[index] {
                speaker = texts[index].first ?? speaker
                continue
            }
            let text = texts[index].joined(separator: " ")
            guard !text.isEmpty else { continue }
            let id = block.nodeID.isEmpty ? "\(speaker)|\(text.split(separator: " ").prefix(4).joined(separator: " "))" : block.nodeID
            rows.append(CaptionRow(id: id, speaker: speaker, text: text))
        }
        return rows
    }

    public func turnCaptionsOn() {
        let app = AXNode.application(pid)
        let button = app.first { node in
            node.role == kAXButtonRole && ["Turn on captions", "Turn on live captions"].contains(node.label)
        }
        if let button {
            AXUIElementPerformAction(button.element, kAXPressAction as CFString)
        }
    }
}

public enum MeetCaptionLayout {
    public static func nameBlocks(lines: [Int], heights: [Double]) -> [Bool] {
        let single = zip(lines, heights).filter { $0.0 == 1 && $0.1 > 0 }.map(\.1)
        if let smallest = single.min(), single.contains(where: { $0 > smallest * 1.2 }) {
            return zip(lines, heights).map { $0.0 == 1 && $0.1 > 0 && $0.1 <= smallest * 1.2 }
        }
        var names = [Bool](repeating: false, count: lines.count)
        var index = lines.count - 2
        while index >= 0 {
            names[index] = lines[index] <= 1
            index -= 2
        }
        return names
    }
}
#endif
