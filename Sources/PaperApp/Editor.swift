import SwiftUI
import PDFKit
import SwiftTerm

struct Writer: View {
    @Bindable var d: Desk
    @State private var reader = PDFReader()

    var body: some View {
        VStack(spacing: 0) {
            if d.changed || d.dirty { changes }
            HSplitView {
                if d.mode != .preview { source.frame(minWidth: 220, maxWidth: .infinity).padding(7) }
                if d.mode != .source { preview.frame(minWidth: 224, maxWidth: .infinity).padding(7) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var changes: some View {
        HStack(spacing: 10) {
            Image(systemName: d.changed ? "exclamationmark.triangle.fill" : "pencil")
                .foregroundStyle(d.changed ? Color.orange : .pine)
            Text(d.changed ? tr("文件已在外部修改，已暂停写入", "File changed on disk. Saving is paused.")
                 : tr("源码未保存", "Unsaved changes"))
            Spacer()
            if d.changed { Button(tr("复制当前内容", "Copy Current Text")) { d.copy(d.body) } }
            Button(tr("重新载入", "Reload")) {
                if d.confirm(tr("重新载入文件？", "Reload File?"),
                             tr("未保存的编辑和草稿将被放弃。", "Unsaved edits and drafts will be lost."),
                             tr("重新载入", "Reload")) { d.reload() }
            }
            if !d.changed {
                Button(tr("保存", "Save")) { d.save() }.disabled(d.inProgress)
            }
        }
        .font(.callout).padding(.horizontal, 14).padding(.vertical, 7)
        .background((d.changed ? Color.orange : .pine).opacity(0.08))
    }

    private var source: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .foregroundStyle(Color.pine).accessibilityHidden(true)
                Text(d.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(d.path)
                Spacer(minLength: 0)
                if d.inProgress && d.flow != "ask" {
                    Text(tr("草稿 +\(d.draft.count)", "Draft +\(d.draft.count)"))
                        .monospacedDigit().foregroundStyle(Color.pine)
                } else {
                    Text("LaTeX").foregroundStyle(.secondary)
                }
            }
            .font(.callout).padding(.horizontal, 14).frame(height: 38)
            Divider()
            CodePane(d: d).id(d.ws.file(d.path))
        }
        .background(Color.paper)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(Color.primary.opacity(0.08), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.045), radius: 7, y: 2)
    }

    private var preview: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "doc.richtext").foregroundStyle(Color.pine).accessibilityHidden(true)
                Text(d.draft.isEmpty ? tr("PDF 预览", "PDF Preview") : tr("草稿 PDF", "Draft PDF"))
                    .fontWeight(.medium).lineLimit(1)
                if d.compiling {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(tr("正在排版", "Typesetting"))
                }
                Spacer(minLength: 0)
                if let pdf = d.pdf, pdf.pageCount > 0 {
                    PagePicker(page: $d.page, count: pdf.pageCount)
                }
            }
            .font(.callout).padding(.horizontal, 14).frame(height: 38).background(.thinMaterial)
            Divider()
            if d.buildError || !d.trusted {
                Button {
                    if d.trusted { d.sheet = .log } else { d.requestBuild() }
                } label: {
                    Label(d.buildError
                        ? (d.pdf == nil ? tr("编译失败，查看日志", "Build failed. View log")
                           : tr("编译失败，已保留上次预览。查看日志", "Build failed. Showing the last preview. View log"))
                        : tr("确认信任并编译", "Trust and Compile"),
                          systemImage: "exclamationmark.triangle")
                }
                .buttonStyle(.link).font(.callout).padding(8)
            }
            if d.mode == .preview, !d.draft.isEmpty {
                Text(String(d.draft.suffix(300)))
                    .font(.callout).lineLimit(3, reservesSpace: true).truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    .background(Color.pine.opacity(0.08)).textSelection(.enabled)
            }
            if let pdf = d.pdf, pdf.pageCount > 0 {
                PDFCanvas(pdf: pdf, desk: d, reader: reader)
                    .overlay(alignment: .bottomTrailing) { zoomControls.padding(12) }
            } else {
                ContentUnavailableView(
                    d.compiling ? tr("正在生成 PDF", "Creating PDF") : tr("等待编译", "Waiting to Compile"),
                    systemImage: "doc.richtext"
                )
                .frame(maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(Color.primary.opacity(0.08), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.045), radius: 7, y: 2)
    }

    private var zoomControls: some View {
        HStack(spacing: 1) {
            IconAction("minus", tr("缩小", "Zoom Out")) { reader.zoomOut() }
                .keyboardShortcut("-")
            Text("\(reader.percent)%").font(.callout.monospacedDigit())
                .frame(minWidth: 42).accessibilityLabel(tr("缩放 \(reader.percent)%", "Zoom \(reader.percent)%"))
            IconAction("plus", tr("放大", "Zoom In")) { reader.zoomIn() }
                .keyboardShortcut("=")
            Divider().frame(height: 16).padding(.horizontal, 4)
            IconAction("arrow.left.and.right", tr("适合宽度", "Fit Width"), reader.fitsWidth) {
                reader.fitWidth()
            }
            .accessibilityAddTraits(reader.fitsWidth ? .isSelected : [])
            .keyboardShortcut("0")
        }
        .padding(.horizontal, 5).padding(.vertical, 3).frosted(18)
    }
}

