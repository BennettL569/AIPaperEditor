import SwiftUI
import Charts

struct Library:View {
    @Bindable var d:Desk
    @State private var search = ""
    var body: some View {
        VStack(spacing:0){
            switch d.area {
            case .files: files
            case .history: history
            default: research
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    func heading(_ title:String,_ note:String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.system(size:22,weight:.semibold))
            Text(note).foregroundStyle(.secondary).font(.callout)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var files:some View {
        VStack(spacing:16) {
            HStack{
                heading(d.ws.name,"\(d.paths.count) 个文件 · 复制导入后按类型归档")
                TextField("过滤文件",text:$search).textFieldStyle(.roundedBorder).frame(width:180)
                Button("导入资料"){d.pickImport(template:false)}.buttonStyle(Primary())
            }
            List(d.paths.filter{search.isEmpty || $0.localizedCaseInsensitiveContains(search)},id:\.self){path in
                HStack{
                    Image(systemName:path.hasSuffix(".tex") ? "doc.text":"doc").foregroundStyle(Color.pine)
                    Text(path).font(.system(size:13,design:.monospaced)).textSelection(.enabled)
                    Spacer()
                    if path == d.entry {Text("主入口").foregroundStyle(Color.pine)}
                    if path.hasSuffix(".tex") && path.hasPrefix("paper/") {
                        if path != d.entry {
                            Button("设为入口"){
                                if d.confirm("切换并编译主文件？","仅运行可信的 LaTeX。切换入口将清空本次撤销栈。","信任并切换") { d.perform{try d.setMain(path)} }
                            }
                        }
                        Button("编辑"){d.open(path)}
                    }
                    IconAction("folder","在 Finder 中查看"){NSWorkspace.shared.activateFileViewerSelecting([d.ws.file(path)])}
                }.padding(.vertical,2)
            }.listStyle(.inset)
        }.padding(24)
    }
    var history:some View {
        VStack(spacing:16){
            HStack{
                heading("最近操作","记录当前会话中的保存、导入、写作和外部修改")
                Button("撤销上次保存或导入"){d.undo()}.disabled(d.undoSteps.isEmpty)
                Button("查看备份"){NSWorkspace.shared.open(d.ws.file(".aipaper/backup"))}
            }
            List(d.activity){event in
                HStack(spacing:16) {
                    Image(systemName:"circle.fill").font(.system(size:7)).foregroundStyle(Color.pine)
                    Text(event.time,style:.time).monospacedDigit().foregroundStyle(.secondary)
                    Text(event.text)
                }.padding(.vertical,8)
            }.listStyle(.inset)
        }.padding(24)
    }
    var summary:String {
        switch d.area {
        case .code:"查看脚本与依赖，识别时不会执行工程代码。"
        case .data:"核对实验指标，将原始结果作为论文证据。"
        default:"整理研究主张、验证依据和仍需完成的实验。"
        }
    }
    var research:some View {
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:16){
                heading(d.area.rawValue,summary).padding(.horizontal,7)
                ScrollView {
                    VStack(spacing:6){
                        ForEach(d.materials,id:\.self){file in
                            Button {
                                d.selecting = file;d.answer = ""
                            }label:{
                                HStack{
                                    Image(systemName:d.area.symbol).foregroundStyle(Color.pine)
                                    VStack(alignment:.leading,spacing:5){
                                        Text(Document(path:file,body:d.notes[file] ?? "").title).fontWeight(.medium).lineLimit(2)
                                        Text((file as NSString).deletingLastPathComponent).font(.caption).foregroundStyle(.secondary)
                                    };Spacer()
                                }.padding(12).background(file == d.activeMaterial ? Color.pine.opacity(0.1):Color.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(d.phase == .writing)
                        }
                    }
                }
                Divider()
                Button {
                    if d.area == .idea {d.noteName = "";d.noteText = "";d.sheet = .note}
                    else {d.pickImport(template:false)}
                }label:{Label(d.area == .idea ? "新增创新点":"导入文件",systemImage:"plus.circle")}.buttonStyle(.plain).foregroundStyle(Color.pine).padding(8)
            }.padding(17).frame(width:254).background(Color.panel.opacity(0.54))
            Divider()
            if let file = d.activeMaterial {
                ScrollView {
                    VStack(alignment:.leading,spacing:21) {
                        HStack{
                            heading(Document(path:file,body:d.notes[file] ?? "").title,file)
                            Button("在 Finder 中显示"){NSWorkspace.shared.activateFileViewerSelecting([d.ws.file(file)])}
                            Button("引用并写作"){d.reference(file)}.buttonStyle(Primary()).disabled(d.inProgress)
                        }
                        Divider()
                        if file.hasSuffix(".csv") {
                            DataView(text:d.notes[file] ?? "").id(file)
                        } else {
                            Text(d.notes[file] ?? "该格式仅支持在 Finder 中查看。").font(d.area == .code ? .system(size:14,design:.monospaced):.system(size:15)).lineSpacing(6).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(20).background(Color.panel,in:RoundedRectangle(cornerRadius:12))
                        }
                        HStack{
                            Text("资料识别").font(.headline)
                            Spacer()
                            Button("本地刷新"){d.analyze(false)}
                            Button("内置 AI 刷新"){d.analyze(true)}
                            Button("交给终端…"){d.promptCopy = d.guide;d.sheet = .task}
                        }.disabled(d.inProgress)
                        if !d.answer.isEmpty {
                            Text(d.answer).textSelection(.enabled).lineSpacing(5).frame(maxWidth:.infinity,alignment:.leading).padding(15).background(Color.pine.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
                            Button("保存为研究记录"){d.noteName = (file as NSString).lastPathComponent+" 分析";d.noteText = d.answer+"\n\n来源 "+file;d.sheet = .note}.disabled(d.inProgress)
                        } else {Text("本地刷新仅解析文件。AI 刷新使用你的 API，发送前可检查资料。").foregroundStyle(.secondary)}
                        if d.inProgress && d.flow == "research" {Button("停止识别"){d.discard()}}
                    }.padding(28)
                }.frame(maxWidth:.infinity)
            } else {
                ContentUnavailableView("尚无\(d.area.rawValue)",systemImage:d.area.symbol,description:Text("先从左侧添加资料。"))
            }
        }
    }
}
struct DataView:View {
    let text:String
    var rows:[[String]] {text.split(whereSeparator:\.isNewline).prefix(12).map{$0.split(separator:",",omittingEmptySubsequences:false).prefix(6).map(String.init)}}
    @State var metric = 1
    var body:some View {
        let grid = rows
        if let headers = grid.first, headers.count > 1 {
            HStack{
                Text("实验对比").font(.headline)
                Spacer()
                Picker("指标",selection:$metric){
                    ForEach(1..<headers.count,id:\.self){Text(headers[$0]).tag($0)}
                }.labelsHidden().frame(width:110)
            }
            Chart(1..<grid.count,id:\.self) { i in
                if grid[i].indices.contains(metric), let v = Double(grid[i][metric]) {
                    BarMark(x:.value("组别",grid[i][0]),y:.value("指标",v),width:.ratio(0.48))
                        .foregroundStyle(i == 1 ? Color.secondary.opacity(0.45) : Color.pine)
                        .cornerRadius(5).annotation(position:.top){Text(grid[i][metric]).fontWeight(.medium).monospacedDigit()}
                }
            }.frame(height:175).padding(.top,16)
            Grid(horizontalSpacing:26,verticalSpacing:10){
                ForEach(grid.indices,id:\.self){i in
                    GridRow{ForEach(grid[i].indices,id:\.self){j in
                        Text(grid[i][j]).fontWeight(i == 0 ? .semibold:.regular).monospacedDigit().frame(maxWidth:.infinity,alignment:.leading)
                    }}
                    if i == 0 {Divider()}
                }
            }.padding(16).background(Color.panel,in:RoundedRectangle(cornerRadius:10))
        } else {Text(text).textSelection(.enabled)}
    }
}

