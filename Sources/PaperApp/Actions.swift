import SwiftUI
import UniformTypeIdentifiers
import SwiftTerm

@MainActor final class Shell: Identifiable {
    let id = UUID()
    let view = LocalProcessTerminalView(frame:NSRect(x:0,y:0,width:900,height:220))
    init(space: Workspace) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let tools = Bundle.main.executableURL!.deletingLastPathComponent().path
        let paths = "\(tools):\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/Library/TeX/texbin:/usr/bin:/bin:/usr/sbin:/sbin"
        let env = ["HOME="+home,"USER="+NSUserName(),"LOGNAME="+NSUserName(),"SHELL=/bin/zsh","PATH="+paths,
                   "PAPER_DRAFT_INBOX="+space.file(".aipaper/inbox").path,"TERM=xterm-256color","COLORTERM=truecolor","LANG=en_US.UTF-8","TMPDIR="+NSTemporaryDirectory()]
        view.nativeBackgroundColor = NSColor(srgbRed:0.082,green:0.13,blue:0.172,alpha:1)
        view.nativeForegroundColor = NSColor(white:0.94,alpha:1)
        view.font = .monospacedSystemFont(ofSize:13,weight:.regular)
        view.startProcess(executable:"/bin/zsh",args:["-il"],environment:env,currentDirectory:space.url.path)
    }
}

