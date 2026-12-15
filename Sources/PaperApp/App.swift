import SwiftUI
import Combine

@MainActor final class CloseGuard: NSObject, NSApplicationDelegate, NSWindowDelegate {
    weak var desk: Desk?
    private weak var window: NSWindow?
    nonisolated(unsafe) private weak var originalDelegate: (any NSWindowDelegate)?
    private var closeApproved = false
    var confirmation: (() -> Bool)?

    func install(in window: NSWindow) {
        guard self.window !== window || window.delegate !== self else { return }
        self.window = window
        if window.delegate !== self {
            originalDelegate = window.delegate
            window.delegate = self
        }
    }

    // Preserve SwiftUI's window delegate instead of disconnecting its lifecycle.
    nonisolated override func responds(to selector: Selector!) -> Bool {
        originalDelegate?.responds(to: selector) == true || super.responds(to: selector)
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        if let originalDelegate, originalDelegate.responds(to: selector) { return originalDelegate }
        return super.forwardingTarget(for: selector)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if originalDelegate?.windowShouldClose?(sender) == false { return false }
        guard approveClose() else { return false }
        closeApproved = true
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing one of several windows must not approve a later, separate quit.
        if sender.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            closeApproved = false
            return false
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard closeApproved || approveClose() else { return .terminateCancel }
        closeApproved = true
        desk?.endInbox()
        desk?.terminals.forEach { $0.view.terminate() }
        return .terminateNow
    }

    private func approveClose() -> Bool {
        guard let desk, desk.dirty || desk.inProgress || !desk.terminals.isEmpty else { return true }
        if let confirmation { return confirmation() }
        return desk.confirm(tr("关闭并退出 AIPaperEditor？", "Close and Quit AIPaperEditor?"),
                            tr("未保存的编辑、草稿和正在运行的终端将关闭。取消后会返回原窗口，不会丢失当前内容。",
                               "Unsaved edits, drafts and terminal sessions will be lost. Cancel returns to your unchanged window."),
                            tr("关闭并退出", "Close and Quit"))
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let closeGuard: CloseGuard?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        install(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { install(view) }

    private func install(_ view: NSView) {
        guard let closeGuard else { return }
        Task { @MainActor [weak view] in
            if let window = view?.window { closeGuard.install(in: window) }
        }
    }
}

@main struct PaperApp: App {
    @NSApplicationDelegateAdaptor(CloseGuard.self) var guardDelegate
    @State private var desk = Desk()
    @AppStorage("appLanguage") private var language = "zh-Hans"
    @AppStorage("appTheme") private var theme = "system"

    var body: some Scene {
        Window("AIPaperEditor", id: "paper") {
            Root(d: desk, closeGuard: guardDelegate)
                .frame(minWidth: 1050, minHeight: 650)
                .tint(Color.pine)
                .environment(\.locale, Locale(identifier: InterfaceLanguage.shared.english ? "en" : "zh-Hans"))
                .preferredColorScheme(theme == "system" ? nil : theme == "dark" ? .dark : .light)
                .onChange(of: language) { InterfaceLanguage.shared.languageChanged() }
                .onAppear {
                    guardDelegate.desk = desk
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    desk.schedule()
                }
        }
        .defaultSize(width: 1470, height: 875)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            PaperCommands(d: desk, language: language)
        }
    }
}

private struct PaperCommands: Commands {
    @Bindable var d: Desk
    let language: String

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(tr("新建工作区…", "New Workspace…")) { d.pickSpace(new: true) }.keyboardShortcut("n")
            Button(tr("打开工作区…", "Open Workspace…")) { d.pickSpace(new: false) }.keyboardShortcut("o")
            Divider()
            Button(tr("导入论文模板…", "Import LaTeX Template…")) { d.pickImport(template: true) }
            Button(tr("导入资料…", "Import Files…")) { d.pickImport(template: false) }
            Button(tr("导入进度…", "Import Progress…")) { d.pickImportProgress() }
        }
        CommandGroup(replacing: .saveItem) {
            Button(tr("保存", "Save")) { d.save() }.keyboardShortcut("s")
            Button(tr("编译", "Compile")) { d.requestBuild() }.keyboardShortcut("b")
            Divider()
            Button(tr("导出进度…", "Export Progress…")) { d.pickExportProgress() }.keyboardShortcut("s", modifiers: [.command, .shift])
            Button(tr("导出论文…", "Export Paper…")) { d.sheet = .export }.keyboardShortcut("e", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .appSettings) {
            Button(tr("设置…", "Settings…")) { d.sheet = .settings }.keyboardShortcut(",")
        }
        CommandMenu(tr("工作区", "Workspace")) {
            Button(tr("切换终端", "Toggle Terminal")) { d.toggleTerminal() }.keyboardShortcut("`", modifiers: .control)
            Button(tr("新建终端", "New Terminal")) { d.shell(new: true) }.keyboardShortcut("t", modifiers: [.command, .shift])
            Button(tr("显示或隐藏 AI 助手", "Toggle AI Assistant")) { d.showAgent.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option]).disabled(d.area != .write)
        }
    }
}

