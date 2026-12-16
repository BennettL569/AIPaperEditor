import SwiftUI
import PDFKit

private extension PDFView {
    func shows(_ page: PDFPage) -> Bool {
        bounds.isEmpty || convert(page.bounds(for: displayBox), from: page).intersects(bounds)
    }

    var readingPage: PDFPage? {
        // Keep a chapter jump when several complete pages fit. Otherwise use
        // the viewport midpoint because currentPage can lag during a scroll.
        if bounds.isEmpty { return currentPage }
        if let currentPage {
            let rect = convert(currentPage.bounds(for: displayBox), from: currentPage)
            if rect.minY >= bounds.minY - 1, rect.maxY <= bounds.maxY + 1 { return currentPage }
        }
        return page(for: CGPoint(x: bounds.midX, y: bounds.midY), nearest: true) ?? currentPage
    }
}

/// PDFKit can show parts of several pages at once. Store the viewport's corner
/// in the *current* page's coordinates, even when it lies on the preceding page.
struct PreviewPosition {
    let page: Int
    let corner: CGPoint

    @MainActor init?(_ view: PDFView) {
        guard let pdf = view.document, let current = view.readingPage else { return nil }
        page = pdf.index(for: current)
        let bounds = view.bounds
        corner = view.convert(CGPoint(x: bounds.minX, y: view.isFlipped ? bounds.minY : bounds.maxY), to: current)
    }

    @MainActor func restore(in view: PDFView) {
        guard let pdf = view.document, pdf.pageCount > 0 else { return }
        guard page < pdf.pageCount, let target = pdf.page(at: page) else {
            view.goToLastPage(nil)
            return
        }
        view.go(to: PDFDestination(page: target, at: corner))
        // A much wider preview may no longer fit the preceding page.
        if !view.shows(target) { view.go(to: target) }
    }
}

final class ContinuousPDFView: PDFView {
    override func setFrameSize(_ newSize: NSSize) {
        // PDFKit's automatic width adjustment also resets the vertical offset.
        let position = newSize != frame.size && document != nil ? PreviewPosition(self) : nil
        super.setFrameSize(newSize)
        if newSize.width > 0 && newSize.height > 0 { position?.restore(in: self) }
    }
}

@MainActor @Observable final class PDFReader: NSObject {
    private(set) var percent = 100
    private(set) var fitsWidth = true
    @ObservationIgnored private weak var view: PDFView?
    @ObservationIgnored private weak var clip: NSClipView?
    @ObservationIgnored private weak var desk: Desk?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var lastPage: Int?
    @ObservationIgnored private var savedPosition: PreviewPosition?
    @ObservationIgnored private var manualScale: CGFloat?
    @ObservationIgnored private var syncPending = false

    func attach(_ view: PDFView) {
        if let old = self.view { detach(old) }
        self.view = view
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        view.pageShadowsEnabled = true
        view.backgroundColor = .clear
        view.acceptsDraggedFiles = false
        for name in [Notification.Name.PDFViewPageChanged, .PDFViewScaleChanged] {
            NotificationCenter.default.addObserver(self, selector: #selector(scheduleSync), name: name, object: view)
        }
    }

    func detach(_ view: PDFView) {
        guard self.view === view else { return }
        savedPosition = PreviewPosition(view)
        manualScale = view.autoScales ? nil : view.scaleFactor
        NotificationCenter.default.removeObserver(self, name: nil, object: view)
        observeScroll(nil)
        self.view = nil
    }

    private func observeScroll(_ newClip: NSClipView?) {
        guard newClip !== clip else { return }
        if let clip { NotificationCenter.default.removeObserver(self, name: nil, object: clip) }
        clip = newClip
        if let clip {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scheduleSync),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
        }
    }

    func display(_ pdf: PDFDocument, for desk: Desk) {
        guard let view, pdf.pageCount > 0 else { return }
        let path = desk.ws.file(desk.path)
        let jump = path != file || desk.page != lastPage
        let reload = view.document !== pdf
        guard jump || reload else { return }
        self.desk = desk
        file = path
        lastPage = desk.page
        let position = jump ? nil : PreviewPosition(view) ?? savedPosition
        if reload {
            let scale = view.document == nil ? manualScale : (view.autoScales ? nil : view.scaleFactor)
            view.document = pdf
            observeScroll(view.documentView?.enclosingScrollView?.contentView)
            if let scale { view.scaleFactor = scale } else { view.autoScales = true }
        }
        savedPosition = nil
        if let position {
            position.restore(in: view)
        } else if let target = pdf.page(at: max(0, min(desk.page, pdf.pageCount - 1))) {
            view.go(to: target)
        }
        scheduleSync()
    }

    // PDFKit sends multiple synchronous notifications while installing a PDF.
    // Read the settled view outside SwiftUI's update, ignoring stale callbacks.
    @objc private func scheduleSync() {
        guard !syncPending else { return }
        syncPending = true
        Task { @MainActor [weak self] in self?.sync() }
    }

    private func sync() {
        syncPending = false
        guard let view, let desk, let pdf = view.document, pdf === desk.pdf,
              desk.ws.file(desk.path) == file, desk.page == lastPage else { return }
        percent = Int((view.scaleFactor * 100).rounded())
        fitsWidth = view.autoScales
        if let current = view.readingPage {
            let index = pdf.index(for: current)
            if index < pdf.pageCount, index != lastPage {
                lastPage = index
                desk.page = index
            }
        }
    }

    func zoomIn() { zoom { $0.zoomIn(nil) } }
    func zoomOut() { zoom { $0.zoomOut(nil) } }
    private func zoom(_ change: (PDFView) -> Void) {
        guard let view else { return }
        let position = PreviewPosition(view)
        change(view)
        position?.restore(in: view)
        scheduleSync()
    }

    func fitWidth() {
        guard let view else { return }
        let position = PreviewPosition(view)
        view.autoScales = true
        position?.restore(in: view)
        scheduleSync()
    }
}

struct PDFCanvas: NSViewRepresentable {
    let pdf: PDFDocument
    let desk: Desk
    let reader: PDFReader

    func makeCoordinator() -> PDFReader { reader }
    func makeNSView(context: Context) -> ContinuousPDFView {
        let view = ContinuousPDFView()
        reader.attach(view)
        return view
    }

    func updateNSView(_ view: ContinuousPDFView, context: Context) {
        view.setAccessibilityLabel(tr("论文 PDF 预览", "Paper PDF preview"))
        reader.display(pdf, for: desk)
    }

    static func dismantleNSView(_ view: ContinuousPDFView, coordinator: PDFReader) {
        coordinator.detach(view)
    }
}