extension Desk {
    func shell(new:Bool = false) {
        if new || terminals.isEmpty {
            terminals.append(Shell(space:ws));shellIndex = terminals.count - 1
        }
        terminalVisible = true;showReplay = false
        Task {try? await Task.sleep(for:.milliseconds(160))
            if terminals.indices.contains(shellIndex) {
                let v = terminals[shellIndex].view;v.window?.makeFirstResponder(v)
            }
        }
    }
    func closeShell(_ i:Int) {
        guard terminals.indices.contains(i), confirm("结束此终端？","该标签中的进程可能会中断。","结束终端") else {return}
        terminals.remove(at:i).view.terminate()
        shellIndex = max(0,terminals.count-1)
        if terminals.isEmpty { terminalVisible = false }
    }
    func confirm(_ title:String,_ text:String,_ action:String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title;alert.informativeText = text;alert.addButton(withTitle:action);alert.addButton(withTitle:"取消")
        return alert.runModal() == .alertFirstButtonReturn
    }
    func change(_ space:Workspace,creating:Bool = false) {
        perform {
            try guardSwitch()
            if !terminals.isEmpty && !confirm("切换工作区？","现有终端会话将关闭。","继续") {return}
            if creating {try space.create()}
            guard (try? space.load(".aipaper/version")) == "1" else {throw Issue("此目录尚未初始化。可先新建空工作区，再通过「导入」复制论文或资料。")}
            let main = (try? space.load(".aipaper/entry")) ?? Workspace.main
            guard main.hasPrefix("paper/"),main.hasSuffix(".tex") else { throw Issue("主入口必须是 paper 目录内的 .tex 文件。") }
            _ = try space.load(main)
            buildTask?.cancel();compileID = UUID();compiling = false
            terminals.forEach{$0.view.terminate()};terminals = []; terminalVisible = false;console = "";showReplay = false
            ws = space; selecting = ""; undoSteps = [];activity = []; compileLog = ""
            try openContent()
            trusted = creating || space.url == Workspace.sample.url
            if !trusted {trusted = confirm("信任并编译这份论文？","TeX 会处理文件中的指令。请只编译来源可信的工程。取消后仍可以查看源码。","信任并编译")}
            schedule()
        }
    }
    func pickSpace(new:Bool) {
        if new {
            let p = NSSavePanel();p.title = "新建工作区文件夹";p.nameFieldStringValue = "我的论文";p.prompt = "创建"
            if p.runModal() == .OK, let url = p.url {change(Workspace(url:url),creating:true)}
        } else {
            let p = NSOpenPanel();p.canChooseDirectories = true;p.canChooseFiles = false;p.prompt = "打开"
            if p.runModal() == .OK, let url = p.url {
                let space = Workspace(url:url)
                if !FileManager.default.fileExists(atPath:space.file(".aipaper/version").path) {
                    if (try? FileManager.default.contentsOfDirectory(atPath:url.path).filter{$0 != ".DS_Store"}.isEmpty) == true {
                        if confirm("初始化空文件夹？","创建论文目录、README 和 AGENTS.md。","初始化") {change(space,creating:true)}
                    } else {
                        perform {
                            try guardSwitch()
                            let save = NSSavePanel()
                            save.title = "建立分类工作区副本"
                            save.directoryURL = url.deletingLastPathComponent()
                            save.nameFieldStringValue = url.lastPathComponent+" · 论文工作区"
                            save.message = "源文件保持原位。复制可见文件并分类，保留论文依赖，忽略隐藏文件和符号链接。请在原目录之外选新位置。"
                            save.prompt = "复制并整理"
                            if save.runModal() == .OK, let target = save.url {
                                let organized = try Workspace.organize(from:url,to:target)
                                change(organized)
                                if ws.url == organized.url {log("自动整理完成 · 详见 README.md")}
                            }
                        }
                    }
                } else {change(space)}
            }
        }
    }
    func pickImport(template:Bool) {
        perform {
            try guardSwitch()
            let p = NSOpenPanel();p.allowsMultipleSelection = !template;p.canChooseDirectories = true;p.canChooseFiles = true
            p.prompt = template ? "复制模板" : "复制并分类"
            p.message = template ? "选择可信的模板文件夹（含 main.tex）或独立的 .tex 文件。原件不会改动。" : "选择多份文件或工程目录，按类型复制到工作区。"
            guard p.runModal() == .OK else {return}
            if template && !confirm("将此模板作为论文入口？","Demo 会在 paper 下新建副本，保留原论文。编译 TeX 存在风险，请仅导入可信文件。","导入并信任") {return}
            try importFiles(p.urls,template:template)
        }
    }
    func importFiles(_ input:[URL],template:Bool) throws {
        let fm = FileManager.default
        var plan = [(String,Data)]()
        let folder = "paper/template-"+UUID().uuidString.prefix(6)
        var size = 0
        for url in input {
            let root = url.resolvingSymlinksInPath()
            let isDir = try root.resourceValues(forKeys:[.isDirectoryKey]).isDirectory == true
            let files = isDir ? Workspace(url:root).list() : [root.lastPathComponent]
            guard files.count < 1000 else {throw Issue("单次导入请少于 1000 个文件。")}
            for file in files {
                let item = isDir ? root.appendingPathComponent(file) : root
                let rv = try item.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
                guard rv.isRegularFile == true, rv.isSymbolicLink != true else {continue}
                size += rv.fileSize ?? 0
                guard size <= 50_000_000 else {throw Issue("Demo 单次导入上限为 50 MB。")}
                let prefix = template ? String(folder) : (isDir ? "projects/"+root.lastPathComponent : Workspace.classify(item))
                let dest = prefix+"/"+file
                guard !fm.fileExists(atPath:try ws.safe(dest).path), !plan.contains(where:{$0.0.lowercased() == dest.lowercased()}) else {throw Issue("出现同名文件 \(dest)，未覆盖。")}
                plan.append((dest,try Data(contentsOf:item)))
            }
        }
        guard !plan.isEmpty else {throw Issue("没有可导入的文件。")}
        let tex = plan.filter{$0.0.hasSuffix(".tex")}
        let newEntry = tex.first(where: {$0.0 == folder+"/main.tex"}) ?? tex.first(where:{String(decoding:$0.1,as:UTF8.self).contains("\\documentclass")}) ?? tex.first
        if template && (newEntry == nil || String(data:newEntry!.1,encoding:.utf8) == nil || newEntry!.1.count > 2_000_000) {throw Issue("请选择含 UTF-8 主文件的模板。")}
        var records = [UndoFile]()
        do {
            for (file,data) in plan {
                let dest = try ws.safe(file)
                try fm.createDirectory(at:dest.deletingLastPathComponent(),withIntermediateDirectories:true)
                try data.write(to:dest,options:.withoutOverwriting)
                records.append(UndoFile(path:file,old:nil,after:data))
            }
        } catch {for record in records {try? fm.removeItem(at:ws.file(record.path))};throw error}
        refresh()
        if template,let newEntry {
            try setMain(newEntry.0)
        } else {
            undoSteps.append(records);area = .files
        }
        log("分类导入 \(plan.count) 份文件，原件保留")
    }
    func setMain(_ file:String) throws {
        try guardSwitch()
        guard file.hasPrefix("paper/"),file.hasSuffix(".tex") else {throw Issue("入口必须是论文目录内的 .tex 文件。")}
        let text = try ws.load(file)
        try ws.write(".aipaper/entry",file)
        entry = file;path = file;source = text;base = text;area = .write;trusted = true;page = 0;pdf = nil;undoSteps = []
        log("主文件已设为 "+file); schedule()
    }
    func export(pdfOnly:Bool, reveal:Bool = true) {
        perform {
            try guardSwitch()
            guard pdfCurrent, let data = pdf?.dataRepresentation() else {throw Issue("请先完成编译。")}
            let folder = try ws.safe("exports")
            let dest = folder.appendingPathComponent("paper-"+String(UUID().uuidString.prefix(6))+(pdfOnly ? ".pdf" : ".zip"))
            if pdfOnly {try data.write(to:dest, options:.withoutOverwriting)}
            else {
                let task = Process();task.executableURL = URL(fileURLWithPath:"/usr/bin/zip")
                task.arguments = ["-q",dest.path]+ws.list("paper")
                task.currentDirectoryURL = ws.url
                try task.run();task.waitUntilExit()
                if task.terminationStatus != 0 {throw Issue("打包失败。")}
            }
            refresh();log("已导出 "+dest.lastPathComponent);sheet = nil
            if reveal {NSWorkspace.shared.activateFileViewerSelecting([dest])}
        }
    }
    func saveNote() {
        perform {
            let name = noteName.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !name.isEmpty else {throw Issue("请填写标题")}
            let folder = area == .code ? "research/projects" : area == .data ? "research/experiments" : "research/ideas"
            let path = folder+"/"+String(UUID().uuidString.prefix(8))+".md"
            let text = "# "+name+"\n\n"+noteText
            try ws.write(path,text)
            undoSteps.append([UndoFile(path:path,old:nil,after:Data(text.utf8))])
            log("新建研究记录  "+name);refresh();selecting = path;sheet = nil
        }
    }
}