private struct PagePicker: View {
    @Binding var page: Int
    let count: Int
    @State private var showing = false
    @State private var number = ""

    var body: some View {
        let current = max(1, min(page + 1, count))
        Button {
            number = String(current)
            showing = true
        } label: {
            HStack(spacing: 5) {
                Text("\(current) / \(count)").monospacedDigit()
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .frame(minHeight: 28).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(tr("跳转到页", "Go to Page"))
        .accessibilityLabel(tr("第 \(current) 页，共 \(count) 页。跳转到页", "Page \(current) of \(count). Go to page"))
        .popover(isPresented: $showing) {
            HStack {
                TextField(tr("页码", "Page"), text: $number).frame(width: 60)
                Text("/ \(count)").foregroundStyle(.secondary)
                Button(tr("前往", "Go")) {
                    if let target = Int(number), (1...count).contains(target) {
                        page = target - 1
                        showing = false
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!(1...count).contains(Int(number) ?? 0))
            }.padding()
        }
    }
}

final class SourceScroll: NSScrollView {
    override func layout() {
        super.layout()
        guard let t = documentView as? NSTextView, contentSize.width > 0 else { return }
        let width = contentSize.width
        if abs(t.frame.width - width) > 0.1 { t.setFrameSize(NSSize(width: width, height: t.frame.height)) }
        let wrap = max(50, width - t.textContainerInset.width - 12)
        if t.textContainer?.size.width != wrap {
            t.textContainer?.size = NSSize(width: wrap, height: CGFloat.greatestFiniteMagnitude)
            t.needsDisplay = true
        }
        if contentView.bounds.origin.x != 0 {
            contentView.scroll(to: NSPoint(x: 0, y: contentView.bounds.origin.y))
        }
    }
}

final class NumberedSource: NSTextView {
    // Character offsets in NSLayoutManager are UTF-16. Index line starts once
    // per edit so repainting a scrolled window never recounts the whole source.
    private var lineStarts = [0]

    func indexLines() {
        lineStarts.removeAll(keepingCapacity: true)
        lineStarts.append(0)
        for (offset, unit) in string.utf16.enumerated() where unit == 10 {
            lineStarts.append(offset + 1)
        }
    }

    private func firstLine(atOrAfter position: Int) -> Int {
        var lower = 0
        var upper = lineStarts.count
        while lower < upper {
            let mid = (lower + upper) / 2
            if lineStarts[mid] < position { lower = mid + 1 } else { upper = mid }
        }
        return lower
    }

    override func draw(_ dirtyRect: NSRect) {
        // NSTextView can leave the drawing context clipped to the text container.
        NSGraphicsContext.saveGraphicsState()
        super.draw(dirtyRect)
        NSGraphicsContext.restoreGraphicsState()
        guard let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        let band = NSRect(x: 0, y: dirtyRect.minY - origin.y, width: bounds.width, height: dirtyRect.height)
        let glyphs = layoutManager.glyphRange(forBoundingRect: band, in: textContainer)
        NSColor.separatorColor.setFill()
        NSRect(x: origin.x - 4, y: dirtyRect.minY, width: 0.5, height: dirtyRect.height).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor(Color.captionInk),
        ]
        func drawNumber(_ index: Int, at y: CGFloat) {
            let text = "\(index + 1)" as NSString
            let x = origin.x - 12 - text.size(withAttributes: attributes).width
            text.draw(at: NSPoint(x: x, y: y + origin.y + 2), withAttributes: attributes)
        }
        var line = firstLine(
            atOrAfter: layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil).location)
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { [self] rect, _, _, range, _ in
            let position = layoutManager.characterIndexForGlyph(at: range.location)
            while line < lineStarts.count, lineStarts[line] < position { line += 1 }
            if line < lineStarts.count, lineStarts[line] == position { drawNumber(line, at: rect.minY) }
        }
        if layoutManager.extraLineFragmentTextContainer != nil,
            layoutManager.extraLineFragmentRect.intersects(band)
        {
            drawNumber(lineStarts.count - 1, at: layoutManager.extraLineFragmentRect.minY)
        }
    }
}

struct CodePane: NSViewRepresentable {
    var d: Desk
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        let desk: Desk
        var draftMode = false
        let font = NSFont.monospacedSystemFont(
            ofSize: max(14, NSFont.preferredFont(forTextStyle: .body).pointSize), weight: .regular)
        static let regex = try! NSRegularExpression(pattern: #"\\[a-zA-Z]+|%[^\n]*|\$[^$\n]+\$"#)
        init(_ desk: Desk) { self.desk = desk }
        func textDidChange(_ notification: Notification) {
            guard let t = notification.object as? NSTextView, !t.hasMarkedText() else { return }
            desk.edit(t.string)
            style(t)
        }
        func style(_ t: NSTextView) {
            guard let storage = t.textStorage else { return }
            let full = NSRange(location: 0, length: storage.length)
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 5
            style.paragraphSpacing = 2
            let base: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
            ]
            (t as? NumberedSource)?.indexLines()
            let text = t.string as NSString
            storage.beginEditing()
            storage.setAttributes(base, range: full)
            for match in Self.regex.matches(in: t.string, range: full) {
                let start = text.character(at: match.range.location)
                let c =
                    start == 37
                    ? NSColor(Color.captionInk) : start == 36 ? NSColor(Color.pine) : NSColor.systemPurple
                storage.addAttribute(.foregroundColor, value: c, range: match.range)
            }
            if draftMode {
                let offset = min(storage.length, desk.source[..<desk.insertAt].utf16.count)
                storage.addAttributes(
                    [
                        .backgroundColor: NSColor.systemGreen.withAlphaComponent(0.14),
                        .foregroundColor: NSColor(Color.success),
                    ],
                    range: NSRange(
                        location: offset, length: min(desk.draft.utf16.count + 2, storage.length - offset)))
            }
            storage.endEditing()
            t.typingAttributes = base
            t.needsDisplay = true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(d) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = SourceScroll()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 268, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)
        let t = NumberedSource(frame: NSRect(x: 0, y: 0, width: 350, height: 400), textContainer: container)
        t.minSize = .zero
        t.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        t.textContainerInset = NSSize(width: 46, height: 16)
        t.backgroundColor = NSColor(Color.paper)
        t.insertionPointColor = NSColor(Color.pine)
        scroll.backgroundColor = NSColor(Color.paper)
        t.isRichText = false
        t.isVerticallyResizable = true
        t.isHorizontallyResizable = false
        t.allowsUndo = true
        t.autoresizingMask = [.width]
        t.textContainer?.widthTracksTextView = false
        t.isAutomaticQuoteSubstitutionEnabled = false
        t.isAutomaticDashSubstitutionEnabled = false
        t.isAutomaticTextReplacementEnabled = false
        t.isAutomaticSpellingCorrectionEnabled = false
        t.isContinuousSpellCheckingEnabled = false
        t.delegate = context.coordinator
        t.font = context.coordinator.font
        scroll.documentView = t
        return scroll
    }
    func updateNSView(_ view: NSScrollView, context: Context) {
        guard let t = view.documentView as? NSTextView, !t.hasMarkedText() else { return }
        t.setAccessibilityLabel(tr("LaTeX 源码", "LaTeX Source"))
        let isDraft = !d.draft.isEmpty
        t.isEditable = !d.inProgress
        let content = d.body
        if t.string != content || context.coordinator.draftMode != isDraft {
            let at = t.selectedRange().location
            context.coordinator.draftMode = isDraft
            if t.string != content { t.string = content }
            context.coordinator.style(t)
            if isDraft {
                t.scrollRangeToVisible(
                    NSRange(
                        location: min(
                            t.string.utf16.count, d.source[..<d.insertAt].utf16.count + d.draft.utf16.count + 2),
                        length: 0))
            } else {
                t.setSelectedRange(NSRange(location: min(at, t.string.utf16.count), length: 0))
            }
            view.needsLayout = true
        }
    }
}

