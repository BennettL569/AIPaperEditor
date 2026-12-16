import SwiftUI
import UniformTypeIdentifiers
import SwiftTerm

@MainActor final class Shell: Identifiable {
    let id = UUID()
    let view = LocalProcessTerminalView(frame:NSRect(x:0,y:0,width:900,height:220))
    init(space: Workspace, knowledgeRoot: URL) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let tools = Bundle.main.executableURL!.deletingLastPathComponent().path
        let paths = "\(tools):\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/Library/TeX/texbin:/usr/bin:/bin:/usr/sbin:/sbin"
        let env = ["HOME="+home,"USER="+NSUserName(),"LOGNAME="+NSUserName(),"SHELL=/bin/zsh","PATH="+paths,
                   "PAPER_DRAFT_INBOX="+space.file(".aipaper/inbox").path,
                   "PAPER_WORKSPACE="+space.url.path,"PAPER_KNOWLEDGE_HOME="+knowledgeRoot.path,
                   "TERM=xterm-256color","COLORTERM=truecolor","LANG=en_US.UTF-8","TMPDIR="+NSTemporaryDirectory()]
        view.configureNativeColors()
        view.font = .monospacedSystemFont(ofSize:13,weight:.regular)
        view.startProcess(executable:"/bin/zsh",args:["-il"],environment:env,currentDirectory:space.url.path)
    }
}