extension Desk {
    /// The inspector shows the assistant only while writing. Collapsing it for
    /// another area must not overwrite the user's choice.
    var assistantPresented: Bool {
        get { area == .write && showAgent }
        set { if area == .write { showAgent = newValue } }
    }

    func toggleTerminal() {
        if terminalVisible { terminalVisible = false } else { shell() }
    }

    func requestBuild() {
        if !trusted {
            trusted = confirm(tr("信任并编译工程？", "Trust and compile this project?"),
                              tr("TeX 会处理文件中的指令。请只编译来源可信的工程。", "TeX processes instructions in project files. Only compile projects you trust."),
                              tr("信任并编译", "Trust and Compile"))
        }
        if trusted { schedule() }
    }
}

struct Root: View {
    @Bindable var d: Desk
    var closeGuard: CloseGuard?
    private let tick = Timer.publish(every: 0.18, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationSplitView(columnVisibility: Binding(
            get: { d.showSidebar ? .all : .detailOnly },
            set: { d.showSidebar = $0 != .detailOnly }
        )) {
            Side(d: d)
                .navigationSplitViewColumnWidth(min: 182, ideal: 214, max: 268)
        } detail: {
            VStack(spacing: 0) {
                VSplitView {
                    Group {
                        if d.area == .write { Writer(d: d) } else { Library(d: d) }
                    }
                    .frame(minHeight: 326, maxHeight: .infinity)
                    .clipped()
                    if d.terminalVisible {
                        Bottom(d: d).frame(minHeight: 145, idealHeight: 214, maxHeight: 275)
                    }
                }
                // Keep nested split views inside the detail column. At the edges AppKit
                // extends them under the glass sidebar, inspector and unified toolbar.
                .padding([.horizontal, .top], 1)
                Divider().opacity(0.5)
                status
            }
            .toolbar { tools }
        }
        .navigationSplitViewStyle(.balanced)
        .inspector(isPresented: $d.assistantPresented) {
            AssistantView(d: d)
                .inspectorColumnWidth(min: 276, ideal: 320, max: 380)
        }
        .background(WindowAccessor(closeGuard: closeGuard))
        .onReceive(tick) { _ in d.pulse() }
        .sheet(item: $d.sheet) { panel in
            if panel == .settings || panel == .apiSettings {
                SettingsView(d: d, showAPI: panel == .apiSettings)
            } else {
                Dialog(d: d, panel: panel)
            }
        }
        .alert("AIPaperEditor", isPresented: Binding(get: { d.message != nil }, set: { if !$0 { d.message = nil } })) {
            Button(tr("知道了", "OK")) { d.message = nil }
        } message: { Text(d.message ?? "") }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            HStack(spacing: 7) {
                Text(d.area == .write ? d.title : d.area.title).font(.headline)
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 208, alignment: .leading)
                if d.dirty { Circle().fill(.orange).frame(width: 7, height: 7).help(tr("未保存", "Unsaved")) }
            }
        }
        if d.area == .write {
            ToolbarItem(placement: .principal) {
                Picker(tr("视图", "View"), selection: $d.mode) {
                    Text(tr("源码", "Source")).tag(Layout.source)
                    Text(tr("分栏", "Split")).tag(Layout.split)
                    Text(tr("预览", "Preview")).tag(Layout.preview)
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button(tr("编译", "Compile"), systemImage: "play.fill") { d.requestBuild() }
                    .help(tr("重新编译  ⌘B", "Compile  ⌘B"))
                Button(tr("保存", "Save"), systemImage: "square.and.arrow.down") { d.save() }
                    .help(tr("保存  ⌘S", "Save  ⌘S")).disabled(d.inProgress)
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button(tr("终端", "Terminal"), systemImage: "terminal") { d.toggleTerminal() }
                .foregroundStyle(d.terminalVisible ? Color.pine : .primary)
                .help(tr("显示或隐藏终端", "Toggle terminal"))
            Menu {
                Button(tr("导出论文…", "Export Paper…"), systemImage: "doc.richtext") { d.sheet = .export }
                Button(tr("导出进度…", "Export Progress…"), systemImage: "archivebox") { d.pickExportProgress() }
                Divider()
                Button(tr("导入进度…", "Import Progress…"), systemImage: "tray.and.arrow.down") { d.pickImportProgress() }
            } label: { Label(tr("导出", "Export"), systemImage: "square.and.arrow.up") }
            .menuIndicator(.hidden).help(tr("导出论文或管理进度", "Export paper or manage progress"))
            if d.area == .write {
                Toggle(isOn: $d.showAgent) {
                    Label(tr("AI 助手", "AI Assistant"), systemImage: "sidebar.right")
                }
                .help(tr("显示或隐藏 AI 助手  ⌥⌘I", "Toggle AI assistant  ⌥⌘I"))
            }
        }
    }

    private var buildStatus: String {
        if !d.trusted { return tr("点此信任并编译", "Trust and compile") }
        if d.compiling { return tr("正在排版", "Typesetting") }
        if d.buildError { return tr("编译出错 · 查看日志", "Build failed · View log") }
        return d.outdated ? tr("等待更新", "Pending") : tr("编译成功", "Compiled")
    }

    private var status: some View {
        HStack(spacing: 14) {
            Button { if d.trusted { d.sheet = .log } else { d.requestBuild() } } label: {
                Label(buildStatus, systemImage: !d.trusted ? "lock" : d.buildError ? "exclamationmark.triangle" :
                        (d.outdated || d.compiling) ? "clock" : "checkmark.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(!d.trusted || d.buildError ? Color.orange : d.pdfCurrent ? Color.success : Color.captionInk)
            Text(d.engine)
            Text(d.changed ? tr("磁盘文件已更改", "Changed on disk") : d.dirty ? tr("未保存", "Unsaved") : tr("已保存", "Saved"))
            Spacer()
            if d.inProgress && (d.area != .write || !d.showAgent) && d.flow != "research" {
                Button(tr("查看当前任务", "Show task")) { d.area = .write; d.showAgent = true }
            }
            Text(tr("\(d.source.count) 字符", "\(d.source.count) characters")).monospacedDigit()
            Button { NSWorkspace.shared.open(d.ws.url) } label: {
                Label(tr("在 Finder 中打开", "Show in Finder"), systemImage: "folder")
            }.buttonStyle(.plain)
        }
        .font(.system(size: 12)).foregroundStyle(Color.captionInk).lineLimit(1)
        .padding(.horizontal, 17).frame(height: 32).background(.bar)
    }
}
