import Foundation

extension Workspace {
    /// Stage an entire import before making the workspace visible. Never touch the input directory.
    static func organize(from origin: URL, to destination: URL) throws -> Workspace {
        let fm = FileManager.default
        let src = Workspace(url:origin.resolvingSymlinksInPath())
        let out = destination.standardizedFileURL
        guard !fm.fileExists(atPath:out.path),
              !out.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents.starts(with:src.url.pathComponents)
        else {throw Issue(tr("请选择原目录以外的新位置。", "Choose a new location outside the original folder."))}
        let files = src.list()
        guard !files.isEmpty, files.count < 1000 else {throw Issue(tr("请选择包含 1 到 999 个可见文件的资料目录。", "Choose a folder with 1 to 999 visible files."))}
        let stage = Workspace(url:out.deletingLastPathComponent().appendingPathComponent(".aipaper-import-\(UUID().uuidString)"))
        try fm.createDirectory(at:stage.url,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:stage.url)}
        try stage.create()
        var bytes = 0
        let tex = files.filter{$0.lowercased().hasSuffix(".tex")}
        let entry = tex.first(where:{$0 == "main.tex"}) ?? tex.first(where:{$0.hasSuffix("/main.tex")}) ?? tex.first(where:{(try? src.load($0).contains("\\documentclass")) == true})
        let paperRoot = entry.map{($0 as NSString).deletingLastPathComponent}
        var history = [String]()
        let keepWhole = fm.fileExists(atPath:src.file(".git").path)
        for f in files {
            let item = try src.safe(f)
            let attr = try item.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
            guard attr.isRegularFile == true,let count = attr.fileSize else {throw Issue(tr("无法读取 \(f)", "Cannot read \(f)"))}
            bytes += count
            guard bytes <= 50_000_000 else {throw Issue(tr("Demo 支持导入总计不超过 50 MB 的项目。", "Projects must be 50 MB or smaller."))}
            let dir = Self.classify(item)
            var placements = [String]()
            if let paperRoot, paperRoot.isEmpty || f.hasPrefix(paperRoot+"/") {
                placements.append("paper/imported/"+f)
            }
            if dir != "paper" && (!keepWhole || !placements.isEmpty) {
                placements.append(dir+"/imported/"+f)
            } else if placements.isEmpty {
                placements.append("projects/imported/"+f)
            }
            for target in placements {
                let to = try stage.safe(target)
                try fm.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true)
                try fm.copyItem(at:item,to:to)
                guard fm.contentsEqual(atPath:item.path,andPath:to.path) else {throw Issue(tr("复制校验失败 \(f)", "Copy verification failed for \(f)"))}
            }
            history.append(f+" → "+placements.joined(separator:"，"))
        }
        if let entry {
            let main = "paper/imported/"+entry
            _ = try stage.load(main)
            try stage.write(".aipaper/entry",main)
            for template in [Self.main,"paper/01-intro.tex"] {try fm.removeItem(at:stage.file(template))}
        }
        let manifest = history.joined(separator:"\n")
        try stage.write("README.md","# "+out.lastPathComponent+"\n\n主入口 "+(entry.map{"paper/imported/"+$0} ?? Self.main)+"\n\n## 原件与分类副本\n\n"+manifest+"\n")
        try stage.write(".aipaper/import.txt",manifest)
        if let entry {
            try stage.write("AGENTS.md",stage.load("AGENTS.md").replacingOccurrences(of:Self.main,with:"paper/imported/"+entry))
        }
        try fm.moveItem(at:stage.url,to:out)
        return Workspace(url:out)
    }
}
