import SwiftUI
import KnowledgeCore

struct KnowledgeBaseView: View {
    @Bindable var d: Desk
    @State private var newLibraryName = ""
    @State private var confirmingLibraryDeletion = false
    @State private var searchAttempted = false

    private var selectedLibrary: KnowledgeLibrary? {
        d.knowledgeLibraries.first { $0.id == d.selectedKnowledgeID }
    }

    private var pendingSources: [KnowledgeSource] {
        selectedLibrary?.sources.filter { $0.status == .pending } ?? []
    }

    private var indexedSources: [KnowledgeSource] {
        selectedLibrary?.sources.filter { $0.status == .indexed } ?? []
    }

    private var activeLibraries: [KnowledgeLibrary] {
        d.knowledgeLibraries.filter { d.activeKnowledgeIDs.contains($0.id) }
    }

    private var trimmedNewLibraryName: String {
        newLibraryName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedQuery: String {
        d.knowledgeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canUseSelectedLibrary: Bool {
        selectedLibrary != nil && !d.knowledgeBusy
    }

    private var canBuild: Bool {
        canUseSelectedLibrary && !pendingSources.isEmpty
    }

    private var canStageRecommendations: Bool {
        canUseSelectedLibrary && !d.knowledgeRecommendations.isEmpty
    }

    private var canSearch: Bool {
        !d.activeKnowledgeIDs.isEmpty && !trimmedQuery.isEmpty && !d.knowledgeBusy
    }

    private var statusIsError: Bool {
        let status = d.knowledgeStatus.lowercased()
        return status.contains("error") || status.contains("fail") ||
            status.contains("错误") || status.contains("失败")
    }

    var body: some View {
        HStack(spacing: 0) {
            librariesPane
            Divider()
            VStack(spacing: 0) {
                detailHeader
                Divider()
                HStack(spacing: 0) {
                    sourcesPane
                    Divider()
                    agentAndSearchPane
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AmbientBackground())
        .onAppear { d.refreshKnowledge() }
        .confirmationDialog(
            tr("删除全局知识库？", "Delete Global Library?"),
            isPresented: $confirmingLibraryDeletion,
            titleVisibility: .visible
        ) {
            Button(tr("删除知识库", "Delete Library"), role: .destructive) {
                d.deleteKnowledgeLibrary()
            }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr(
                "将删除“\(selectedLibrary?.name ?? "")”及其索引，不会影响项目原文件。",
                "This deletes “\(selectedLibrary?.name ?? "")” and its index. Original project files are not affected."
            ))
        }
    }

    // MARK: - Global libraries and project activation

    private var librariesPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("全局知识库", "Global Libraries"))
                        .font(.system(size: 19, weight: .medium))
                    Text(tr("跨项目保存，按项目激活", "Stored globally, activated per project"))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.captionInk)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                IconAction("arrow.clockwise", tr("刷新知识库", "Refresh libraries")) {
                    d.refreshKnowledge()
                }
                .disabled(d.knowledgeBusy)
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Hairline()

            if d.knowledgeLibraries.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 25))
                        .foregroundStyle(Color.pine)
                    Text(tr("还没有知识库", "No Libraries Yet"))
                        .font(.system(size: 14, weight: .semibold))
                    Text(tr("在下方新建知识库，再选择资料文件。", "Create a library below, then choose source files."))
                        .font(.callout)
                        .foregroundStyle(Color.captionInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(18)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(d.knowledgeLibraries, id: \.id) { library in
                            libraryRow(library)
                        }
                    }
                    .padding(10)
                }
                .scrollBounceBehavior(.basedOnSize)
            }

            Hairline()

            VStack(alignment: .leading, spacing: 10) {
                Text(tr("新建知识库", "New Library"))
                    .font(.system(size: 12, weight: .semibold))
                HStack(spacing: 7) {
                    TextField(tr("知识库名称", "Library name"), text: $newLibraryName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(createLibrary)
                    Button(action: createLibrary) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 27, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .disabled(trimmedNewLibraryName.isEmpty || d.knowledgeBusy)
                    .accessibilityLabel(tr("新建知识库", "Create library"))
                    .help(tr("新建知识库", "Create library"))
                }
                Button(role: .destructive) {
                    confirmingLibraryDeletion = true
                } label: {
                    Label(tr("删除所选知识库", "Delete Selected Library"), systemImage: "trash")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .disabled(selectedLibrary == nil || d.knowledgeBusy)
            }
            .padding(12)
        }
        .frame(width: 232)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }

    private func libraryRow(_ library: KnowledgeLibrary) -> some View {
        let selected = library.id == d.selectedKnowledgeID
        let active = d.activeKnowledgeIDs.contains(library.id)
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 7) {
                Button {
                    d.selectedKnowledgeID = library.id
                    d.refreshKnowledge()
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(library.name)
                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                            .foregroundStyle(Color.ink)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 5) {
                            Text(tr("\(library.sources.count) 个来源", "\(library.sources.count) sources"))
                            Text("·")
                            Text(library.updatedAt, style: .date)
                        }
                        .font(.system(size: 10))
                        .foregroundStyle(Color.captionInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(d.knowledgeBusy)
                .accessibilityLabel(tr("选择知识库 \(library.name)", "Select library \(library.name)"))

                Toggle(isOn: Binding(
                    get: { d.activeKnowledgeIDs.contains(library.id) },
                    set: { _ in d.toggleKnowledgeLibrary(library.id) }
                )) {
                    EmptyView()
                }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Color.pine)
                .disabled(d.knowledgeBusy)
                .accessibilityLabel(tr("在当前项目中激活 \(library.name)", "Activate \(library.name) in this project"))
                .help(tr("当前项目激活，可多选", "Activate for this project; multiple selections allowed"))
            }

            HStack(spacing: 5) {
                Circle()
                    .fill(active ? Color.pine : Color.secondary.opacity(0.45))
                    .frame(width: 6, height: 6)
                Text(active ? tr("当前项目已激活", "Active in this project") : tr("未在当前项目激活", "Not active in this project"))
                    .font(.system(size: 10, weight: active ? .medium : .regular))
                    .foregroundStyle(active ? Color.pine : Color.captionInk)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(selected ? Color.selection : Color.clear, in: shape)
        .overlay(alignment: .leading) {
            if selected { Rectangle().fill(Color.pine).frame(width: 2, height: 26) }
        }
        .overlay(shape.stroke(Color.ink.opacity(selected ? 0.14 : 0), lineWidth: 0.75))
    }

    private func createLibrary() {
        guard !trimmedNewLibraryName.isEmpty, !d.knowledgeBusy else { return }
        d.createKnowledgeLibrary(name: trimmedNewLibraryName)
        newLibraryName = ""
    }

    // MARK: - Detail header and status

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("项目知识库", "Project Knowledge"))
                        .font(.system(size: 24, weight: .medium))
                    Text(tr("先检查来源，再手动构建；检索范围仅为当前项目激活库。", "Review sources before building manually. Search covers only libraries active in this project."))
                        .font(.callout)
                        .foregroundStyle(Color.captionInk)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    Label(
                        tr("当前项目激活 · \(d.activeKnowledgeIDs.count) 个库", "Active in Project · \(d.activeKnowledgeIDs.count)"),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.pine)
                    Text(activeLibraries.isEmpty
                         ? tr("尚未激活知识库", "No active libraries")
                         : activeLibraries.map(\.name).joined(separator: tr("、", ", ")))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.captionInk)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: 260, alignment: .leading)
                .padding(.leading, 18)
                .overlay(alignment: .leading) { Rectangle().fill(Color.rule).frame(width: 0.75) }
            }

            if d.knowledgeBusy || !d.knowledgeStatus.isEmpty {
                statusBanner
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
    }

    private var statusBanner: some View {
        HStack(alignment: .top, spacing: 9) {
            if d.knowledgeBusy {
                ProgressView()
                    .controlSize(.small)
                    .padding(.top, 2)
            } else {
                Image(systemName: statusIsError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .foregroundStyle(statusIsError ? Color.red : Color.pine)
            }
            Text(d.knowledgeStatus.isEmpty ? tr("正在处理知识库…", "Working on the knowledge base…") : d.knowledgeStatus)
                .font(.callout)
                .foregroundStyle(statusIsError ? Color.red : Color.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            statusIsError ? Color.red.opacity(0.08) : Color.selection,
            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
        )
    }

    // MARK: - Pending and indexed sources

    private var sourcesPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("来源与索引", "Sources & Index"))
                                .font(.system(size: 15, weight: .semibold))
                            Text(selectedLibrary?.name ?? tr("请先选择知识库", "Select a library first"))
                                .font(.system(size: 11))
                                .foregroundStyle(Color.captionInk)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                    }

                    Button {
                        d.pickKnowledgeFiles()
                    } label: {
                        Label(tr("选择文件进入待构建列表…", "Choose Files to Stage…"), systemImage: "plus.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canUseSelectedLibrary)
                    .help(tr("只暂存文件，不会自动建立索引", "Stages files only; indexing does not start automatically"))

                    Button {
                        d.buildKnowledge()
                    } label: {
                        Label(tr("构建 / 增量更新", "Build / Update Index"), systemImage: "hammer")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Primary())
                    .disabled(!canBuild)
                    .help(tr("直接构建待确认文件，并增量更新已索引来源", "Build pending files directly and incrementally update indexed sources"))

                    Button {
                        d.buildKnowledgeWithAgent()
                    } label: {
                        Label(tr("让内置 Agent 构建/更新", "Build with Built-in Agent"), systemImage: "cpu")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.pine)
                    .disabled(!canBuild)
                    .help(tr("确认后由内置 Agent 仅为当前待确认文件建立索引", "After confirmation, the built-in Agent indexes only the current pending files"))

                    Button {
                        d.authorizeKnowledgeAgentBuild()
                    } label: {
                        Label(tr("授权终端 Agent 构建/更新", "Authorize Terminal Agent Build"), systemImage: "terminal")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.pine)
                    .disabled(!canBuild)
                    .help(tr("单独授权 Agent 执行构建或增量更新", "Separately authorize the Agent to build or update the index"))

                    Text(tr("只有点击直接构建、确认内置 Agent 构建，或单独授权终端 Agent 后才会建立索引。选择文件、Agent 推荐与暂存都不会自动构建。",
                            "Indexing starts only after direct build, confirmed built-in Agent build, or a separate terminal Agent grant. Choosing, recommending, or staging files never starts a build automatically."))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.captionInk)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(15)

                Hairline()

                if selectedLibrary == nil {
                    ContentUnavailableView(
                        tr("尚未选择知识库", "No Library Selected"),
                        systemImage: "books.vertical",
                        description: Text(tr("从左侧选择或新建一个全局知识库。", "Select or create a global library on the left."))
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    LazyVStack(alignment: .leading, spacing: 19) {
                        sourceSection(
                            title: tr("待确认文件", "Pending Files"),
                            symbol: "clock.badge.questionmark",
                            note: tr("已加入待构建列表，尚未建立索引；可删除误选文件。", "Staged but not indexed. Remove anything selected by mistake."),
                            sources: pendingSources,
                            pending: true
                        )
                        sourceSection(
                            title: tr("已索引文件", "Indexed Files"),
                            symbol: "checkmark.seal",
                            note: tr("这些来源已进入索引；补充文件后仍需手动构建或更新。", "These sources are indexed. Added files still require a manual build or update."),
                            sources: indexedSources,
                            pending: false
                        )
                    }
                    .padding(15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.paper)
    }

    private func sourceSection(
        title: String,
        symbol: String,
        note: String,
        sources: [KnowledgeSource],
        pending: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Label(title, systemImage: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(pending ? Color.orange : Color.pine)
                Spacer()
                Text("\(sources.count)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.captionInk)
                    .monospacedDigit()
            }
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(Color.captionInk)
                .fixedSize(horizontal: false, vertical: true)

            if sources.isEmpty {
                Text(pending
                     ? tr("暂无待确认文件。选择文件或加入 Agent 推荐后会显示在这里。", "No pending files. Chosen files and staged Agent recommendations appear here.")
                     : tr("暂无已索引文件。检查后点击构建或授权 Agent 构建。", "No indexed files. Review sources, then build directly or authorize an Agent build."))
                    .font(.callout)
                    .foregroundStyle(Color.captionInk)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(sources, id: \.id) { source in
                    sourceRow(source)
                }
            }
        }
    }

    private func sourceRow(_ source: KnowledgeSource) -> some View {
        let pending = source.status == .pending
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: pending ? "doc" : "doc.text")
                    .font(.system(size: 15))
                    .foregroundStyle(pending ? Color.orange : Color.pine)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.originalName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(source.originalName)
                    Text(source.originalPath)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.captionInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(source.originalPath)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let url = d.knowledgeSourceURL(source) {
                    IconAction("folder", tr("在 Finder 中显示全局副本", "Show Global Copy in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                IconAction("trash", pending
                           ? tr("从待确认列表删除", "Remove from Pending Files")
                           : tr("从知识库删除来源", "Delete Source from Library")) {
                    d.removeKnowledgeSource(source.id)
                }
                .disabled(d.knowledgeBusy)
            }

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(pending ? Color.orange : Color.success)
                        .frame(width: 6, height: 6)
                    Text(pending ? tr("待构建", "Pending") : tr("已索引", "Indexed"))
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(pending ? Color.orange : Color.success)
                Text(ByteCountFormatter.string(fromByteCount: source.size, countStyle: .file))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.captionInk)
                Spacer(minLength: 0)
            }

            if let error = source.error, !error.isEmpty {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: - Agent discovery and active-library search

    private var agentAndSearchPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                agentSection
                Hairline()
                searchSection
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 320)
        .frame(maxHeight: .infinity)
        .background(.thinMaterial)
    }

    private var agentSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(tr("Agent 协助", "Agent Assistance"), systemImage: "terminal")
                .font(.system(size: 14, weight: .semibold))
            Text(tr("发现项目资料并加入暂存，不会自动建立索引。", "Find project material and stage it without automatically building an index."))
                .font(.system(size: 11))
                .foregroundStyle(Color.captionInk)
                .fixedSize(horizontal: false, vertical: true)

            Text(tr("资料发现要求", "Discovery Instructions"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.captionInk)
            TextField(
                tr("例如：寻找实验数据、结果表和相关代码", "For example: find experiment data, result tables, and related code"),
                text: $d.knowledgePrompt,
                axis: .vertical
            )
            .lineLimit(2...4)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))

            Button {
                d.discoverKnowledgeFiles()
            } label: {
                Label(tr("内置 Agent 找文件", "Find Files with Built-in Agent"), systemImage: "magnifyingglass.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Color.pine)
            .disabled(!canUseSelectedLibrary)

            Button {
                d.prepareKnowledgeTerminalTask()
            } label: {
                Label(tr("终端 Agent 协助", "Get Terminal Agent Assistance"), systemImage: "terminal")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!canUseSelectedLibrary)

            Divider().opacity(0.45)

            HStack {
                Text(tr("Agent 推荐的项目文件", "Recommended Project Files"))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(d.knowledgeRecommendations.count)")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Color.captionInk)
                    .monospacedDigit()
            }

            if d.knowledgeRecommendations.isEmpty {
                Text(tr("暂无推荐。可运行内置 Agent，或将资料发现要求交给终端 Agent。", "No recommendations yet. Use the built-in Agent or hand the discovery instructions to a terminal Agent."))
                    .font(.callout)
                    .foregroundStyle(Color.captionInk)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(d.knowledgeRecommendations, id: \.self) { path in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "doc.text")
                            .foregroundStyle(Color.pine)
                        Text(path)
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .help(path)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { Hairline() }
                }

                Button {
                    d.stageRecommendedKnowledgeFiles()
                } label: {
                    Label(tr("一键加入暂存", "Stage All Recommendations"), systemImage: "tray.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!canStageRecommendations)
                .help(tr("仅加入待确认列表，不会自动构建", "Adds to Pending Files only; no build starts automatically"))
            }
        }
    }

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(tr("搜索当前项目激活库", "Search Active Project Libraries"), systemImage: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(d.activeKnowledgeIDs.isEmpty
                 ? tr("请先在左侧激活至少一个知识库。", "Activate at least one library on the left first.")
                 : tr("检索 \(d.activeKnowledgeIDs.count) 个激活库，命中结果按相关分数展示。", "Search \(d.activeKnowledgeIDs.count) active libraries. Results include their relevance scores."))
                .font(.system(size: 11))
                .foregroundStyle(Color.captionInk)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 7) {
                TextField(tr("输入检索内容", "Search knowledge"), text: $d.knowledgeQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(searchKnowledge)
                Button(tr("搜索", "Search"), action: searchKnowledge)
                    .buttonStyle(.bordered)
                    .tint(Color.pine)
                    .disabled(!canSearch)
            }
            .onChange(of: d.knowledgeQuery) { _, _ in
                searchAttempted = false
            }

            if d.knowledgeHits.isEmpty {
                if d.activeKnowledgeIDs.isEmpty {
                    searchEmptyState(
                        title: tr("没有可搜索的激活库", "No Active Libraries to Search"),
                        note: tr("全局知识库只有激活后才属于当前项目的检索范围。", "A global library joins this project's search scope only after activation.")
                    )
                } else if searchAttempted {
                    searchEmptyState(
                        title: tr("没有找到匹配内容", "No Matching Results"),
                        note: tr("尝试更换关键词，或先构建、更新知识库索引。", "Try another query, or build or update the library index first.")
                    )
                } else {
                    searchEmptyState(
                        title: tr("检索已激活的知识", "Search Active Knowledge"),
                        note: tr("输入关键词并点击搜索；命中库名、文件名、片段和分数会显示在这里。", "Enter a query and search. Library names, file names, snippets, and scores appear here.")
                    )
                }
            } else {
                HStack {
                    Text(tr("搜索结果", "Results"))
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(tr("\(d.knowledgeHits.count) 条命中", "\(d.knowledgeHits.count) hits"))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.captionInk)
                }

                ForEach(Array(d.knowledgeHits.enumerated()), id: \.offset) { _, hit in
                    knowledgeHitRow(hit)
                }
            }
        }
    }

    private func searchKnowledge() {
        guard canSearch else { return }
        searchAttempted = true
        d.searchKnowledge()
    }

    private func searchEmptyState(title: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(Color.captionInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func knowledgeHitRow(_ hit: KnowledgeHit) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Label(hit.libraryName, systemImage: "books.vertical")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.pine)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(hit.libraryName)
                Spacer(minLength: 0)
                Text(tr("分数 ", "Score ") + String(format: "%.3f", hit.score))
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(Color.captionInk)
                    .monospacedDigit()
                    .fixedSize()
            }
            Text(hit.sourceName)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(hit.sourceName)
            Text(hit.snippet)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .lineSpacing(4)
                .lineLimit(7)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Hairline() }
    }
}
