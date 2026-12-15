import SwiftUI

struct AssistantView: View {
    @Bindable var d: Desk
    @FocusState private var focused: Bool

    private var allowsQuestions: Bool { d.route == .api || d.route == .offline }
    private var question: Bool { allowsQuestions && d.asking }
    private var canSubmit: Bool { Self.canSubmit(d.prompt) }

    static func canSubmit(_ prompt: String) -> Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        guard canSubmit else { return }
        d.start()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Color.pine)
                Text(tr("AI 助手", "AI Assistant")).font(.system(size: 15, weight: .semibold))
                Spacer()
                IconAction("slider.horizontal.3", tr("管理 API 配置", "Manage API profiles")) { d.sheet = .apiSettings }
            }
            .padding(.horizontal, 17).frame(height: 48)
            .overlay(alignment: .bottom) { Divider().opacity(0.5) }
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    source
                    if d.inProgress {
                        task
                    } else {
                        if !d.reply.isEmpty { response }
                        if !d.progress.isEmpty {
                            Text(d.progress).font(.callout).foregroundStyle(Color.captionInk).textSelection(.enabled)
                        }
                        if d.reply.isEmpty { suggestions }
                        if !d.undoSteps.isEmpty {
                            Button(tr("撤销上次保存或导入", "Undo last save or import"), systemImage: "arrow.uturn.backward") { d.undo() }
                                .buttonStyle(.link)
                        }
                    }
                }
                .padding(17).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            if d.inProgress { controls } else { composer }
        }
        // The system inspector supplies its adaptive translucent material.
        // Keep this content clear so it is not covered by a custom panel color.
        .background(.clear)
    }

    private var source: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker(tr("来源", "Source"), selection: $d.route) {
                ForEach(Route.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .controlSize(.large).labelsHidden().disabled(d.inProgress)
            .onChange(of: d.route) { _, _ in
                if !d.inProgress { d.progress = "" }
            }
            if d.route == .api {
                Button {
                    d.sheet = .apiSettings
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: d.profile.valid ? "checkmark.circle.fill" : "exclamationmark.circle")
                        Text(d.apiSettings.active?.name ?? tr("添加 API 配置", "Add an API profile"))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }
                .buttonStyle(.plain).foregroundStyle(Color.pine)
            }
            Text(explanation).font(.system(size: 12)).foregroundStyle(Color.captionInk)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var explanation: String {
        switch d.route {
        case .offline: tr("仅演示预设任务，内容留在本机。", "Preset tasks only. Everything stays on this Mac.")
        case .replay: tr("逐句回放示例草稿，不会启动 CLI。", "Replay a draft sentence by sentence without launching a CLI.")
        case .live: tr("手动将任务交给本机终端，使用 paper-draft 接收草稿。", "Run the task in your terminal and send drafts with paper-draft.")
        case .api:
            d.profile.valid ? d.profile.provider.title + " · " + d.profile.model :
                tr("发送前请在设置中激活配置并填写密钥。", "Activate a profile with an API key in Settings.")
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tr("建议任务", "Suggestions")).font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.captionInk).padding(.bottom, 6)
            if question {
                quick(tr("梳理本章结构", "Outline this section"), "list.bullet.indent",
                      tr("梳理本章结构，列出主要小节。", "Outline the headings in this section."))
                quick(tr("核对本章引用", "Check citations"), "quote.opening",
                      tr("检查文献引用和交叉引用，标出需要复核的地方。", "Review citations and cross-references in this section."))
            } else {
                quick(tr("分析实验结果", "Analyze results"), "chart.bar",
                      tr("请根据文中已有结果续写讨论并核算相对变化。", "Discuss the existing results and check the relative changes."))
                quick(tr("补充研究局限", "Discuss limitations"), "text.append",
                      tr("请补充研究局限，不要虚构结果。", "Discuss limitations without inventing results."))
                quick(tr("讨论窗口长度", "Discuss window size"), "waveform.path.ecg",
                      tr("讨论窗口长度对预测的影响。", "Discuss the effect of window size on predictions."))
            }
        }
    }

    private func quick(_ title: String, _ symbol: String, _ text: String) -> some View {
        Button {
            d.prompt = text
            d.start()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 17).foregroundStyle(Color.pine)
                Text(title).lineLimit(2)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6).frame(minHeight: 34).contentShape(Rectangle())
        }
        .buttonStyle(.borderless).foregroundStyle(.primary)
    }

    private var response: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(tr("回答", "Answer")).font(.headline)
                Spacer()
                IconAction("doc.on.doc", tr("复制回答", "Copy answer")) { d.copy(d.reply) }
                if !d.inProgress {
                    IconAction("xmark", tr("清除回答", "Clear answer")) { d.reply = ""; d.progress = "" }
                }
            }
            Text(d.reply).textSelection(.enabled).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var task: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if d.phase == .writing { ProgressView().controlSize(.small) }
                else { Image(systemName: d.phase == .review ? "checkmark.circle" : "clock") }
                Text(d.phase == .paused ? tr("已暂停", "Paused") : d.progress).fontWeight(.semibold)
            }.foregroundStyle(Color.pine)
            if !d.prompt.isEmpty { Text(d.prompt).font(.callout).lineLimit(4) }
            if d.flow == "ask" {
                if !d.reply.isEmpty { response }
            } else {
                Text(tr("已收到 \(d.draft.count) 字 · 原稿未写入", "\(d.draft.count) characters · Original unchanged"))
                    .font(.callout).foregroundStyle(Color.captionInk)
                if d.phase == .listening {
                    Button(tr("发送一条工具测试指令", "Send a test sentence")) {
                        d.perform {
                            if let id = d.receiving {
                                try d.ws.write(".aipaper/inbox/" + id + "/" + String(DispatchTime.now().uptimeNanoseconds),
                                               tr("这是一句来自草稿接收测试的文字。", "This is a test sentence from the draft tool."))
                            }
                        }
                    }
                }
                if !d.draft.isEmpty { Text(d.draft).textSelection(.enabled).lineSpacing(4) }
                if d.phase == .review { Button(tr("复制草稿", "Copy draft")) { d.copy(d.draft) } }
            }
        }
    }

    private var controls: some View {
        HStack {
            if d.flow == "ask" {
                Button(tr("停止回答", "Stop")) { d.discard() }
            } else {
                Button(tr("放弃", "Discard")) { d.discard() }
                Spacer(minLength: 4)
                if d.phase == .review {
                    Button(tr("接受并保存", "Accept & Save")) { d.save(accept: true) }
                        .buttonStyle(Primary()).disabled(d.changed)
                } else {
                    if d.route == .offline || d.route == .replay {
                        Button(d.phase == .paused ? tr("继续", "Resume") : tr("暂停", "Pause")) {
                            d.phase = d.phase == .paused ? .writing : .paused
                        }
                    }
                    Button(tr("结束", "Finish")) { d.finish() }.buttonStyle(Primary())
                }
            }
        }
        .padding(14)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text").accessibilityHidden(true)
                Text(d.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(question ? tr("只读", "Read only") : d.insertAt == d.source.endIndex ? tr("文末", "End of file") : tr("正文末尾", "End of text"))
            }
            .font(.system(size: 12)).foregroundStyle(Color.captionInk).padding(.horizontal, 5)
            VStack(alignment: .leading, spacing: 11) {
                if !d.contextPath.isEmpty {
                    HStack {
                        Label((d.contextPath as NSString).lastPathComponent, systemImage: "paperclip").lineLimit(1)
                        Spacer()
                        IconAction("xmark.circle.fill", tr("移除引用", "Remove reference")) { d.context = ""; d.contextPath = "" }
                    }
                    .padding(.leading, 7).background(Color.pine.opacity(0.08), in: Capsule())
                }
                TextField(question ? tr("针对本章提问…", "Ask about this section…") : tr("告诉 AI 你想做什么…", "Describe your task…"),
                          text: $d.prompt, axis: .vertical)
                    .lineLimit(3...6).textFieldStyle(.plain).font(.system(size: 14))
                    .focused($focused).padding(.horizontal, 4)
                HStack(spacing: 7) {
                    referenceMenu
                    if allowsQuestions {
                        Picker(tr("任务类型", "Task"), selection: $d.asking) {
                            Text(tr("起草", "Draft")).tag(false)
                            Text(tr("问答", "Ask")).tag(true)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                        .onChange(of: d.asking) { _, value in
                            if !value { d.reply = "" }
                            d.progress = ""
                        }
                    }
                    Spacer(minLength: 0)
                    sendButton
                        .disabled(!canSubmit)
                        .keyboardShortcut(.return, modifiers: .command)
                        .accessibilityLabel(tr("发送", "Send")).help(tr("发送  ⌘↩", "Send  ⌘↩"))
                }
            }
            .padding(12)
            .frosted(21)
            .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(Color.pine.opacity(focused ? 0.6 : 0), lineWidth: 1.5))
            if d.route == .api {
                Text(tr("发送前可核对内容", "Review before sending")).font(.caption).foregroundStyle(Color.captionInk)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(13)
    }

    @ViewBuilder private var sendButton: some View {
        let button = Button(action: submit) {
            Image(systemName: "arrow.up")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }

        if #available(macOS 26, *) {
            button.buttonStyle(.glassProminent).buttonBorderShape(.circle).tint(Color.actionBlue)
        } else {
            button.buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(Color.actionBlue, in: Circle())
                .opacity(canSubmit ? 1 : 0.4)
        }
    }

    private var referenceMenu: some View {
        Menu {
            ForEach(d.paths.filter { $0.hasPrefix("data/") || $0.hasPrefix("projects/") || $0.hasPrefix("research/") }, id: \.self) { file in
                Button(file) { d.attach(file) }
            }
            Divider()
            Button(tr("导入资料…", "Import Files…")) { d.pickImport(template: false) }
        } label: {
            Image(systemName: "plus").font(.system(size: 15, weight: .medium))
                .frame(width: 28, height: 28).contentShape(Circle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(tr("引用研究资料", "Add reference")).help(tr("引用研究资料", "Add reference"))
    }
}
