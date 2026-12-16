import Foundation

enum Area: String, CaseIterable, Identifiable {
    case write = "论文写作", data = "实验数据", code = "工程文件", idea = "创新点", knowledge = "知识库", files = "工作区文件", history = "操作记录"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .write: "doc.text"
        case .data: "chart.bar.xaxis"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .idea: "lightbulb"
        case .knowledge: "books.vertical"
        case .files: "folder"
        case .history: "clock.arrow.circlepath"
        }
    }
    var dir: String {
        switch self {
        case .data: "data/raw"
        case .code: "projects"
        case .idea: "research/ideas"
        default: "paper"
        }
    }
}

struct Issue: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
struct Document: Identifiable {
    let path: String
    let body: String
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var title: String {
        if path.hasSuffix(".tex"), let range = body.range(of: #"\\section\{[^}]+\}"#, options: .regularExpression) {
            return String(body[range].dropFirst(9).dropLast())
        }
        if body.hasPrefix("# ") { return String(body.prefix(while: { !$0.isNewline }).dropFirst(2)) }
        return name
    }
}
struct Workspace: Sendable {
    let url: URL
    var name: String { url.lastPathComponent }
    static var home: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AIPaperEditor", isDirectory: true)
    }
    static var sample: Workspace { Workspace(url: home.appendingPathComponent("时间序列预测")) }
    static let target = "paper/03-results.tex"
    static let main = "paper/main.tex"
    static let folders = ["paper","data/raw","data/processed","projects","research/ideas","research/experiments","research/projects","references","templates","exports",".aipaper/inbox",".aipaper/backup"]
    static let entry = #"""
    \documentclass[UTF8,fontset=fandol,zihao=5]{ctexart}
    \usepackage[paperwidth=152mm,paperheight=196mm,margin=16mm,top=13mm]{geometry}
    \usepackage{booktabs,amsmath,xcolor}
    \definecolor{ink}{HTML}{123D3D}
    \ctexset{section={format=\Large\bfseries\color{ink}\raggedright}}
    \setlength{\parskip}{3pt}
    \newcommand{\runninghead}{\noindent{\small\color{ink}时间序列预测研究\hfill 实验报告}\par
    \vspace{-6pt}\noindent{\color{ink}\rule{\linewidth}{0.5pt}}}
    \begin{document}
    \runninghead
    \input{01-intro}
    \newpage
    \runninghead
    \input{02-method}
    \newpage
    \runninghead
    \input{03-results}
    \end{document}
    """#
    static let results = #"""
    \section{实验与分析}
    \subsection{消融实验}
    为评估残差校正模块的作用，我们在相同的测试集上比较了基线模型和加入校正模块的模型。采用平均绝对误差（MAE）与均方根误差（RMSE）衡量预测误差。

    \begin{center}
    \small 表 1 \quad 校正模块对预测误差的影响\par
    \medskip
    \begin{tabular}{lcc}
    \toprule
    模型 & MAE $\downarrow$ & RMSE $\downarrow$ \\
    \midrule
    基线模型 & 2.50 & 3.40 \\
    加入校正模块 & \textbf{2.10} & \textbf{3.06} \\
    \bottomrule
    \end{tabular}
    \end{center}

    \subsection{结果讨论}
    两项误差指标均在引入校正模块后下降。
    """#
    func file(_ path: String) -> URL { url.appendingPathComponent(path) }
    func safe(_ path: String) throws -> URL {
        let target = file(path)
        guard !path.hasPrefix("/"), !path.split(separator:"/").contains(".."), !path.isEmpty else { throw Issue(tr("无效路径", "Invalid path.")) }
        var part = url
        for bit in path.split(separator:"/") {
            part.appendPathComponent(String(bit))
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: part.path)) != nil { throw Issue(tr("不处理符号链接 \(path)", "Symbolic links are unsupported · \(path)")) }
        }
        return target
    }
    func write(_ path: String, _ text: String) throws {
        let dest = try safe(path)
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: dest, atomically: true, encoding: .utf8)
    }
    func load(_ path: String) throws -> String {
        let target = try safe(path)
        guard (try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 2_000_000 else { throw Issue(tr("文件超过 2 MB，请在 Finder 中查看", "File exceeds 2 MB. Open it in Finder.")) }
        return try String(contentsOf:target,encoding:.utf8)
    }
    func create(sample: Bool = false) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath:file(".aipaper/version").path) { return }
        if fm.fileExists(atPath:url.path), try fm.contentsOfDirectory(atPath:url.path).contains(where: { $0 != ".DS_Store" }) { throw Issue(tr("请选择空目录，已有项目请通过「打开」或「导入」使用。", "Choose an empty directory or open or import an existing project.")) }
        for f in Self.folders { try fm.createDirectory(at: safe(f),withIntermediateDirectories:true) }
        try write("README.md", "# \(name)\n\n主入口为 paper/main.tex，默认使用 XeLaTeX。data/raw 放原始数据，projects 放工程，research 放研究笔记，exports 放导出结果。")
        try write("AGENTS.md", """
        论文入口 paper/main.tex。不要覆盖原始数据、已有研究记录或作者的手改。
        本应用终端中，写作任务请由作者先打开接收，然后仅用 paper-draft '一句正文' 逐句提交到草稿，最后调用 paper-draft --finish。不要直接写入论文。
        实验记录写到 research/experiments，工程说明写到 research/projects，创新点写到 research/ideas。采用 Markdown，首行是一级标题。标明依据，禁止虚构结果。
        知识库是全局资源，当前项目只激活需要使用的库。paper-knowledge list 查看库，paper-knowledge search <库ID> <问题> 检索，paper-knowledge stage <库ID> <文件...> 仅把文件加入待确认区。暂存不等于入库。只有作者明确授权构建后才能运行 paper-knowledge build <库ID>；授权指纹不匹配时停止并请作者重新确认，不要自行绕过。
        """)
        if sample {
            try write(Self.main,Self.entry)
            try write("paper/01-intro.tex", #"""
            \section{引言}
            时间序列模型能够从历史观测中学习变化规律。然而，当序列出现短期波动时，预测误差可能持续偏向同一方向。

            本文考察一个简单的问题：利用近期预测残差修正下一步预测，能否减小测试集上的误差？为回答这一问题，我们设计了一个无需重新拟合主模型的校正模块。

            \subsection{研究范围}
            本文使用示例数据演示研究过程，所有数值均为虚构，不作为真实研究结论。
            """#)
            try write("paper/02-method.tex", #"""
            \section{研究方法}
            记基线模型在时刻 $t$ 的预测为 $\hat y_t$。为避免使用未来信息，我们只对过去已经观测到的残差求平均。
            \begin{equation}
              \tilde y_t = \hat y_t + \frac{1}{k}
              \sum_{i=1}^{k}(y_{t-i}-\hat y_{t-i})
            \end{equation}

            \subsection{评价指标}
            平均绝对误差描述偏离的平均幅度，均方根误差则对较大的误差更敏感。我们使用同一测试集比较两种方法。
            """#)
            try write(Self.target,Self.results)
            try write("data/raw/ablation.csv","模型,MAE,RMSE\n基线模型,2.50,3.40\n加入校正模块,2.10,3.06\n")
            try write("data/raw/window.csv","窗口长度,MAE,RMSE\n3,2.23,3.11\n6,2.10,3.06\n12,2.21,3.15\n")
            try write("projects/correct.py","# 残差校正示例\ndef adjust(prediction, residuals, k=6):\n    past = residuals[-k:]\n    return prediction + sum(past)/len(past) if past else prediction\n")
            try write("projects/metrics.py","# 平均绝对误差\ndef mae(errors):\n    return sum(map(abs, errors)) / len(errors)\n")
            try write("research/ideas/01.md","# 利用历史残差进行轻量校正\n\n无需重新训练主模型，每个时间步使用过去六次预测的平均残差进行补偿。\n\n依据：data/raw/ablation.csv、projects/correct.py\n\n局限：仅有一次实验，需补充多次运行和相关文献。")
            try write("research/ideas/02.md","# 自适应选择校正窗口\n\n根据近期误差波动调整窗口长度，避免突然变化时长窗口反应过慢。\n\n待验证：与固定窗口的对照实验。")
        } else {
            try write(Self.main,#"""
            \documentclass[UTF8,fontset=fandol]{ctexart}
            \usepackage{amsmath,booktabs}
            \begin{document}
            \input{01-intro}
            \end{document}
            """#)
            try write("paper/01-intro.tex","\\section{引言}\n")
        }
        try write(".aipaper/version","1")
    }
    func list(_ prefix: String = "") -> [String] {
        let fm = FileManager.default
        let base = (prefix.isEmpty ? url : file(prefix)).resolvingSymlinksInPath()
        guard let iter = fm.enumerator(at:base,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) else { return [] }
        var paths = [String]()
        for case let item as URL in iter {
            if paths.count >= 1000 { break }
            let rv = try? item.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
            if rv?.isSymbolicLink == true {iter.skipDescendants(); continue}
            if rv?.isRegularFile == true {
                let relative = item.pathComponents.suffix(iter.level).joined(separator:"/")
                paths.append(prefix.isEmpty ? relative : prefix+"/"+relative)
            }
        }
        return paths.sorted()
    }
    func commit(_ path: String, base: String, text: String) throws -> String {
        guard try load(path) == base else { throw Issue(tr("原文件已变化，保留草稿，请先处理冲突。", "The original changed. Resolve the conflict before saving your draft.")) }
        let backup = ".aipaper/backup/" + UUID().uuidString
        try write(backup,base)
        guard try load(path) == base else { throw Issue(tr("写入前检测到其他修改，已取消。", "Saving canceled because the file changed on disk.")) }
        try write(path,text)
        return backup
    }
    static func classify(_ file: URL) -> String {
        switch file.pathExtension.lowercased() {
        case "csv","tsv","json","xlsx","dat": "data/raw"
        case "py","m","ipynb","jl","r","swift","cpp","js": "projects"
        case "md","txt": "research/ideas"
        case "pdf": "references"
        default: "paper"
        }
    }
}