struct TerminalCanvas: NSViewRepresentable {
    let shell: Shell
    final class Coordinator { var appearance: ColorScheme? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> LocalProcessTerminalView { shell.view }

    func updateNSView(_ view: LocalProcessTerminalView, context: Context) {
        let scheme = context.environment.colorScheme
        if context.coordinator.appearance != scheme {
            context.coordinator.appearance = scheme
            view.configureNativeColors()
        }
        view.setAccessibilityLabel(tr("本机终端", "Local Terminal"))
    }
}

struct Bottom: View {
    @Bindable var d: Desk

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "terminal").foregroundStyle(Color.captionInk)
                    .accessibilityLabel(tr("终端", "Terminal"))
                tabs
                IconAction("plus", tr("新建终端", "New Terminal")) { d.shell(new: true) }
                Spacer(minLength: 0)
                Text(d.showReplay ? tr("模拟事件 · 未连接 CLI", "Simulation · No CLI connected")
                     : tr("本机 Shell · 由你直接操作", "Local shell · You control input"))
                    .font(.caption).foregroundStyle(Color.captionInk).lineLimit(1).fixedSize()
                Button(tr("任务说明", "Task Instructions")) { d.promptCopy = d.guide; d.sheet = .task }
                    .buttonStyle(.borderless)
                IconAction("xmark", tr("隐藏终端", "Hide Terminal")) { d.terminalVisible = false }
            }
            .font(.callout).padding(.horizontal, 12).frame(height: 39).background(Color.panel)
            Divider()
            if d.showReplay {
                ScrollView {
                    Text(d.console).font(.system(.body, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                }
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
            } else if d.terminals.indices.contains(d.shellIndex) {
                let shell = d.terminals[d.shellIndex]
                TerminalCanvas(shell: shell).id(shell.id).padding(8)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    ForEach(Array(d.terminals.enumerated()), id: \.element.id) { index, _ in
                        let selected = !d.showReplay && index == d.shellIndex
                        HStack(spacing: 2) {
                            Button("zsh \(index + 1)") {
                                d.shellIndex = index
                                d.shell()
                            }
                            .frame(minHeight: 26)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            Button { d.closeShell(index) } label: {
                                Image(systemName: "xmark").font(.caption2.weight(.medium))
                                    .frame(width: 21, height: 21).contentShape(Rectangle())
                            }
                            .accessibilityLabel(tr("关闭终端 \(index + 1)", "Close Terminal \(index + 1)"))
                            .help(tr("关闭终端", "Close Terminal"))
                        }
                        .padding(.leading, 10).padding(.trailing, 3)
                        .foregroundStyle(selected ? Color.pine : .captionInk)
                        .background(selected ? Color.paper : .clear, in: Capsule())
                        .id(index)
                    }
                    if !d.console.isEmpty {
                        Button(tr("离线回放", "Offline Replay")) { d.showReplay = true }
                            .frame(minHeight: 26).padding(.horizontal, 10)
                            .foregroundStyle(d.showReplay ? Color.pine : .captionInk)
                            .background(d.showReplay ? Color.paper : .clear, in: Capsule())
                            .accessibilityAddTraits(d.showReplay ? .isSelected : [])
                            .id(-1)
                    }
                }
                .buttonStyle(.plain)
            }
            .scrollIndicators(.hidden)
            .onChange(of: d.showReplay ? -1 : d.shellIndex, initial: true) { _, selected in
                proxy.scrollTo(selected)
            }
        }
    }
}
