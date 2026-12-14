import SwiftUI

struct Dialog:View {
    @Bindable var d:Desk
    let panel:Panel
    @Environment(\.dismiss) var dismiss
    var title:String {
        switch panel {
        case .settings: "模型与设置"
        case .export: "导出论文"
        case .task: "准备终端任务"
        case .api: "核对发送内容"
        case .note: "新增研究记录"
        case .log: "编译日志"
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack{
                Text(title).font(.title2.bold()); Spacer()
                IconAction("xmark.circle.fill","关闭"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            Divider()
            switch panel {
            case .settings: settings
            case .export: export
            case .task: task
            case .api:
                Text("\(d.profile.model) · \(d.profile.url?.host ?? "")").font(.headline)
                Text("下方文字会发往所选服务，可能产生费用。请先移除敏感内容。").foregroundStyle(.secondary)
                TextEditor(text:$d.pending).font(.system(size:13,design:.monospaced)).frame(height:255).padding(10).background(Color.paper,in:RoundedRectangle(cornerRadius:10))
                HStack {Spacer();Button("取消"){dismiss()};Button("确认发送"){d.approveAPI()}.buttonStyle(Primary()).disabled(d.pending.isEmpty)}
            case .note:
                TextField("标题",text:$d.noteName).textFieldStyle(.roundedBorder)
                TextEditor(text:$d.noteText).frame(height:220).padding(10).background(Color.paper,in:RoundedRectangle(cornerRadius:9))
                HStack {Spacer();Button("保存为 Markdown"){d.saveNote()}.buttonStyle(Primary()).disabled(d.noteName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
            case .log:
                Text(d.entry+" · "+d.engine).foregroundStyle(.secondary)
                ScrollView {Text(d.compileLog.isEmpty ? "暂无日志":d.compileLog).textSelection(.enabled).font(.system(size:12,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading)}.frame(height:370)
            }
        }.padding(25).frame(width:panel == .log ? 695:540).tint(Color.pine)
    }
    var settings:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("内置 Agent").font(.headline)
            Picker("接口",selection:$d.profile.provider){
                ForEach(Provider.allCases,id:\.self){Text($0.rawValue).tag($0)}
            }.labelsHidden().pickerStyle(.segmented)
            .onChange(of:d.profile.provider){_,_ in d.profile.key = "";d.profile.model = ""}
            if d.profile.provider == .custom {
                TextField("Base URL，例如 https://example.com/v1",text:$d.profile.base)
                    .onChange(of:d.profile.base){_,_ in d.profile.key = ""}
                Text("使用 Chat Completions 流式协议。仅本机地址支持 HTTP。").font(.caption).foregroundStyle(.secondary)
            } else {Text(d.profile.url?.absoluteString ?? "").font(.callout).foregroundStyle(.secondary)}
            TextField("模型名称",text:$d.profile.model)
            SecureField("API Key",text:$d.profile.key)
            Text("密钥只在本次运行中有效，不写入磁盘，也不传给终端。更换地址或协议时会清空密钥。").font(.caption).foregroundStyle(.secondary)
            Divider()
            Picker("LaTeX 引擎",selection:$d.engine){ForEach(["XeLaTeX","LuaLaTeX","pdfLaTeX"],id:\.self){Text($0)}}
                .onChange(of:d.engine){_,e in d.perform{try d.ws.write(".aipaper/engine",e);d.schedule()}}
            Text("终端中的 CLI 使用各自的登录与计费方式。本应用不托管登录，不代表其提供商。").font(.callout).foregroundStyle(.secondary)
            policies
            HStack{Button("清空密钥"){d.profile.key = ""};Spacer();Button("完成"){dismiss()}.buttonStyle(Primary())}
        }.textFieldStyle(.roundedBorder)
    }
    var policies:some View {
        HStack(spacing:18){
            Link("Codex 认证说明",destination:URL(string:"https://developers.openai.com/codex/auth/")!)
            Link("Claude Code 使用要求",destination:URL(string:"https://code.claude.com/docs/en/legal-and-compliance")!)
        }.font(.callout)
    }
    var task:some View {
        VStack(alignment:.leading,spacing:14){
            Text("在本机终端中自行启动已安装的 codex 或 claude，核对工作区、权限和费用后，手动粘贴以下任务。").lineSpacing(3)
            TextEditor(text:$d.promptCopy).frame(height:128).padding(10).background(Color.paper,in:RoundedRectangle(cornerRadius:10))
            if d.area == .write {
                Text("命令示例").font(.headline)
                Text("paper-draft '这是待审阅的一句正文。'\npaper-draft --finish").font(.system(size:13,design:.monospaced)).textSelection(.enabled)
                Text("接收仅限专用工具主动发送的正文。普通终端拥有本机文件权限，直接改盘只能保存后同步，无法拦截。").foregroundStyle(.secondary)
            } else {Text("记录写入后会自动出现在管理页。应用不会代替你发送指令。").foregroundStyle(.secondary)}
            policies
            HStack{
                Button("仅复制"){d.copy(d.promptCopy)}
                if d.area == .write && !d.inProgress {
                    Button("仅开启接收"){
                        d.route = .live;d.receive();dismiss();d.shell()
                    }.disabled(d.changed || d.dirty)
                }
                Spacer()
                Button(d.area == .write && d.phase != .listening ? "复制并开启草稿接收":"复制并新建终端"){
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
            Text("保存到工作区 exports 文件夹。源码 ZIP 包含 paper 目录下的全部可见文件，请检查其中是否有私密资料或未使用的旧模板。").foregroundStyle(.secondary).lineSpacing(3)
            if !d.pdfCurrent || d.dirty || d.inProgress || d.changed {
                Label("请先保存正文、结束草稿并成功编译。",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
            } else {Label("当前稿件已编译，共 \(d.pdf?.pageCount ?? 0) 页",systemImage:"checkmark.circle").foregroundStyle(Color.pine)}
            HStack{
                Button("查看导出目录"){NSWorkspace.shared.open(d.ws.file("exports"))}
                Spacer()
                Group {
                    Button("源码 ZIP"){d.export(pdfOnly:false)}
                    Button("导出 PDF"){d.export(pdfOnly:true)}.buttonStyle(Primary())
                }.disabled(!d.pdfCurrent || d.dirty || d.inProgress || d.changed)
            }
        }
    }
}

