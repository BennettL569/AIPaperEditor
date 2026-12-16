import SwiftUI
import Charts

struct Library: View {
    @Bindable var d: Desk
    @State private var search = ""

    var body: some View {
        Group {
            switch d.area {
            case .files: files
            case .history: history
            default: research
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AmbientBackground())
        .tint(Color.pine)
    }

    private var files: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                PageHeader(tr("工程文件", "Project Files"), tr("\(d.paths.count) 个文件 · \(d.ws.name)", "\(d.paths.count) files · \(d.ws.name)"))
                TextField(tr("过滤文件", "Filter files"), text: $search)
                    .textFieldStyle(.roundedBorder).frame(width: 190)
                Button(tr("导入资料", "Import"), systemImage: "plus") { d.pickImport(template: false) }
                    .buttonStyle(Primary())
            }
            .padding(.horizontal, 30).padding(.vertical, 24)
            Hairline()
            List(d.paths.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { path in
                HStack(spacing: 11) {
                    Image(systemName: path.hasSuffix(".tex") ? "doc.text" : "doc")
                        .foregroundStyle(.secondary).frame(width: 18)
                    Text(path).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    Spacer(minLength: 12)
                    if path == d.entry { Text(tr("主入口", "Main")).font(.caption).foregroundStyle(Color.pine) }
                    if path.hasSuffix(".tex") && path.hasPrefix("paper/") {
                        if path != d.entry {
                            Button(tr("设为入口", "Set as Main")) {
                                if d.confirm(tr("切换并编译主文件？", "Change main file and compile?"),
                                             tr("仅运行可信的 LaTeX。切换入口将清空本次撤销栈。", "Only run trusted LaTeX. Changing the main file clears undo history."),
                                             tr("信任并切换", "Trust and Switch")) {
                                    d.perform { try d.setMain(path) }
                                }
                            }
                        }
                        Button(tr("编辑", "Edit")) { d.open(path) }
                    }
                    IconAction("folder", tr("在 Finder 中查看", "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([d.ws.file(path)])
                    }
                }
                .padding(.vertical, 3)
            }
            .listStyle(.plain)
            .listRowSeparator(.visible)
        }
    }

