import SwiftUI
import Combine

extension Color {
    static let pine = Color(nsColor: NSColor(name:nil) { a in
        a.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? NSColor(srgbRed:0.31,green:0.86,blue:0.71,alpha:1) : NSColor(srgbRed:0.015,green:0.40,blue:0.335,alpha:1)
    })
    static let paper = Color(nsColor:.textBackgroundColor)
    static let panel = Color(nsColor:.windowBackgroundColor)
    static let buttonGreen = Color(red:0.015,green:0.40,blue:0.335)
}
struct Primary: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.medium)).padding(.horizontal,13).frame(height:31)
            .foregroundStyle(.white).background(Color.buttonGreen.opacity(configuration.isPressed ? 0.72 : 1),in:RoundedRectangle(cornerRadius:8)).opacity(enabled ? 1:0.4)
    }
}
struct IconAction: View {
    let symbol:String
    let label:String
    var on = false
    let action: () -> Void
    init(_ symbol:String,_ label:String,_ on:Bool = false, action:@escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.on = on; self.action = action
    }
    var body: some View {
        Button(action:action){Image(systemName:symbol).font(.system(size:15,weight:.medium)).frame(width:30,height:30).background(on ? Color.pine.opacity(0.11) : .clear,in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())}
            .buttonStyle(.plain).foregroundStyle(on ? Color.pine : .secondary).help(label).accessibilityLabel(label)
    }
}
struct Mark: View {
    var body: some View {
        Image(systemName:"text.page.fill").font(.system(size:19,weight:.medium)).foregroundStyle(.white)
            .frame(width:35,height:35).background(Color.buttonGreen.gradient,in:RoundedRectangle(cornerRadius:10))
    }
}
@MainActor final class CloseGuard: NSObject, NSApplicationDelegate {
    weak var desk: Desk?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool {true}
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if let desk, (desk.dirty || desk.inProgress || !desk.terminals.isEmpty),
           !desk.confirm("退出 AIPaperEditor？","未保存的编辑、草稿和正在运行的终端将关闭。","退出") {return .terminateCancel}
        desk?.endInbox()
        desk?.terminals.forEach{$0.view.terminate()}
        return .terminateNow
    }
}
@main struct PaperApp: App {
    @NSApplicationDelegateAdaptor(CloseGuard.self) var guardDelegate
    @State var desk = Desk()
    var body: some Scene {
        Window("AIPaperEditor",id:"paper"){
            Root(d:desk)
                .frame(minWidth:1030,minHeight:660)
                .tint(Color.pine)
                .onAppear {guardDelegate.desk = desk;NSApp.setActivationPolicy(.regular);NSApp.activate(ignoringOtherApps:true);desk.schedule()}
        }
        .defaultSize(width:1470,height:875)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("新建工作区"){desk.pickSpace(new:true)}.keyboardShortcut("n")
                Button("打开工作区…"){desk.pickSpace(new:false)}.keyboardShortcut("o")
                Button("导入论文模板…"){desk.pickImport(template:true)}
            }
            CommandGroup(replacing:.saveItem) {
                Button("保存"){desk.save()}.keyboardShortcut("s")
                Button("编译"){desk.schedule()}.keyboardShortcut("b")
                Button("导出…"){desk.sheet = .export}.keyboardShortcut("e",modifiers:[.command,.shift])
            }
            CommandGroup(replacing:.appSettings) {Button("模型设置…"){desk.sheet = .settings}.keyboardShortcut(",")}
            CommandMenu("工作区"){
                Button("切换终端"){desk.terminalVisible ? (desk.terminalVisible = false) : desk.shell()}.keyboardShortcut("\u{60}",modifiers:.control)
                Button("新建终端"){desk.shell(new:true)}.keyboardShortcut("t",modifiers:[.command,.shift])
                Button("显示或隐藏写作助手"){desk.showAgent.toggle()}.keyboardShortcut("i",modifiers:[.command,.option])
            }
        }
    }
}

