import SwiftUI
import PDFKit
import SwiftTerm

struct Writer: View {
    @Bindable var d:Desk
    var body: some View {
        VStack(spacing:0){
            if d.changed || d.dirty {
                HStack {
                    Text(d.changed ? "磁盘文件有变化，已暂停写入" : "源码未保存")
                    Spacer()
                    if d.changed {Button("复制当前内容"){d.copy(d.body)}}
                    Button("重新载入"){if d.confirm("重新载入文件？","未保存的编辑和草稿将被放弃。","重新载入"){d.reload()}}
                    if !d.changed {Button("保存"){d.save()}}
                }.font(.callout).padding(8).background(Color.orange.opacity(0.13))
            }
            HSplitView {
                if d.mode != .preview {
                    VStack(spacing:0){
                        HStack{
                            Image(systemName:"chevron.left.forwardslash.chevron.right").foregroundStyle(Color.pine)
                            Text(d.name).font(.system(size:12.5,weight:.medium,design:.monospaced)).lineLimit(1)
                            Spacer()
                            if d.inProgress {Text("草稿 +\(d.draft.count)").foregroundStyle(Color.pine)}
                            else {Text("LaTeX").foregroundStyle(.secondary)}
                        }.padding(.horizontal,15).frame(height:38).font(.caption)
                        Divider()
                        CodePane(d:d).id(d.path)
                    }.frame(minWidth:220,maxWidth:.infinity)
                }
                if d.mode != .source {
                    VStack(spacing:0){
                        HStack(spacing:8) {
                            Image(systemName:"doc.richtext").foregroundStyle(Color.pine)
                            Text(d.draft.isEmpty ? "PDF 预览":"草稿 PDF").fontWeight(.medium)
                            if d.compiling {ProgressView().controlSize(.small)}
                            Spacer()
                            if let pdf = d.pdf {
                                IconAction("chevron.up","上一页"){d.page = max(0,d.page-1)}
                                Text("\(min(d.page+1,pdf.pageCount)) / \(pdf.pageCount)").monospacedDigit()
                                IconAction("chevron.down","下一页"){d.page = min(pdf.pageCount-1,d.page+1)}
                            }
                        }.padding(.horizontal,12).frame(height:38).font(.system(size:12))
                        Divider()
                        if d.buildError || !d.trusted {
                            Button(d.buildError ? "编译失败，保留上次结果 · 查看日志":"点击顶部编译按钮以信任此模板") {d.sheet = .log}.buttonStyle(.plain).padding(8).foregroundStyle(.orange)
                        }
                        if d.mode == .preview && !d.draft.isEmpty {
                            Text(d.draft.suffix(300)).frame(maxWidth:.infinity,alignment:.leading).padding(12).background(Color.pine.opacity(0.08)).foregroundStyle(Color.pine)
                        }
                        if let pdf = d.pdf {
                            PDFCanvas(pdf:pdf,page:$d.page).padding(12).background(Color.secondary.opacity(0.095))
                        } else {ContentUnavailableView(d.compiling ? "正在生成 PDF":"等待编译",systemImage:"doc.richtext").frame(maxHeight:.infinity)}
                    }.frame(minWidth:224,maxWidth:.infinity)
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
struct PDFCanvas: NSViewRepresentable {
    let pdf:PDFDocument
    @Binding var page:Int
    func makeNSView(context:Context)->PDFView {
        let v = PDFView()
        v.displayMode = .singlePage;v.autoScales = true;v.backgroundColor = .clear
        v.displaysPageBreaks = true; v.pageShadowsEnabled = true
        return v
    }
    func updateNSView(_ v:PDFView,context:Context){
        if v.document !== pdf { v.document = pdf;v.autoScales = true }
        if let page = pdf.page(at:max(0,min(page,pdf.pageCount-1))),v.currentPage !== page {v.go(to:page)}
    }
}

final class SourceScroll: NSScrollView {
    override func layout() {
        super.layout()
        guard let t = documentView as? NSTextView,contentSize.width > 0 else {return}
        let width = contentSize.width
        if abs(t.frame.width-width) > 0.1 {t.setFrameSize(NSSize(width:width,height:t.frame.height))}
        let wrap = max(50,width - 2*t.textContainerInset.width)
        if t.textContainer?.size.width != wrap {
            t.textContainer?.size = NSSize(width:wrap,height:CGFloat.greatestFiniteMagnitude)
            t.needsDisplay = true
        }
        if contentView.bounds.origin.x != 0 {contentView.scroll(to:NSPoint(x:0,y:contentView.bounds.origin.y))}
    }
}

final class NumberedSource: NSTextView {
    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        guard let layoutManager,let textContainer else {return}
        let glyphs = layoutManager.glyphRange(forBoundingRect:dirtyRect.offsetBy(dx:-textContainerOrigin.x,dy:-textContainerOrigin.y),in:textContainer)
        var previous = -1
        let text = string as NSString
        let attributes: [NSAttributedString.Key:Any] = [.font:NSFont.monospacedDigitSystemFont(ofSize:11.5,weight:.regular),.foregroundColor:NSColor.secondaryLabelColor]
        layoutManager.enumerateLineFragments(forGlyphRange:glyphs) { [self] rect,_,_,range,_ in
            let pos = layoutManager.characterIndexForGlyph(at:range.location)
            let start = text.lineRange(for:NSRange(location:pos,length:0)).location
            if pos == start && start != previous {
                let n = 1+text.substring(to:start).filter{$0 == "\n"}.count
                let str = "\(n)" as NSString
                str.draw(at:NSPoint(x:34-str.size(withAttributes:attributes).width,y:rect.minY+textContainerOrigin.y+2),withAttributes:attributes)
                previous = start
            }
        }
    }
}
struct CodePane:NSViewRepresentable {
    var d:Desk
    @MainActor final class Coordinator:NSObject,NSTextViewDelegate {
        var desk:Desk
        var draftMode = false
        let font = NSFont.monospacedSystemFont(ofSize:13.6,weight:.regular)
        let regex = try! NSRegularExpression(pattern:#"\\[a-zA-Z]+|%[^\n]*|\$[^$\n]+\$"#)
        init(_ desk:Desk){self.desk = desk}
        func textDidChange(_ notification:Notification) {
            guard let t = notification.object as? NSTextView,!t.hasMarkedText() else {return}
            desk.edit(t.string);style(t)
        }
        func style(_ t:NSTextView) {
            guard let storage = t.textStorage else {return}
            let full = NSRange(location:0,length:storage.length)
            let style = NSMutableParagraphStyle();style.lineSpacing = 5;style.paragraphSpacing = 2
            let base:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:NSColor.labelColor,.paragraphStyle:style]
            storage.beginEditing()
            storage.setAttributes(base,range:full)
            for match in regex.matches(in:t.string,range:full) {
                let start = (t.string as NSString).character(at:match.range.location)
                let c:NSColor = start == 37 ? .secondaryLabelColor : start == 36 ? .systemBlue:.systemPurple
                storage.addAttribute(.foregroundColor,value:c,range:match.range)
            }
            if draftMode {
                let offset = desk.source[..<desk.insertAt].utf16.count
                storage.addAttributes([.backgroundColor:NSColor.systemGreen.withAlphaComponent(0.14),.foregroundColor:NSColor(Color.pine)],range:NSRange(location:offset,length:min(desk.draft.utf16.count+2,max(0,storage.length-offset))))
            }
            storage.endEditing()
            t.typingAttributes = base;t.needsDisplay = true
        }
    }
    func makeCoordinator()->Coordinator {Coordinator(d)}
    func makeNSView(context:Context)->NSScrollView {
        let scroll = SourceScroll();scroll.hasVerticalScroller = true;scroll.autohidesScrollers = true
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size:NSSize(width:268,height:CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)
        let t = NumberedSource(frame: NSRect(x:0,y:0,width:350,height:400),textContainer:container)
        t.minSize = .zero
        t.maxSize = NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        t.textContainerInset = NSSize(width:42,height:17)
        t.isRichText = false;t.isVerticallyResizable = true;t.isHorizontallyResizable = false;t.allowsUndo = true
        t.autoresizingMask = [.width];t.textContainer?.widthTracksTextView = false
        t.isAutomaticQuoteSubstitutionEnabled = false;t.isAutomaticDashSubstitutionEnabled = false;t.isAutomaticTextReplacementEnabled = false
        t.isAutomaticSpellingCorrectionEnabled = false;t.isContinuousSpellCheckingEnabled = false
        t.delegate = context.coordinator;t.font = context.coordinator.font
        scroll.documentView = t
        return scroll
    }
    func updateNSView(_ view:NSScrollView,context:Context) {
        guard let t = view.documentView as? NSTextView,!t.hasMarkedText() else {return}
        let isDraft = !d.draft.isEmpty
        t.isEditable = !d.inProgress
        let content = d.body
        if t.string != content || context.coordinator.draftMode != isDraft {
            let at = t.selectedRange().location
            context.coordinator.draftMode = isDraft
            if t.string != content {t.string = content}
            context.coordinator.style(t)
            if isDraft {
                t.scrollRangeToVisible(NSRange(location:min(t.string.utf16.count,d.source[..<d.insertAt].utf16.count+d.draft.utf16.count+2),length:0))
            }
            else {t.setSelectedRange(NSRange(location:min(at,t.string.utf16.count),length:0))}
            view.needsLayout = true
        }
    }
}
struct TerminalCanvas:NSViewRepresentable {
    let shell:Shell
    func makeNSView(context:Context)->LocalProcessTerminalView {shell.view}
    func updateNSView(_ view:LocalProcessTerminalView,context:Context){}
}
struct Bottom:View {
    @Bindable var d:Desk
    var body: some View {
        VStack(spacing:0){
            HStack(spacing:14){
                Text("终端").fontWeight(.medium)
                ForEach(Array(d.terminals.enumerated()),id:\.element.id){i,_ in
                    HStack(spacing:6){
                        Button("zsh \(i+1)"){d.showReplay = false;d.shellIndex = i}
                        Button{d.closeShell(i)}label:{Image(systemName:"xmark").font(.caption)}
                    }.foregroundStyle(!d.showReplay && i == d.shellIndex ? .white:Color.gray)
                }
                if !d.console.isEmpty {Button("离线回放"){d.showReplay = true}.foregroundStyle(d.showReplay ? .white:Color.gray)}
                Button{d.shell(new:true)}label:{Image(systemName:"plus")}.help("新建终端")
                Spacer()
                Text(d.showReplay ? "模拟事件 · 未连接 CLI":"本机 shell · 由你直接操作").foregroundStyle(.white.opacity(0.7)).font(.caption)
                Button("任务说明"){d.promptCopy = d.guide;d.sheet = .task}
                Button{d.terminalVisible = false}label:{Image(systemName:"xmark")}
            }.buttonStyle(.plain).padding(.horizontal,14).frame(height:34).background(Color.white.opacity(0.07))
            if d.showReplay {
                ScrollView {Text(d.console).font(.system(size:13,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(14)}
            } else if d.terminals.indices.contains(d.shellIndex) {
                TerminalCanvas(shell:d.terminals[d.shellIndex]).id(d.terminals[d.shellIndex].id).padding(8)
            }
        }.foregroundStyle(.white).background(Color(red:0.082,green:0.13,blue:0.172))
    }
}

