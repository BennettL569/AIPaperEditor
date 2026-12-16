import AppKit
import SwiftTerm
import UniformTypeIdentifiers

@MainActor extension Desk {
    private static let progressType = UTType(filenameExtension: "aiprogress", conformingTo: .data) ?? .data

    func pickExportProgress() {
        let panel = NSSavePanel()
        panel.title = tr("导出进度", "Export Progress")
        panel.prompt = tr("导出", "Export")
        panel.message = tr(
            "进度文件未加密，包含论文、研究资料、工程、未保存的编辑和草稿。排除模型设置、终端、隐藏文件、缓存和导出目录。分享前请检查文件和提示词中的敏感内容。",
            "This unencrypted file includes the paper, research, projects, unsaved edits and drafts. Model settings, terminals, hidden files, caches and exports are excluded. Check files and prompts for sensitive content before sharing."
        )
        panel.allowedContentTypes = [Self.progressType]
        let timestamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted))
        panel.nameFieldStringValue = ws.name + "-" + timestamp + ".aiprogress"
        guard panel.runModal() == .OK, let target = panel.url else { return }
        let space = ws
        let state = ProgressState(self)
        Task {
            do {
                try await ProgressPackage.export(state, from: space, to: target)
                if ws.url == space.url {
                    log(tr("已导出进度 · ", "Exported progress · ") + target.lastPathComponent)
                    if sheet == .export { sheet = nil }
                }
                NSWorkspace.shared.activateFileViewerSelecting([target])
            } catch { message = error.localizedDescription }
        }
    }

    func pickImportProgress() {
        perform {
            try guardSwitch()
            let open = NSOpenPanel()
            open.title = tr("导入进度", "Import Progress")
            open.prompt = tr("下一步", "Next")
            open.allowedContentTypes = [Self.progressType]
            open.canChooseDirectories = false
            open.allowsMultipleSelection = false
            guard open.runModal() == .OK, let input = open.url else { return }

            let save = NSSavePanel()
            save.title = tr("恢复到新工作区", "Restore to New Workspace")
            save.prompt = tr("恢复", "Restore")
            save.message = tr(
                "请在当前工作区外选择新的文件夹名称。恢复后不会自动编译或启动任务，草稿将等待审阅。",
                "Name a new folder outside the current workspace. Compilation and tasks stay off. Drafts will be ready for review."
            )
            save.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            save.nameFieldStringValue = input.deletingPathExtension().lastPathComponent + tr(" · 已恢复", " · Restored")
            guard save.runModal() == .OK, let target = save.url else { return }
            if !terminals.isEmpty && !confirm(tr("切换工作区？", "Switch workspaces?"),
                                              tr("导入成功后将关闭当前终端会话。", "Current terminal sessions will close after a successful import."),
                                              tr("继续", "Continue")) { return }
            Task {
                do { try await importProgress(from: input, to: target) }
                catch { message = error.localizedDescription }
            }
        }
    }

    func importProgress(from input: URL, to target: URL) async throws {
        try guardSwitch()
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let current = ws.url.resolvingSymlinksInPath().standardizedFileURL
        guard !fm.fileExists(atPath: target.path) else { throw ProgressPackage.occupied }
        guard !parent.pathComponents.starts(with: current.pathComponents) else {
            throw Issue(tr("请在当前工作区之外新建文件夹。", "Create the new folder outside the current workspace."))
        }

        let prior = ProgressState(self)
        let active = ws.url
        let shells = terminals.map(\.id)
        let stage = Workspace(url: parent.appendingPathComponent(".aiprogress-\(UUID().uuidString)"))
        try fm.createDirectory(at: stage.url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage.url) }
        let state = try await ProgressPackage.unpack(input, to: stage)
        let disk = try stage.load(state.path)
        try Task.checkCancellation()
        try guardSwitch()
        guard ws.url == active, ProgressState(self) == prior, terminals.map(\.id) == shells,
              sheet == nil || sheet == .export else {
            throw Issue(tr("导入期间当前工作已变化，请重新导入。", "Your workspace changed during import. Please try again."))
        }
        // No suspension or throwing work after publishing the complete folder.
        try fm.moveItem(at: stage.url, to: target)
        restore(state, in: Workspace(url: target), disk: disk)
    }

    private func restore(_ state: ProgressState, in space: Workspace, disk: String) {
        trusted = false
        buildTask?.cancel()
        buildTask = nil
        compileID = UUID()
        compiling = false
        buildError = false
        pdf = nil
        lastBuild = ""
        compileLog = ""
        outdated = true
        writing?.cancel()
        writing = nil
        taskID = UUID()
        receiving = nil
        pending = ""
        promptCopy = ""
        terminals.forEach { $0.view.terminate() }
        terminals = []
        shellIndex = 0
        terminalVisible = false
        showReplay = false
        console = ""
        activity = []
        undoSteps = []
        noteName = ""
        noteText = ""
        sheet = nil
        message = nil

        knowledgeTask?.cancel()
        knowledgeOperation = UUID()
        knowledgeRequestID = UUID()
        knowledgeBusy = false
        knowledgePreparing = false
        knowledgeLibraries = []
        selectedKnowledgeID = nil
        knowledgeHits = []
        knowledgeRecommendations = []
        knowledgeRecommendationCandidates = []
        knowledgeStatus = ""
        knowledgeQuery = ""
        knowledgePrompt = ""
        // Global corpus and activation are deliberately outside portable project progress.
        activeKnowledgeIDs = []

        ws = space
        entry = state.entry
        engine = state.engine
        path = state.path
        base = state.base
        source = state.source
        changed = disk != base
        seed = state.seed
        draft = state.draft
        prompt = state.prompt
        contextPath = state.contextPath
        context = state.context
        selecting = state.selecting
        answer = state.answer
        asking = state.asking
        reply = state.reply
        area = state.area
        mode = state.mode
        route = state.route
        page = state.page
        showSidebar = state.showSidebar
        showAgent = state.showAgent
        phase = draft.isEmpty ? .idle : .review
        flow = draft.isEmpty ? "" : "write"
        progress = draft.isEmpty ? tr("进度已恢复，尚未授权编译。", "Progress restored. Compilation is disabled.")
                                 : tr("草稿已恢复，等待审阅。", "Draft restored for review.")
        refresh()
        log(tr("已导入进度 · ", "Imported progress · ") + space.name)
    }
}