struct Root: View {
    @Bindable var d:Desk
    let tick = Timer.publish(every:0.18,on:.main,in:.common).autoconnect()
    var body: some View {
        VStack(spacing:0){
            HStack(spacing:0) {
                if d.showSidebar {Side(d:d).frame(width:211);Divider()}
                VStack(spacing:0) {
                    toolbar
                    Divider()
                    VSplitView {
                        HStack(spacing:0) {
                            if d.area == .write {
                                Writer(d:d)
                                if d.showAgent {Divider();AssistantView(d:d).frame(minWidth:250,idealWidth:288,maxWidth:305)}
                            } else {Library(d:d)}
                        }.frame(minHeight:326,maxHeight:.infinity)
                        if d.terminalVisible {Bottom(d:d).frame(minHeight:145,idealHeight:214,maxHeight:275)}
                    }
                    Divider()
                    status
                }
                .background(Color.paper)
            }
        }
        .background(Color.panel)
        .onReceive(tick){ _ in d.pulse() }
        .sheet(item:$d.sheet){panel in Dialog(d:d,panel:panel)}
        .alert("AIPaperEditor",isPresented:Binding(get:{d.message != nil},set:{if !$0 {d.message = nil}})) {Button("知道了"){d.message = nil}} message:{Text(d.message ?? "")}
    }
    var toolbar:some View {
        HStack(spacing:9) {
            IconAction("sidebar.left","侧边栏"){d.showSidebar.toggle()}
            if d.area == .write {
                Text(d.title).font(.system(size:15,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                if d.dirty {Circle().fill(.orange).frame(width:7,height:7)}
                Spacer()
                Picker("视图",selection:$d.mode){ForEach(Layout.allCases,id:\.self){Text($0.rawValue).tag($0)}}.labelsHidden().pickerStyle(.segmented).frame(width:172)
                Spacer()
                IconAction("play.fill","重新编译  ⌘B"){
                    if !d.trusted { d.trusted = d.confirm("信任并编译工程？","只编译来源可信的 TeX 文件。","信任") }
                    d.schedule()
                }
                IconAction("square.and.arrow.down","保存  ⌘S"){d.save()}.disabled(d.inProgress)
            } else {Text(d.area.rawValue).font(.headline);Spacer()}
            IconAction("terminal","终端  ⌃\u{60}",d.terminalVisible){if d.terminalVisible {d.terminalVisible = false} else {d.shell()}}
            if d.area == .write {IconAction("sidebar.right","写作助手",d.showAgent){d.showAgent.toggle()}}
            Divider().frame(height:20)
            Button {d.sheet = .export} label:{Label("导出",systemImage:"square.and.arrow.up")}.buttonStyle(Primary())
        }.padding(.horizontal,15).frame(height:56)
    }
    var status:some View {
        HStack(spacing:14){
            Button{d.sheet = .log}label:{
                Label(!d.trusted ? "未授权编译" : d.compiling ? "正在排版" : d.buildError ? "编译出错 · 查看日志" : d.outdated ? "等待更新" : "编译成功",systemImage:d.buildError ? "exclamationmark.triangle":"checkmark.circle")
            }.buttonStyle(.plain).foregroundStyle(d.buildError ? Color.orange : .pine)
            Text(d.engine)
            Text(d.changed ? "外部修改待处理" : d.dirty ? "未保存" : "已保存")
            Spacer()
            if d.inProgress {Button("查看当前任务"){d.area = .write;d.showAgent = true}}
            Text("\(d.source.count) 字符").monospacedDigit()
            Text("UTF-8")
            Button{NSWorkspace.shared.open(d.ws.url)}label:{Label("在 Finder 中打开",systemImage:"folder")}.buttonStyle(.plain)
        }.font(.system(size:12)).foregroundStyle(.secondary).padding(.horizontal,17).frame(height:31).background(Color.panel.opacity(0.65))
    }
}

struct Side: View {
    @Bindable var d: Desk
    func item(_ name:String,_ symbol:String,_ active:Bool,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack(spacing:10){
                Image(systemName:symbol).frame(width:18)
                Text(name).font(.system(size:13,weight:active ? .semibold:.regular)).lineLimit(1)
                Spacer()
            }.padding(.horizontal,10).frame(height:35)
                .background(active ? Color.pine.opacity(0.11) : .clear,in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(active ? Color.pine:.primary)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            Menu {
                Button("新建工作区…"){d.pickSpace(new:true)}
                Button("打开工作区…"){d.pickSpace(new:false)}
                Button("打开示例论文"){d.change(.sample)}
                Divider()
                Button("导入资料…"){d.pickImport(template:false)}
                Button("导入 LaTeX 模板…"){d.pickImport(template:true)}
                Button("在 Finder 中显示"){NSWorkspace.shared.open(d.ws.url)}
            }label:{
                HStack(spacing:9){
                    Mark()
                    VStack(alignment:.leading,spacing:3) {
                        Text(d.ws.name).font(.system(size:14,weight:.semibold)).lineLimit(1)
                        Text(d.ws.url == Workspace.sample.url ? "示例工作区":"本地工作区").font(.system(size:11)).foregroundStyle(.secondary)
                    };Spacer();Image(systemName:"chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).padding(.horizontal,6).frame(height:56)
            Divider().padding(.bottom,9)
            ScrollView {
                VStack(alignment:.leading,spacing:3){
                    ForEach(Area.allCases){a in item(a.rawValue,a.symbol,d.area == a){
                        if d.phase == .writing && d.flow == "research" {return}
                        d.area = a; d.selecting = "";d.answer = ""
                    }}
                    Divider().padding(.vertical,12)
                    Text("论文章节").font(.system(size:12,weight:.medium)).foregroundStyle(.secondary).padding(.horizontal,10).padding(.bottom,6)
                    ForEach(Array(d.chapters.enumerated()),id:\.element){idx,f in
                        item(Document(path:f,body:d.notes[f] ?? "").title,"\(min(idx+1,50)).circle",d.path == f && d.area == .write){d.open(f)}
                    }
                    item((d.entry as NSString).lastPathComponent,"doc.badge.gearshape",d.path == d.entry && d.area == .write){d.open(d.entry)}
                }
            }
            Spacer(minLength:0)
            item("导入模板","square.and.arrow.down",false){d.pickImport(template:true)}
            item("模型与设置","gearshape",false){d.sheet = .settings}
        }.padding(.horizontal,12).padding(.bottom,12).background(Color.panel)
    }
}

