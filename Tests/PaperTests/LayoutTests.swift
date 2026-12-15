import AppKit
import PDFKit
import SwiftUI
import Testing
@testable import PaperApp

/// A real titled window that stays off every screen and never takes key or main status.
private final class OffscreenWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Keeps APISettings out of the login keychain.
private actor NoSecrets: APISecretStorage {
    func read(_ id: UUID) throws -> APISecret { throw CancellationError() }
    func write(_ value: APISecret?, for id: UUID) {}
}

/// Regression for v0.2.1: at 1470x875 the source and PDF pane headers slid under
/// the unified toolbar, while the sidebar and inspector stayed in place.
@Suite("Window layout", .serialized)
@MainActor struct LayoutTests {
    /// Each pane's 38pt header bar sits between the toolbar and the pane's AppKit
    /// content. Require most of that height, without pinning exact metrics.
    private let headerRoom: CGFloat = 30

    @Test func paneHeadersClearUnifiedToolbar() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Layout-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "LayoutTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let desk = Desk(workspace: Workspace(url: folder),
                        apiSettings: APISettings(defaults: defaults, storage: NoSecrets()))
        try #require(desk.message == nil)
        // Trusted only so the PDF header shows its page bar without the trust banner.
        // Nothing here schedules a build; the end of the test checks that.
        desk.trusted = true
        desk.mode = .split
        desk.pdf = try blankPDF(pages: 6)
        defer { desk.buildTask?.cancel() }

        let frame = NSRect(x: -20_000, y: -20_000, width: 1470, height: 875)
        let window = OffscreenWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.animationBehavior = .none
        window.ignoresMouseEvents = true
        window.toolbarStyle = .unified  // .windowToolbarStyle(.unified(showsTitle: false))
        window.titleVisibility = .hidden
        let host = NSHostingView(rootView: Root(d: desk))
        host.sceneBridgingOptions = [.toolbars]  // Root's .toolbar becomes the window's NSToolbar
        host.sizingOptions = [.minSize]  // keep the reported window size
        window.contentView = host
        window.setFrame(frame, display: false)
        window.orderFront(nil)
        defer {
            window.contentView = nil
            window.close()
        }

        func panes() -> (SourceScroll, ContinuousPDFView)? {
            let root = host.superview ?? host
            guard window.toolbar != nil,
                  let source = descendant(SourceScroll.self, in: root), !source.frame.isEmpty,
                  let text = source.documentView as? NSTextView, !text.string.isEmpty,
                  let preview = descendant(ContinuousPDFView.self, in: root), !preview.frame.isEmpty,
                  preview.document != nil
            else { return nil }
            return (source, preview)
        }
        let deadline = Date(timeIntervalSinceNow: 5)
        while panes() == nil && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            window.layoutIfNeeded()
        }
        // Let the split views and the inspector column finish their first passes.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        window.layoutIfNeeded()

        let toolbar = try #require(window.toolbar, "SwiftUI did not bridge Root's toolbar into the window")
        try #require(toolbar.isVisible)
        #expect(window.frame.size == frame.size)
        // The toolbar's bottom edge, in window coordinates (y grows upward).
        let barBottom = window.contentLayoutRect.maxY
        try #require(host.convert(host.bounds, to: nil).maxY > barBottom + 1,
                     "Content must extend under the toolbar, as it does in the app window")
        let (source, preview) = try #require(panes(), "Writer panes never laid out")

        let text = try #require(source.documentView as? NumberedSource)
        let layout = try #require(text.layoutManager)
        let container = try #require(text.textContainer)
        layout.ensureLayout(for: container)
        try #require(layout.numberOfGlyphs > 0)
        let origin = text.textContainerOrigin
        let firstLine = text.convert(
            layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).offsetBy(dx: origin.x, dy: origin.y),
            to: nil)
        let sourceRect = source.convert(source.bounds, to: nil)
        let pdfRect = preview.convert(preview.bounds, to: nil)

        // The sidebar and inspector are visible by default. Allow some slack
        // below their declared minimum widths for system divider variations.
        #expect(sourceRect.minX >= 170, "Source should clear the sidebar")
        #expect(window.contentLayoutRect.maxX - pdfRect.maxX >= 260, "PDF should clear the inspector")

        // Filename header: the source scroll view begins a header's height below the toolbar.
        let sourceDepth = barBottom - sourceRect.maxY
        #expect(sourceDepth >= headerRoom,
                "Source scroll view starts \(sourceDepth)pt below the toolbar, so its filename header is covered")

        // Top inset: the first line sits exactly the text inset below the scroll view's top edge.
        // More space means AppKit is padding the text out from under the toolbar; less means it scrolled.
        let textInset = sourceRect.maxY - firstLine.maxY
        #expect(abs(textInset - text.textContainerInset.height) <= 2,
                "First source line is \(textInset)pt below the scroll view top, expected \(text.textContainerInset.height)pt")

        // Page bar: the PDF begins below its page bar, which shares a row with the filename header.
        let pdfDepth = barBottom - pdfRect.maxY
        #expect(pdfDepth >= headerRoom,
                "PDF view starts \(pdfDepth)pt below the toolbar, so its page bar is covered")
        #expect(abs(pdfRect.maxY - sourceRect.maxY) <= 2, "The page bar and the filename header should share one row")

        #expect(desk.buildTask == nil, "Laying out the window must not start a TeX build")
    }

    private func descendant<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for child in view.subviews {
            if let match = descendant(type, in: child) { return match }
        }
        return nil
    }

    private func blankPDF(pages: Int) throws -> PDFDocument {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data))
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for _ in 0..<pages {
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        context.closePDF()
        return try #require(PDFDocument(data: data as Data))
    }
}