    private var history: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                PageHeader(tr("操作记录", "Activity"), tr("当前会话中的保存、导入、写作和外部修改", "Saves, imports, drafts and external changes in this session"))
                Button(tr("查看备份", "View Backups"), systemImage: "folder") {
                    NSWorkspace.shared.open(d.ws.file(".aipaper/backup"))
                }
                Button(tr("撤销上次操作", "Undo Last Operation"), systemImage: "arrow.uturn.backward") { d.undo() }
                    .disabled(d.undoSteps.isEmpty)
            }
            .padding(.horizontal, 30).padding(.vertical, 24)
            Hairline()
            List(d.activity) { event in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(event.time, style: .time).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                    Text(event.text).font(.system(size: 13))
                }
                .padding(.vertical, 7)
            }
            .listStyle(.plain)
        }
    }

    private var summary: String {
        switch d.area {
        case .code: tr("查看脚本与依赖，识别时不会执行工程代码。", "Inspect scripts and dependencies without running code.")
        case .data: tr("核对实验指标，将原始结果作为论文证据。", "Check metrics and cite the original results.")
        default: tr("整理研究主张、验证依据和仍需完成的实验。", "Collect claims, evidence and experiments to run.")
        }
    }

    private var research: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(d.area.title).font(.system(size: 20, weight: .medium))
                    Text(summary).font(.system(size: 11)).foregroundStyle(Color.captionInk)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18).padding(.vertical, 22)
                Hairline()
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(d.materials, id: \.self) { file in
                            materialRow(file)
                        }
                    }
                    .padding(8)
                }
                Hairline()
                Button {
                    if d.area == .idea {
                        d.noteName = ""; d.noteText = ""; d.sheet = .note
                    } else {
                        d.pickImport(template: false)
                    }
                } label: {
                    Label(d.area == .idea ? tr("新增创新点", "New Idea") : tr("导入文件", "Import Files"), systemImage: "plus")
                        .font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 9).frame(height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Color.ink).padding(9)
            }
            .frame(width: 252).frame(maxHeight: .infinity).background(.ultraThinMaterial)
            Rectangle().fill(Color.rule).frame(width: 0.75).frame(maxHeight: .infinity)
            if let file = d.activeMaterial {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        HStack(alignment: .top, spacing: 12) {
                            PageHeader(Document(path: file, body: d.notes[file] ?? "").title, file)
                            IconAction("folder", tr("在 Finder 中显示", "Show in Finder")) {
                                NSWorkspace.shared.activateFileViewerSelecting([d.ws.file(file)])
                            }
                            Button(tr("引用并写作", "Use in Paper")) { d.reference(file) }
                                .buttonStyle(Primary()).disabled(d.inProgress)
                        }
                        Hairline()
                        if file.hasSuffix(".csv") {
                            DataView(text: d.notes[file] ?? "").id(file)
                        } else {
                            Text(d.notes[file] ?? tr("该格式仅支持在 Finder 中查看。", "Open this file in Finder."))
                                .font(d.area == .code ? .system(size: 13, design: .monospaced) : .system(size: 14))
                                .lineSpacing(6).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(20).background(Color.canvas, in: RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.rule, lineWidth: 0.75))
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(tr("资料识别", "Analysis")).font(.headline)
                                Spacer()
                                Button(tr("本地刷新", "Local Scan")) { d.analyze(false) }
                                Button(tr("AI 分析", "Analyze with AI")) { d.analyze(true) }
                                Button(tr("交给终端…", "Use Terminal…")) { d.promptCopy = d.guide; d.sheet = .task }
                            }
                            .disabled(d.inProgress)
                            if !d.answer.isEmpty {
                                Text(d.answer).textSelection(.enabled).lineSpacing(5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(18).background(Color.canvas, in: RoundedRectangle(cornerRadius: 4))
                                    .overlay(alignment: .leading) { Rectangle().fill(Color.pine).frame(width: 2) }
                                Button(tr("保存为研究记录", "Save as Research Note")) {
                                    d.noteName = (file as NSString).lastPathComponent + tr(" 分析", " Analysis")
                                    d.noteText = d.answer + tr("\n\n来源 ", "\n\nSource ") + file
                                    d.sheet = .note
                                }
                                .disabled(d.inProgress)
                            } else {
                                Text(tr("本地刷新仅解析文件。AI 分析会在发送前请你核对资料。", "Local Scan runs on this Mac. Review content before sending it for AI analysis."))
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            if d.inProgress && d.flow == "research" {
                                Button(tr("停止识别", "Stop")) { d.discard() }
                            }
                        }
                    }
                    .frame(maxWidth: 860, alignment: .leading).padding(32)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ContentUnavailableView(tr("尚无\(d.area.title)", "No items in \(d.area.title)"), systemImage: d.area.symbol,
                                       description: Text(tr("从左侧添加资料开始。", "Add material using the sidebar.")))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func materialRow(_ file: String) -> some View {
        let selected = file == d.activeMaterial
        return Button {
            d.selecting = file
            d.answer = ""
        } label: {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: d.area.symbol).font(.system(size: 11))
                    .foregroundStyle(selected ? Color.pine : Color.captionInk).padding(.top, 3)
                VStack(alignment: .leading, spacing: 5) {
                    Text(Document(path: file, body: d.notes[file] ?? "").title)
                        .font(.system(size: 13, weight: selected ? .medium : .regular)).lineLimit(2)
                    Text((file as NSString).deletingLastPathComponent)
                        .font(.system(size: 10)).foregroundStyle(Color.captionInk).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10).padding(.vertical, 10)
            .background(selected ? Color.selection : Color.clear, in: RoundedRectangle(cornerRadius: 4))
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(Color.pine).frame(width: 2, height: 22) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(d.phase == .writing)
    }
}

struct DataView: View {
    let text: String
    var rows: [[String]] {
        text.split(whereSeparator: \.isNewline).prefix(12).map {
            $0.split(separator: ",", omittingEmptySubsequences: false).prefix(6).map(String.init)
        }
    }
    @State var metric = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let grid = rows
        if let headers = grid.first, headers.count > 1 {
            VStack(spacing: 20) {
                HStack {
                    Text(tr("实验对比", "Experiment Comparison")).font(.headline)
                    Spacer()
                    Picker(tr("指标", "Metric"), selection: $metric) {
                        ForEach(1..<headers.count, id: \.self) { Text(headers[$0]).tag($0) }
                    }
                    .labelsHidden().frame(width: 120)
                }
                Chart(1..<grid.count, id: \.self) { i in
                    if grid[i].indices.contains(metric), let value = Double(grid[i][metric]) {
                        BarMark(x: .value(tr("组别", "Group"), grid[i][0]), y: .value(tr("指标", "Metric"), value), width: .ratio(0.48))
                            .foregroundStyle(i == 1 ? Color.captionInk.opacity(0.42) : Color.pine)
                            .cornerRadius(3)
                            .annotation(position: .top) { Text(grid[i][metric]).font(.caption).monospacedDigit() }
                    }
                }
                .frame(height: 200)
                .animation(reduceMotion ? nil : Motion.selection, value: metric)
                Grid(horizontalSpacing: 24, verticalSpacing: 10) {
                    ForEach(grid.indices, id: \.self) { i in
                        GridRow {
                            ForEach(grid[i].indices, id: \.self) { j in
                                Text(grid[i][j]).font(.system(size: 12, weight: i == 0 ? .semibold : .regular))
                                    .monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if i == 0 { Divider() }
                    }
                }
                .padding(.vertical, 16)
            }
        } else {
            Text(text).textSelection(.enabled)
        }
    }
}
