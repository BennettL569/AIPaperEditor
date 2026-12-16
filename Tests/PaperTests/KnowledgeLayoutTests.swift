import AppKit
import KnowledgeCore
import SwiftUI
import Testing
@testable import PaperApp

private final class KnowledgeOffscreenWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@Suite("Knowledge window layout", .serialized)
@MainActor
struct KnowledgeLayoutTests {
    @Test func minimumWindowKeepsSourceOperationsScrollableWithTerminalOpen() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KnowledgeLayout-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = folder.appendingPathComponent("Workspace")
        let global = folder.appendingPathComponent("Global")
        // Layout needs a real persisted library, but no asynchronous store work.
        let source = KnowledgeSource(originalName: "pending.md", originalPath: "/tmp/pending.md", hash: "layout", size: 6)
        let library = KnowledgeLibrary(name: "布局检查", sources: [source])
        let directory = global.appendingPathComponent(library.id.uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let libraryObject = try JSONSerialization.jsonObject(with: encoder.encode(library))
        let state = try JSONSerialization.data(withJSONObject: [
            "formatVersion": 1,
            "library": libraryObject,
            "chunks": []
        ])
        try state.write(to: directory.appendingPathComponent("knowledge.json"))

        let desk = Desk(workspace: Workspace(url: workspace), knowledgeRoot: global)
        desk.trusted = false
        desk.area = .knowledge
        desk.showSidebar = true
        desk.showAgent = false
        // Exercise the shorter content area without launching a real shell.
        desk.terminalVisible = true
        desk.knowledgeLibraries = [library]
        desk.selectedKnowledgeID = library.id
        defer { desk.knowledgeTask?.cancel(); desk.buildTask?.cancel() }

        let frame = NSRect(x: -20_000, y: -20_000, width: 1050, height: 650)
        let window = KnowledgeOffscreenWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.animationBehavior = .none
        window.ignoresMouseEvents = true
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        let host = NSHostingView(rootView: Root(d: desk))
        host.sceneBridgingOptions = [.toolbars]
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.setFrame(frame, display: false)
        window.orderFront(nil)
        defer { window.contentView = nil; window.close() }

        let deadline = Date(timeIntervalSinceNow: 5)
        while descendants(in: host).compactMap({ $0 as? NSScrollView }).count < 3 && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            window.layoutIfNeeded()
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        window.layoutIfNeeded()

        #expect(window.frame.size == frame.size)
        let scrollViews = descendants(in: host).compactMap { $0 as? NSScrollView }.filter {
            $0.frame.width > 100 && $0.frame.height > 80
        }
        let verticallyScrollable = scrollViews.filter {
            guard let document = $0.documentView else { return false }
            return document.frame.height > $0.contentSize.height + 20
        }
        #expect(!verticallyScrollable.isEmpty, "The minimum-height knowledge view must expose overflowing operations through scrolling")

        if let operations = verticallyScrollable.first, let document = operations.documentView {
            let maximumY = max(0, document.frame.height - operations.contentSize.height)
            operations.contentView.scroll(to: NSPoint(x: 0, y: maximumY))
            operations.reflectScrolledClipView(operations.contentView)
            #expect(abs(operations.contentView.bounds.origin.y - maximumY) <= 2)
        }
    }

    private func descendants(in view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }
}
