import SwiftUI

struct Dialog:View {
    @Bindable var d:Desk
    let panel:Panel
    @Environment(\.dismiss) var dismiss
    var title:String {
        switch panel {
        case .settings, .apiSettings: tr("设置", "Settings")
        case .export: tr("导出论文", "Export Paper")
        case .task: tr("准备终端任务", "Prepare Terminal Task")
        case .api: tr("核对发送内容", "Review Request")
        case .note: tr("新增研究记录", "New Research Note")
        case .log: tr("编译日志", "Build Log")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack{
                Text(title).font(.system(size: 22, weight: .medium)); Spacer()
                IconAction("xmark.circle.fill",tr("关闭", "Close")){dismiss()}.keyboardShortcut(.cancelAction)
            }
            Hairline()
            switch panel {
            case .settings, .apiSettings: EmptyView()
            case .export: export
            case .task: task
            case .api:
                Text("\(d.profile.model) · \(d.profile.url?.host ?? "")").font(.headline)
                Text(tr("下方文字会发往所选服务，可能产生费用。请先移除敏感内容。", "This text will go to the selected service and may incur charges. Remove sensitive information first.")).foregroundStyle(.secondary)
                TextEditor(text:$d.pending).scrollContentBackground(.hidden).font(.system(size:13,design:.monospaced)).frame(height:255).padding(10).background(Color.canvas,in:RoundedRectangle(cornerRadius:10))
                HStack {Spacer();Button(tr("取消", "Cancel")){dismiss()};Button(tr("确认发送", "Confirm and Send")){d.approveAPI()}.buttonStyle(Primary()).disabled(d.pending.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)}
            case .note:
                TextField(tr("标题", "Title"),text:$d.noteName).textFieldStyle(.roundedBorder)
                TextEditor(text:$d.noteText).scrollContentBackground(.hidden).frame(height:220).padding(10).background(Color.canvas,in:RoundedRectangle(cornerRadius:9))
                HStack {Spacer();Button(tr("保存为 Markdown", "Save as Markdown")){d.saveNote()}.buttonStyle(Primary()).disabled(d.noteName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
            case .log:
                Text(d.entry+" · "+d.engine).foregroundStyle(.secondary)
                ScrollView {Text(d.compileLog.isEmpty ? tr("暂无日志", "No log available"):d.compileLog).textSelection(.enabled).font(.system(size:12,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading)}.frame(height:370)
            }
        }
        .padding(25).frame(width:panel == .log ? 695:540)
        .background(Color.paper).tint(Color.pine)
    }
    var policies:some View {
        HStack(spacing:18){
            Link(tr("Codex 认证说明", "Codex authentication"),destination:URL(string:"https://developers.openai.com/codex/auth/")!)
            Link(tr("Claude Code 使用要求", "Claude Code terms"),destination:URL(string:"https://code.claude.com/docs/en/legal-and-compliance")!)
        }.font(.callout)
    }
    var task:some View {
        VStack(alignment:.leading,spacing:14){
            Text(tr("在本机终端中自行启动已安装的 codex 或 claude，核对工作区、权限和费用后，手动粘贴以下任务。", "Start codex or claude in the local terminal. Check the workspace, permissions and costs, then paste this task.")).lineSpacing(3)
            TextEditor(text:$d.promptCopy).scrollContentBackground(.hidden).frame(height:128).padding(10).background(Color.canvas,in:RoundedRectangle(cornerRadius:10))
            if d.area == .write {
                Text(tr("命令示例", "Example")).font(.headline)
                Text(tr("paper-draft '这是待审阅的一句正文。'\npaper-draft --finish", "paper-draft 'A sentence for review.'\npaper-draft --finish")).font(.system(size:13,design:.monospaced)).textSelection(.enabled)
                Text(tr("接收仅限专用工具主动发送的正文。普通终端拥有本机文件权限，直接改盘只能保存后同步，无法拦截。", "Only paper-draft sends text for review. The shell can edit local files directly. The app detects those edits after the files change.")).foregroundStyle(.secondary)
            } else {Text(tr("记录写入后会自动出现在管理页。应用不会代替你发送指令。", "Saved notes appear in the library. You send the command yourself.")).foregroundStyle(.secondary)}
            policies
            HStack{
                Button(tr("仅复制", "Copy Only")){d.copy(d.promptCopy)}
                if d.area == .write && !d.inProgress {
                    Button(tr("仅开启接收", "Listen Only")){
                        d.route = .live;d.receive();dismiss();d.shell()
                    }.disabled(d.changed || d.dirty)
                }
                Spacer()
                Button(d.area == .write && d.phase != .listening ? tr("复制并开启草稿接收", "Copy & Listen"):tr("复制并新建终端", "Copy & Open Terminal")){
                    d.copy(d.promptCopy)
                    if d.area == .write && d.phase != .listening {d.route = .live;d.receive()}
                    dismiss(); d.shell(new:true)
                }.buttonStyle(Primary()).disabled((d.inProgress && d.phase != .listening) || (d.area == .write && (d.changed || d.dirty)))
            }
        }
    }
    var export:some View {
        VStack(alignment:.leading,spacing:16){
            Label(d.entry,systemImage:"doc.text").font(.headline)
            Text(tr("保存到工作区 exports 文件夹。源码 ZIP 包含 paper 目录下的全部可见文件，请检查其中是否有私密资料或未使用的旧模板。", "The exports folder stores your output. The source ZIP includes all visible files under paper. Check for private material and unused templates.")).foregroundStyle(.secondary).lineSpacing(3)
            if !d.pdfCurrent || d.dirty || d.inProgress || d.changed {
                Label(tr("请先保存正文、结束草稿并成功编译。", "Save your edits, finish the draft and compile first."),systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
            } else {Label(tr("当前稿件已编译，共 \(d.pdf?.pageCount ?? 0) 页", "Compiled · \(d.pdf?.pageCount ?? 0) pages"),systemImage:"checkmark.circle").foregroundStyle(Color.pine)}
            HStack{
                Button(tr("查看导出目录", "Open Exports")){NSWorkspace.shared.open(d.ws.file("exports"))}
                Spacer()
                Group {
                    Button(tr("源码 ZIP", "Source ZIP")){d.export(pdfOnly:false)}
                    Button(tr("导出 PDF", "Export PDF")){d.export(pdfOnly:true)}.buttonStyle(Primary())
                }.disabled(!d.pdfCurrent || d.dirty || d.inProgress || d.changed)
            }
        }
    }
}

