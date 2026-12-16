import SwiftUI

private enum SettingsCategory: Hashable, CaseIterable, Identifiable {
    case general, api

    var id: Self { self }
    var title: String { self == .general ? tr("通用", "General") : tr("API 配置", "API Profiles") }
    var symbol: String { self == .general ? "gearshape" : "key" }
}

struct SettingsView: View {
    let d: Desk
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("appLanguage") private var language = "zh-Hans"
    @AppStorage("appTheme") private var theme = "system"
    @State private var showAPI: Bool
    @State private var editing: APIConfiguration?
    @State private var error: String?
    @State private var removing: APIConfiguration?
    @State private var removeKeyOnly = false
    @State private var release: ReleaseCheck?
    private enum CheckMethod { case github, localCLI }
    @State private var checking: CheckMethod?

    init(d: Desk, showAPI: Bool = false) {
        self.d = d
        _showAPI = State(initialValue: showAPI)
    }

    private var settings: APISettings { d.apiSettings }

    var body: some View {
        Group {
            if let editing {
                APIConfigurationEditor(settings: settings, initial: editing) { self.editing = nil }
            } else {
                NavigationSplitView {
                    categorySidebar
                        .navigationSplitViewColumnWidth(min: 164, ideal: 178, max: 198)
                } detail: {
                    VStack(spacing: 0) {
                        detailHeader
                        Divider()
                        if showAPI { profiles } else { general }
                        if let error {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 24).padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .navigationSplitViewStyle(.balanced)
            }
        }
        .frame(width: 724, height: 544)
        .background(Color.paper)
        .tint(Color.pine)
        .disabled(settings.busy)
        .interactiveDismissDisabled(settings.busy || editing != nil)
        .onChange(of: showAPI) { error = nil }
        .alert(removeKeyOnly ? tr("清除 API 密钥？", "Clear API Key?") : tr("删除 API 配置？", "Delete API Profile?"),
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { config in
            Button(tr("取消", "Cancel"), role: .cancel) {}
            Button(removeKeyOnly ? tr("清除", "Clear") : tr("删除", "Delete"), role: .destructive) {
                Task {
                    do {
                        if removeKeyOnly { try await settings.clearKey(config.id) }
                        else { try await settings.remove(config.id) }
                        error = nil
                    } catch { self.error = error.localizedDescription }
                }
            }
        } message: { config in
            Text(removeKeyOnly
                 ? tr("将移除「\(config.name)」的密钥，保留其余设置。", "Remove the key for “\(config.name)” and keep its other settings.")
                 : tr("「\(config.name)」及其密钥将永久删除。", "“\(config.name)” and its key will be permanently deleted."))
        }
        .task(id: checking) {
            guard let method = checking else { return }
            let result = method == .localCLI ? await ReleaseCheck.checkWithCLI() : await ReleaseCheck.check()
            guard !Task.isCancelled else { return }
            release = result
            checking = nil
        }
    }

    private var categorySelection: Binding<SettingsCategory?> {
        Binding(get: { showAPI ? .api : .general },
                set: { if let category = $0 { showAPI = category == .api } })
    }

    private var categorySidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("设置", "Settings")).font(.system(size: 22, weight: .medium))
                Spacer()
                IconAction("xmark", tr("关闭设置", "Close Settings")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14).frame(height: 58)
            List(selection: categorySelection) {
                ForEach(SettingsCategory.allCases) { category in
                    Label(category.title, systemImage: category.symbol)
                        .tag(category)
                        .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
        }
        .frame(maxHeight: .infinity)
        .background(Color.panel)
    }

    private var detailHeader: some View {
        HStack(spacing: 12) {
            Text(showAPI ? tr("API 配置", "API Profiles") : tr("通用", "General"))
                .font(.system(size: 22, weight: .medium))
            Spacer()
            if showAPI && !settings.configurations.isEmpty { addButton }
        }
        .padding(.horizontal, 24).frame(height: 64)
    }

    private var general: some View {
        Form {
            Section(tr("界面", "Interface")) {
                Picker(tr("语言", "Language"), selection: $language) {
                    Text(tr("跟随系统", "System Default")).tag("system")
                    Text("简体中文").tag("zh-Hans")
                    Text("English").tag("en")
                }
                LabeledContent(tr("外观", "Appearance")) {
                    Picker(tr("外观", "Appearance"), selection: $theme) {
                        Text(tr("跟随系统", "System")).tag("system")
                        Text(tr("浅色", "Light")).tag("light")
                        Text(tr("深色", "Dark")).tag("dark")
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 245)
                }
            }
            Section(tr("当前工作区", "Current Workspace")) {
                Picker(tr("LaTeX 编译引擎", "LaTeX Engine"), selection: Binding(get: { d.engine }, set: changeEngine)) {
                    ForEach(["XeLaTeX", "LuaLaTeX", "pdfLaTeX"], id: \.self) { Text($0) }
                }
            }
            Section(tr("版本更新", "Software Update")) {
                HStack {
                    Text("AIPaperEditor").fontWeight(.medium)
                    Text(ReleaseCheck.installed ?? tr("开发版", "Development build")).foregroundStyle(.secondary)
                    Spacer()
                    if checking != nil { ProgressView().controlSize(.small) }
                    Button(checking != nil ? tr("正在检查…", "Checking…") : tr("检查更新", "Check for Updates")) {
                        release = nil
                        checking = .github
                    }.disabled(checking != nil)
                }
                if let release {
                    Text(release.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Link(destination: ReleaseCheck.releases) {
                        Label(tr("在 GitHub 查看版本", "View Releases on GitHub"), systemImage: "arrow.up.right.square")
                    }
                    Spacer()
                    if (release == .inaccessible || release == .cliFailed), ReleaseCheck.ghPath != nil {
                        Button(tr("通过本机 gh 检查", "Check with Local gh")) { checking = .localCLI }
                            .help(tr("使用本机 GitHub CLI 的登录状态读取版本列表。", "Use your GitHub CLI sign-in to read releases."))
                            .disabled(checking != nil)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Color.paper)
    }

    private func changeEngine(_ engine: String) {
        do {
            try d.ws.write(".aipaper/engine", engine)
            d.engine = engine
            d.schedule()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    @ViewBuilder private var profiles: some View {
        if settings.configurations.isEmpty {
            ContentUnavailableView {
                Label(tr("添加第一个 API", "Add Your First API"), systemImage: "key")
            } description: {
                Text(tr("支持 OpenAI、Anthropic 和兼容 Chat Completions 的服务。", "Connect OpenAI, Anthropic, or a Chat Completions service."))
            } actions: { addButton }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(settings.configurations) { config in
                            if config.id != settings.configurations.first?.id {
                                Divider().padding(.leading, 42)
                            }
                            configurationRow(config)
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(Color.paper,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(contrast == .increased ? 0.45 : 0.10),
                                lineWidth: contrast == .increased ? 1 : 0.75))
                }
                Text(tr("每次发送前都会请你核对内容。终端独立登录，应用不会把密钥传给终端。",
                        "Review each request before sending. The terminal uses its own credentials."))
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(20)
        }
    }

    private var addButton: some View {
        Button {
            error = nil
            editing = APIConfiguration()
        } label: { Label(tr("添加 API", "Add API"), systemImage: "plus") }
            .buttonStyle(Primary())
    }

    private func configurationRow(_ config: APIConfiguration) -> some View {
        let active = settings.active?.id == config.id
        let hasKey = settings.hasKey(config)
        let detail = [config.profile.url?.host, config.name == config.model ? nil : config.model,
                      !hasKey ? tr("缺少密钥", "Key required") :
                        config.usesKeychain ? tr("钥匙串", "Keychain") : tr("仅本次运行", "Session only")]
            .compactMap { $0 }.joined(separator: "  ·  ")
        return HStack(spacing: 10) {
            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(active ? Color.pine : .secondary)
                .frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(config.name).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary).truncationMode(.middle)
            }.lineLimit(1).layoutPriority(1)
            Spacer(minLength: 12)
            if !hasKey {
                Button(tr("填写密钥", "Add Key")) { editing = config }
                    .controlSize(.small)
            } else if active {
                Text(tr("已激活", "Active")).font(.callout.weight(.medium)).foregroundStyle(Color.pine)
            } else {
                Button(tr("激活", "Activate")) {
                    do { try settings.activate(config.id); error = nil }
                    catch { self.error = error.localizedDescription }
                }.controlSize(.small)
            }
            IconAction("pencil", tr("编辑配置", "Edit Profile")) { error = nil; editing = config }
            Menu {
                if hasKey {
                    Button(tr("清除密钥…", "Clear Key…")) { removeKeyOnly = true; removing = config }
                }
                Button(tr("删除配置…", "Delete Profile…"), role: .destructive) {
                    removeKeyOnly = false
                    removing = config
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 28, height: 30)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(tr("更多配置操作", "More Profile Actions"))
        }.padding(.vertical, 13)
    }
}

private struct APIConfigurationEditor: View {
    let settings: APISettings
    let initial: APIConfiguration
    let close: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var draft: APIConfiguration
    @State private var key = ""
    @State private var activate: Bool
    @State private var error: String?

    init(settings: APISettings, initial: APIConfiguration, close: @escaping () -> Void) {
        self.settings = settings
        self.initial = initial
        self.close = close
        _draft = State(initialValue: initial)
        _activate = State(initialValue: settings.active == nil || settings.active?.id == initial.id)
    }

    private var isNew: Bool { !settings.configurations.contains(where: { $0.id == initial.id }) }
    private var canKeepKey: Bool {
        settings.hasKey(initial) && initial.provider == draft.provider &&
            initial.base == draft.normalized.base && initial.usesKeychain == draft.usesKeychain
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isNew ? tr("添加 API", "Add API") : tr("编辑 API", "Edit API"))
                .font(.system(size: 22, weight: .medium)).frame(height: 62)
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 14) {
                GridRow {
                    Text(tr("配置名称", "Profile Name"))
                    TextField(tr("默认使用模型名称", "Defaults to the model name"), text: $draft.name)
                }
                GridRow {
                    Text(tr("接口", "Provider"))
                    Picker(tr("接口", "Provider"), selection: $draft.provider) {
                        Text(tr("自定义", "Custom")).tag(Provider.custom)
                        Text("OpenAI").tag(Provider.openAI)
                        Text("Anthropic").tag(Provider.anthropic)
                    }.labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text("Base URL")
                    if draft.provider == .custom {
                        TextField("https://example.com/v1", text: $draft.base)
                            .autocorrectionDisabled()
                    } else {
                        Text(draft.profile.url?.absoluteString ?? "").textSelection(.enabled).foregroundStyle(.secondary)
                    }
                }
                GridRow {
                    Text(tr("模型", "Model"))
                    TextField(tr("输入服务商提供的模型 ID", "Enter the provider’s model ID"), text: $draft.model)
                        .autocorrectionDisabled()
                }
                GridRow {
                    Text(tr("API 密钥", "API Key"))
                    SecureField(canKeepKey ? tr("留空保留现有密钥", "Leave blank to keep the current key")
                               : tr("输入 API 密钥", "Enter an API key"), text: $key)
                }
                GridRow {
                    Text(tr("密钥存储", "Key Storage"))
                    Picker(tr("密钥存储", "Key Storage"), selection: $draft.usesKeychain) {
                        Text(tr("仅本次运行", "Session Only")).tag(false)
                        Text(tr("系统钥匙串", "Keychain")).tag(true)
                    }.labelsHidden().pickerStyle(.segmented)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(contrast == .increased ? 0.45 : 0.08),
                        lineWidth: contrast == .increased ? 1 : 0.75))
            .padding(.top, 18)
            .textFieldStyle(.roundedBorder)
            .onChange(of: draft.provider) { key = ""; draft.model = ""; error = nil }
            .onChange(of: draft.base) { key = ""; error = nil }
            if draft.provider == .custom {
                Text(tr("使用 Chat Completions 流式接口。仅本机地址允许 HTTP。", "Use Chat Completions with streaming. HTTP is allowed only on localhost."))
                    .font(.callout).foregroundStyle(.secondary).padding(.top, 12)
            }
            Text(draft.usesKeychain
                 ? tr("密钥存入本机钥匙串，确认发送后读取。", "The key is stored in this Mac’s Keychain and read after you confirm sending.")
                 : tr("退出应用后需重新输入密钥，其他配置将保留。", "Re-enter the key after relaunch. Other settings are kept."))
                .font(.callout).foregroundStyle(.secondary)
                .padding(.top, draft.provider == .custom ? 4 : 12)
            Spacer()
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red).padding(.bottom, 10)
            }
            Divider()
            HStack {
                if settings.active?.id != draft.id && !settings.configurations.isEmpty {
                    Toggle(tr("保存后激活", "Activate After Saving"), isOn: $activate)
                }
                Spacer()
                if settings.busy { ProgressView().controlSize(.small) }
                Button(tr("取消", "Cancel"), action: close).keyboardShortcut(.cancelAction)
                Button(tr("保存", "Save")) {
                    Task {
                        do {
                            try await settings.save(draft, key: key, activate: activate)
                            key = ""
                            close()
                        } catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }.frame(height: 65)
        }.padding(.horizontal, 24)
    }
}
