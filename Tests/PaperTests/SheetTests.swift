import AppKit
import SwiftUI
import Testing
@testable import PaperApp

@Suite("Settings presentation", .serialized)
@MainActor struct SheetTests {
    @Test func settingsPresentsFromRoot() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SettingsSheet-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(workspace: Workspace(url: folder))
        desk.trusted = false
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Root(d: desk))
        window.orderFront(nil)
        defer { window.close() }

        desk.sheet = .settings
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        #expect(window.attachedSheet != nil)

        desk.sheet = nil
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        #expect(window.isVisible && window.attachedSheet == nil)
    }
}