extension Desk {
    func shell(new:Bool = false) {
        if new || terminals.isEmpty {
            terminals.append(Shell(space:ws,knowledgeRoot:knowledgeRoot));shellIndex = terminals.count - 1
        }
        terminalVisible = true;showReplay = false
        Task {try? await Task.sleep(for:.milliseconds(160))
            if terminals.indices.contains(shellIndex) {
                let v = terminals[shellIndex].view;v.window?.makeFirstResponder(v)
            }
        }
    }
    func closeShell(_ i:Int) {
        guard terminals.indices.contains(i), confirm(tr("结束此终端？", "Close this terminal?"),tr("该标签中的进程可能会中断。", "Processes in this tab may stop."),tr("结束终端", "Close Terminal")) else {return}
        terminals.remove(at:i).view.terminate()
        shellIndex = max(0,terminals.count-1)
        if terminals.isEmpty { terminalVisible = false }
    }
    func confirm(_ title:String,_ text:String,_ action:String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title;alert.informativeText = text;alert.addButton(withTitle:action);alert.addButton(withTitle:tr("取消", "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }
    func change(_ space:Workspace,creating:Bool = false) {
        perform {
            try guardSwitch()
            if !terminals.isEmpty && !confirm(tr("切换工作区？", "Switch workspace?"),tr("现有终端会话将关闭。", "Current terminal sessions will close."),tr("继续", "Continue")) {return}
            if creating {try space.create()}
            guard (try? space.load(".aipaper/version")) == "1" else {throw Issue(tr("此目录尚未初始化。可先新建空工作区，再通过「导入」复制论文或资料。", "Create a workspace first, then import papers or files."))}
            let main = (try? space.load(".aipaper/entry")) ?? Workspace.main
            guard main.hasPrefix("paper/"),main.hasSuffix(".tex") else { throw Issue(tr("主入口必须是 paper 目录内的 .tex 文件。", "The main file must be a .tex file under paper.")) }
            _ = try space.load(main)
            buildTask?.cancel();compileID = UUID();compiling = false
            terminals.forEach{$0.view.terminate()};terminals = []; terminalVisible = false;console = "";showReplay = false
            ws = space; selecting = ""; undoSteps = [];activity = []; compileLog = ""
            try openContent()
            trusted = creating || space.url == Workspace.sample.url
            if !trusted {trusted = confirm(tr("信任并编译这份论文？", "Trust and compile this paper?"),tr("TeX 会处理文件中的指令。请只编译来源可信的工程。取消后仍可以查看源码。", "TeX processes instructions in project files. Only compile trusted projects. You can still view the source if you cancel."),tr("信任并编译", "Trust and Compile"))}
            schedule()
        }
    }
    func pickSpace(new:Bool) {
        if new {
            let p = NSSavePanel();p.title = tr("新建工作区文件夹", "New Workspace Folder");p.nameFieldStringValue = tr("我的论文", "My Paper");p.prompt = tr("创建", "Create")
            if p.runModal() == .OK, let url = p.url {change(Workspace(url:url),creating:true)}
        } else {
            let p = NSOpenPanel();p.canChooseDirectories = true;p.canChooseFiles = false;p.prompt = tr("打开", "Open")
            if p.runModal() == .OK, let url = p.url {
                let space = Workspace(url:url)
                if !FileManager.default.fileExists(atPath:space.file(".aipaper/version").path) {
                    if (try? FileManager.default.contentsOfDirectory(atPath:url.path).filter{$0 != ".DS_Store"}.isEmpty) == true {
                        if confirm(tr("初始化空文件夹？", "Initialize empty folder?"),tr("创建论文目录、README 和 AGENTS.md。", "Create the paper folders, README and AGENTS.md."),tr("初始化", "Initialize")) {change(space,creating:true)}
                    } else {
                        perform {
                            try guardSwitch()
                            let save = NSSavePanel()
                            save.title = tr("建立分类工作区副本", "Create Organized Copy")
                            save.directoryURL = url.deletingLastPathComponent()
                            save.nameFieldStringValue = url.lastPathComponent+tr(" · 论文工作区", " · Paper Workspace")
                            save.message = tr("源文件保持原位。复制可见文件并分类，保留论文依赖，忽略隐藏文件和符号链接。请在原目录之外选新位置。", "Visible files are copied and organized with paper dependencies intact. Hidden files and symbolic links are skipped. Choose a new location outside the source folder.")
                            save.prompt = tr("复制并整理", "Copy and Organize")
                            if save.runModal() == .OK, let target = save.url {
                                let organized = try Workspace.organize(from:url,to:target)
                                change(organized)
                                if ws.url == organized.url {log(tr("自动整理完成 · 详见 README.md", "Files organized · See README.md"))}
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
            p.prompt = template ? tr("复制模板", "Copy Template") : tr("复制并分类", "Copy and Organize")
            p.message = template ? tr("选择可信的模板文件夹（含 main.tex）或独立的 .tex 文件。原件不会改动。", "Select a trusted template folder containing main.tex or a standalone .tex file. Originals remain unchanged.") : tr("选择多份文件或工程目录，按类型复制到工作区。", "Choose files or folders to copy into the workspace by type.")
            guard p.runModal() == .OK else {return}
            if template && !confirm(tr("将此模板作为论文入口？", "Use this template as the main document?"),tr("应用会在 paper 下新建副本，保留原论文。编译 TeX 存在风险，请仅导入可信文件。", "A copy goes into paper. Your original stays intact. Only import TeX you trust."),tr("导入并信任", "Import and Trust")) {return}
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
            guard files.count < 1000 else {throw Issue(tr("单次导入请少于 1000 个文件。", "Import fewer than 1,000 files at a time."))}
            for file in files {
                let item = isDir ? root.appendingPathComponent(file) : root
                let rv = try item.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
                guard rv.isRegularFile == true, rv.isSymbolicLink != true else {continue}
                size += rv.fileSize ?? 0
                guard size <= 50_000_000 else {throw Issue(tr("单次导入上限为 50 MB。", "Each import is limited to 50 MB."))}
                let prefix = template ? String(folder) : (isDir ? "projects/"+root.lastPathComponent : Workspace.classify(item))
                let dest = prefix+"/"+file
                guard !fm.fileExists(atPath:try ws.safe(dest).path), !plan.contains(where:{$0.0.lowercased() == dest.lowercased()}) else {throw Issue(tr("出现同名文件 \(dest)，未覆盖。", "A file already exists at \(dest). Nothing was overwritten."))}
                plan.append((dest,try Data(contentsOf:item)))
            }
        }
        guard !plan.isEmpty else {throw Issue(tr("没有可导入的文件。", "No files available to import."))}
        let tex = plan.filter{$0.0.hasSuffix(".tex")}
        let newEntry = tex.first(where: {$0.0 == folder+"/main.tex"}) ?? tex.first(where:{String(decoding:$0.1,as:UTF8.self).contains("\\documentclass")}) ?? tex.first
        if template && (newEntry == nil || String(data:newEntry!.1,encoding:.utf8) == nil || newEntry!.1.count > 2_000_000) {throw Issue(tr("请选择含 UTF-8 主文件的模板。", "Choose a template with a UTF-8 main file."))}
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
        log(tr("分类导入 \(plan.count) 份文件，原件保留", "Imported \(plan.count) files. Originals preserved."))
    }
    func setMain(_ file:String) throws {
        try guardSwitch()
        guard file.hasPrefix("paper/"),file.hasSuffix(".tex") else {throw Issue(tr("入口必须是论文目录内的 .tex 文件。", "Select a .tex file under paper."))}
        let text = try ws.load(file)
        try ws.write(".aipaper/entry",file)
        entry = file;path = file;source = text;base = text;area = .write;trusted = true;page = 0;pdf = nil;undoSteps = []
        log(tr("主文件已设为 ", "Main file set to ")+file); schedule()
    }
    func export(pdfOnly:Bool, reveal:Bool = true) {
        perform {
            try guardSwitch()
            guard pdfCurrent, let data = pdf?.dataRepresentation() else {throw Issue(tr("请先完成编译。", "Compile the paper first."))}
            let folder = try ws.safe("exports")
            let dest = folder.appendingPathComponent("paper-"+String(UUID().uuidString.prefix(6))+(pdfOnly ? ".pdf" : ".zip"))
            if pdfOnly {try data.write(to:dest, options:.withoutOverwriting)}
            else {
                let task = Process();task.executableURL = URL(fileURLWithPath:"/usr/bin/zip")
                task.arguments = ["-q",dest.path]+ws.list("paper")
                task.currentDirectoryURL = ws.url
                try task.run();task.waitUntilExit()
                if task.terminationStatus != 0 {throw Issue(tr("打包失败。", "Could not create the ZIP archive."))}
            }
            refresh();log(tr("已导出 ", "Exported ")+dest.lastPathComponent);sheet = nil
            if reveal {NSWorkspace.shared.activateFileViewerSelecting([dest])}
        }
    }
    func saveNote() {
        perform {
            let name = noteName.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !name.isEmpty else {throw Issue(tr("请填写标题", "Enter a title."))}
            let folder = area == .code ? "research/projects" : area == .data ? "research/experiments" : "research/ideas"
            let path = folder+"/"+String(UUID().uuidString.prefix(8))+".md"
            let text = "# "+name+"\n\n"+noteText
            try ws.write(path,text)
            undoSteps.append([UndoFile(path:path,old:nil,after:Data(text.utf8))])
            log(tr("新建研究记录  ", "Created research note ·")+name);refresh();selecting = path;sheet = nil
        }
    }
}

