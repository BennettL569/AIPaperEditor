import AppKit
import PDFKit
import Testing
@testable import PaperApp

@Suite("Preview", .serialized)
@MainActor struct PreviewTests {
    private func document(_ pages: Int = 6) throws -> PDFDocument {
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

    private func makeDesk() -> Desk {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Preview-\(UUID())")
        let desk = Desk(workspace: Workspace(url: folder))
        desk.trusted = false
        return desk
    }

    @Test func continuousScrollAndReload() async throws {
        let desk = makeDesk()
        defer { try? FileManager.default.removeItem(at: desk.ws.url) }
        let reader = PDFReader()
        let view = ContinuousPDFView(frame: NSRect(x: 0, y: 0, width: 530, height: 420))
        reader.attach(view)
        let first = try document()
        desk.pdf = first
        desk.page = 1
        reader.display(first, for: desk)
        #expect(view.displayMode == .singlePageContinuous)
        #expect(view.displayDirection == .vertical)
        #expect(view.autoScales)
        #expect(view.currentPage === first.page(at: 1))

        let scroll = try #require(view.documentView?.enclosingScrollView)
        // The previous page is still partly visible but the next occupies the center.
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 2 * (792 + 16) - 100))
        try await Task.sleep(for: .milliseconds(25))
        #expect(desk.page == 2)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 3 * (792 + 16) + 115))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(50))
        #expect(desk.page == 3)
        let position = try #require(PreviewPosition(view))
        reader.display(first, for: desk)
        #expect(PreviewPosition(view)?.corner == position.corner)

        let next = try document()
        desk.pdf = next
        reader.display(next, for: desk)
        view.setFrameSize(CGSize(width: 825, height: 510))
        let after = try #require(PreviewPosition(view))
        #expect(after.page == 3)
        #expect(abs(after.corner.y - position.corner.y) < 3)
        #expect(abs(view.scaleFactor - view.scaleFactorForSizeToFit) < 0.001)

        // A pending PDF notification must not override an explicit chapter jump.
        desk.page = 0
        desk.path = "paper/01-intro.tex"
        try await Task.sleep(for: .milliseconds(10))
        reader.display(next, for: desk)
        #expect(view.currentPage === next.page(at: 0))
        reader.detach(view)
    }

    @Test func zoomAndRestoreAcrossModes() async throws {
        let desk = makeDesk()
        defer { try? FileManager.default.removeItem(at: desk.ws.url) }
        let reader = PDFReader()
        let view = ContinuousPDFView(frame: NSRect(x: 0, y: 0, width: 440, height: 500))
        let pdf = try document()
        desk.pdf = pdf
        desk.page = 4
        reader.attach(view)
        reader.display(pdf, for: desk)
        let target = try #require(pdf.page(at: 4))
        view.go(to: PDFDestination(page: target, at: CGPoint(x: 0, y: 480)))
        let original = try #require(PreviewPosition(view))
        reader.zoomIn()
        let zoomedIn = try #require(PreviewPosition(view))
        #expect(zoomedIn.page == original.page)
        #expect(abs(zoomedIn.corner.x - original.corner.x) < 3)
        #expect(abs(zoomedIn.corner.y - original.corner.y) < 3)
        reader.zoomOut()
        let zoomedOut = try #require(PreviewPosition(view))
        #expect(zoomedOut.page == original.page)
        #expect(abs(zoomedOut.corner.x - original.corner.x) < 3)
        #expect(abs(zoomedOut.corner.y - original.corner.y) < 3)
        reader.zoomIn()
        let scale = view.scaleFactor
        let before = try #require(PreviewPosition(view))
        reader.detach(view)
        let other = ContinuousPDFView()
        reader.attach(other)
        reader.display(pdf, for: desk)
        other.setFrameSize(CGSize(width: 620, height: 470))
        let restored = try #require(PreviewPosition(other))
        #expect(restored.page == before.page)
        #expect(abs(restored.corner.y - before.corner.y) < 3)
        #expect(abs(other.scaleFactor - scale) < 0.001)
        #expect(!other.autoScales)
        reader.fitWidth()
        #expect(other.autoScales)

        let shorter = try document(2)
        desk.pdf = shorter
        reader.display(shorter, for: desk)
        try await Task.sleep(for: .milliseconds(25))
        #expect(desk.page == 1)
        #expect(other.currentPage === shorter.page(at: 1))
        reader.detach(other)
    }
}
