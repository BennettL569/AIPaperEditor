import AppKit
import Testing
@testable import PaperApp

private final class WindowDelegate: NSObject, NSWindowDelegate {
    var shouldCloseCalls = 0
    var willCloseCalls = 0

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        shouldCloseCalls += 1
        return true
    }

    func windowWillClose(_ notification: Notification) { willCloseCalls += 1 }
}

@Suite("Close guard", .serialized)
@MainActor struct CloseGuardTests {
    private func makeWindow() -> (Desk, NSWindow, CloseGuard) {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CloseGuard-\(UUID())")
        let desk = Desk(workspace: Workspace(url: folder))
        desk.trusted = false
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let closeGuard = CloseGuard()
        closeGuard.desk = desk
        return (desk, window, closeGuard)
    }

    @Test func cancelKeepsTheOriginalWindowAndUnsavedDraft() throws {
        let (desk, window, closeGuard) = makeWindow()
        defer { try? FileManager.default.removeItem(at: desk.ws.url) }
        let saved = desk.source
        desk.edit(saved + "\n% unsaved draft")
        var confirmations = 0
        closeGuard.confirmation = { confirmations += 1; return false }
        closeGuard.install(in: window)
        closeGuard.install(in: window)
        window.orderFront(nil)

        window.performClose(nil)
        #expect(window.isVisible)
        #expect(desk.dirty && desk.source == saved + "\n% unsaved draft")
        #expect(try desk.ws.load(desk.path) == saved)
        #expect(confirmations == 1)
        #expect(window.delegate === closeGuard)

        // A separate close action gets one new confirmation, never a loop.
        window.performClose(nil)
        #expect(window.isVisible && confirmations == 2)
        window.close()
    }

    @Test func acceptedCloseDoesNotAskAgainDuringTermination() {
        let (desk, window, closeGuard) = makeWindow()
        defer { try? FileManager.default.removeItem(at: desk.ws.url) }
        desk.edit(desk.source + "\n% unsaved draft")
        var confirmations = 0
        closeGuard.confirmation = { confirmations += 1; return true }
        closeGuard.install(in: window)
        window.orderFront(nil)
        window.performClose(nil)

        #expect(!window.isVisible)
        #expect(confirmations == 1)
        #expect(closeGuard.applicationShouldTerminate(NSApp) == .terminateNow)
        #expect(confirmations == 1)
        window.close()
    }

    @Test func cancelingQuitKeepsWindowAndAllowsANewChoice() {
        let (desk, window, closeGuard) = makeWindow()
        defer { try? FileManager.default.removeItem(at: desk.ws.url) }
        desk.edit(desk.source + "\n% unsaved draft")
        var confirmations = 0
        closeGuard.confirmation = { confirmations += 1; return false }
        closeGuard.install(in: window)
        window.orderFront(nil)

        #expect(closeGuard.applicationShouldTerminate(NSApp) == .terminateCancel)
        #expect(window.isVisible && confirmations == 1)
        closeGuard.confirmation = { confirmations += 1; return true }
        #expect(closeGuard.applicationShouldTerminate(NSApp) == .terminateNow)
        #expect(window.isVisible && confirmations == 2)
        window.close()
    }

    @Test func knowledgeWorkRequiresCloseConfirmation() {
        let (desk, window, closeGuard) = makeWindow()
        defer { try? FileManager.default.removeItem(at: desk.ws.url) }
        desk.knowledgeBusy = true
        var confirmations = 0
        closeGuard.confirmation = { confirmations += 1; return false }
        closeGuard.install(in: window)
        window.orderFront(nil)

        #expect(closeGuard.applicationShouldTerminate(NSApp) == .terminateCancel)
        #expect(window.isVisible && confirmations == 1)
        desk.knowledgeBusy = false
        desk.knowledgePreparing = true
        #expect(closeGuard.applicationShouldTerminate(NSApp) == .terminateCancel)
        #expect(confirmations == 2)
        window.close()
    }

    @Test func swiftUIWindowDelegateRemainsConnected() {
        let (desk, window, closeGuard) = makeWindow()
        defer { try? FileManager.default.removeItem(at: desk.ws.url) }
        let original = WindowDelegate()
        window.delegate = original
        closeGuard.install(in: window)
        closeGuard.install(in: window)
        window.orderFront(nil)
        window.performClose(nil)

        #expect(original.shouldCloseCalls == 1)
        #expect(original.willCloseCalls == 1)
        #expect(!window.isVisible)
    }
}
