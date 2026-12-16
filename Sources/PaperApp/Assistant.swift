import SwiftUI

struct AssistantView: View {
    @Bindable var d: Desk
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var allowsQuestions: Bool { d.route == .api || d.route == .offline }
    private var question: Bool { allowsQuestions && d.asking }
    private var canSubmit: Bool { Self.canSubmit(d.prompt) && !d.knowledgePreparing }

    static func canSubmit(_ prompt: String) -> Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        guard canSubmit else { return }
        d.start()
    }

    private func stop() {
        // Keep a partial answer or draft available for review after cancellation.
        if d.flow == "ask" { d.discard() } else { d.finish() }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("写作助手", "Writing Assistant"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.ink)
                    Text(d.name)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.captionInk)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 8)
                IconAction("slider.horizontal.3", tr("管理 API 配置", "Manage API profiles")) { d.sheet = .apiSettings }
            }
            .padding(.horizontal, 16).frame(height: 54)
            .overlay(alignment: .bottom) { Hairline() }

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    source
                    if d.inProgress {
                        task
                    } else {
                        if !d.reply.isEmpty { response }
                        if !d.progress.isEmpty {
                            Text(d.progress).font(.system(size: 12)).foregroundStyle(Color.captionInk)
                                .lineSpacing(3).textSelection(.enabled)
                        }
                        if d.reply.isEmpty { suggestions }
                        if !d.undoSteps.isEmpty {
                            Button(tr("撤销上次保存或导入", "Undo last save or import"), systemImage: "arrow.uturn.backward") { d.undo() }
                                .buttonStyle(.link).font(.system(size: 12))
                        }
                    }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .animation(reduceMotion ? nil : Motion.page, value: d.inProgress)
                .animation(reduceMotion ? nil : Motion.page, value: d.reply.isEmpty)
            }
            .scrollBounceBehavior(.basedOnSize)
            if d.inProgress { controls } else { composer }
        }
        .background(Color.panel.opacity(0.46))
        .background(.ultraThinMaterial)
    }

    private var source: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(tr("运行方式", "SOURCE"))
            Picker(tr("来源", "Source"), selection: $d.route) {
                ForEach(Route.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().pickerStyle(.menu).disabled(d.inProgress)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: d.route) { _, _ in
                if !d.inProgress { d.progress = "" }
            }
            if d.route == .api {
                Button {
                    d.sheet = .apiSettings
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: d.profile.valid ? "checkmark.circle" : "exclamationmark.circle")
                        Text(d.apiSettings.active?.name ?? tr("添加 API 配置", "Add an API profile"))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .frame(minHeight: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Color.ink)
            }
            Text(explanation).font(.system(size: 11)).foregroundStyle(Color.captionInk)
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var explanation: String {
        switch d.route {
        case .offline: tr("使用预设内容演示，数据留在本机。", "Preset content. Everything stays on this Mac.")
        case .replay: tr("逐句回放示例草稿，不会启动终端。", "Replay a sample draft without launching a terminal.")
        case .live: tr("在本机终端运行任务，通过 paper-draft 送回草稿。", "Run the task locally and return drafts with paper-draft.")
        case .api:
            d.profile.valid ? d.profile.provider.title + " · " + d.profile.model :
                tr("发送前请激活 API 配置并填写密钥。", "Activate a profile with an API key before sending.")
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(tr("本章写作", "START WITH THIS SECTION"))
                .padding(.horizontal, 2).padding(.bottom, 8)
            if question {
                quick(tr("梳理本章结构", "Outline this section"),
                      tr("梳理本章结构，列出主要小节。", "Outline the headings in this section."))
                quick(tr("核对本章引用", "Check citations"),
                      tr("检查文献引用和交叉引用，标出需要复核的地方。", "Review citations and cross-references in this section."))
            } else {
                quick(tr("分析实验结果", "Analyze results"),
                      tr("请根据文中已有结果续写讨论并核算相对变化。", "Discuss the existing results and check the relative changes."))
                quick(tr("补充研究局限", "Discuss limitations"),
                      tr("请补充研究局限，不要虚构结果。", "Discuss limitations without inventing results."))
                quick(tr("讨论窗口长度", "Discuss window size"),
                      tr("讨论窗口长度对预测的影响。", "Discuss the effect of window size on predictions."))
            }
        }
    }

    private func quick(_ title: String, _ text: String) -> some View {
        WritingQuickAction(title: title) {
            d.prompt = text
            d.start()
        }
    }

    private var response: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(tr("回答", "Answer")).font(.system(size: 15, weight: .medium))
                Spacer()
                IconAction("doc.on.doc", tr("复制回答", "Copy answer")) { d.copy(d.reply) }
                if !d.inProgress {
                    IconAction("xmark", tr("清除回答", "Clear answer")) { d.reply = ""; d.progress = "" }
                }
            }
            Text(d.reply).font(.system(size: 13)).textSelection(.enabled).lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).frosted(12)
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
    }

    private var task: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                if d.phase == .writing { ProgressView().controlSize(.small) }
                else { Image(systemName: d.phase == .review ? "checkmark.circle" : "clock") }
                Text(d.phase == .paused ? tr("已暂停", "Paused") : d.progress)
                    .font(.system(size: 13, weight: .medium))
            }.foregroundStyle(Color.ink)
            if !d.prompt.isEmpty {
                Text(d.prompt).font(.system(size: 12)).foregroundStyle(Color.captionInk)
                    .lineSpacing(3).lineLimit(4)
            }
            if d.flow == "ask" {
                if !d.reply.isEmpty { response }
            } else {
                Text(tr("已收到 \(d.draft.count) 字 · 原稿未写入", "\(d.draft.count) characters · Original unchanged"))
                    .font(.system(size: 12)).foregroundStyle(Color.captionInk)
                if d.phase == .listening {
                    Button(tr("发送一条工具测试指令", "Send a test sentence")) {
                        d.perform {
                            if let id = d.receiving {
                                try d.ws.write(".aipaper/inbox/" + id + "/" + String(DispatchTime.now().uptimeNanoseconds),
                                               tr("这是一句来自草稿接收测试的文字。", "This is a test sentence from the draft tool."))
                            }
                        }
                    }
                    .buttonStyle(Secondary())
                }
                if !d.draft.isEmpty {
                    Text(d.draft).font(.system(size: 13)).textSelection(.enabled).lineSpacing(5)
                }
                if d.phase == .review {
                    Button(tr("复制草稿", "Copy draft")) { d.copy(d.draft) }
                        .buttonStyle(.link).font(.system(size: 12))
                }
            }
        }
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
    }

    private var controls: some View {
        HStack(spacing: 9) {
            if d.flow == "ask" {
                Spacer(minLength: 4)
            } else {
                Button(tr("放弃", "Discard")) { d.discard() }.buttonStyle(Secondary())
                Spacer(minLength: 4)
                if d.phase == .review {
                    Button(tr("接受并保存", "Accept & Save")) { d.save(accept: true) }
                        .buttonStyle(Primary()).disabled(d.changed)
                } else if d.route == .offline || d.route == .replay {
                    Button(d.phase == .paused ? tr("继续", "Resume") : tr("暂停", "Pause")) {
                        d.phase = d.phase == .paused ? .writing : .paused
                    }
                    .buttonStyle(Secondary())
                }
            }
            if d.phase != .review {
                AssistantSendButton(working: true, action: stop)
            }
        }
        .padding(14).background(.regularMaterial)
        .overlay(alignment: .top) { Hairline() }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(question ? tr("只读问答", "Read only") : d.insertAt == d.source.endIndex ? tr("插入文末", "End of file") : tr("插入正文末尾", "End of text"))
                Spacer(minLength: 0)
                Text(tr("⌘↩ 发送", "⌘↩ Send"))
            }
            .font(.system(size: 10)).foregroundStyle(Color.captionInk).padding(.horizontal, 2)

            VStack(alignment: .leading, spacing: 10) {
                if !d.contextPath.isEmpty {
                    HStack {
                        Label((d.contextPath as NSString).lastPathComponent, systemImage: "paperclip").lineLimit(1)
                        Spacer()
                        IconAction("xmark.circle.fill", tr("移除引用", "Remove reference")) { d.context = ""; d.contextPath = "" }
                    }
                    .font(.system(size: 11))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(Color.selection, in: RoundedRectangle(cornerRadius: 4))
                }
                TextField(question ? tr("针对本章提问…", "Ask about this section…") : tr("续写、分析或提问…", "Write, analyze, or ask…"),
                          text: $d.prompt, axis: .vertical)
                    .lineLimit(3...6).textFieldStyle(.plain).font(.system(size: 13))
                    .focused($focused).padding(.horizontal, 2)
                HStack(spacing: 9) {
                    referenceMenu
                    if allowsQuestions {
                        AssistantModePicker(selection: $d.asking)
                            .onChange(of: d.asking) { _, value in
                                if !value { d.reply = "" }
                                d.progress = ""
                            }
                    }
                    Spacer(minLength: 0)
                    AssistantSendButton(working: false, action: submit)
                        .disabled(!canSubmit)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help(tr("发送  ⌘↩", "Send  ⌘↩"))
                }
            }
            .padding(12)
            .frosted(12)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(focused ? Color.pine : Color.clear, lineWidth: focused ? 1.25 : 0))
            .shadow(color: Color.pine.opacity(focused ? 0.20 : 0), radius: 12)
            .animation(reduceMotion ? nil : Motion.hover, value: focused)
            if d.route == .api {
                Text(tr("请求发送前可核对内容", "Review before sending"))
                    .font(.system(size: 10)).foregroundStyle(Color.captionInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Hairline() }
    }

    private var referenceMenu: some View {
        Menu {
            ForEach(d.paths.filter { $0.hasPrefix("data/") || $0.hasPrefix("projects/") || $0.hasPrefix("research/") }, id: \.self) { file in
                Button(file) { d.attach(file) }
            }
            Divider()
            Button(tr("导入资料…", "Import Files…")) { d.pickImport(template: false) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus").font(.system(size: 11, weight: .medium))
                Text(tr("资料", "Reference")).font(.system(size: 11, weight: .medium))
            }
            .frame(minHeight: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .foregroundStyle(Color.captionInk)
        .accessibilityLabel(tr("引用研究资料", "Add reference")).help(tr("引用研究资料", "Add reference"))
    }
}

private struct AssistantSendButton: View {
    let working: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: working ? "stop.fill" : "arrow.up")
                .font(.system(size: working ? 11 : 15, weight: .bold))
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(AssistantSendButtonStyle())
        .accessibilityLabel(working ? tr("停止生成", "Stop generating") : tr("发送", "Send"))
        .help(working ? tr("停止生成", "Stop generating") : tr("发送", "Send"))
        .animation(reduceMotion ? nil : Motion.hover, value: working)
    }
}

private struct AssistantSendButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = Circle()
        configuration.label
            .foregroundStyle(Color.onAction)
            .background { FlowingGradient().clipShape(shape) }
            .overlay(shape.stroke(.white.opacity(0.34), lineWidth: 0.7))
            .shadow(color: Color.pine.opacity(enabled ? (hovered ? 0.34 : 0.20) : 0),
                    radius: hovered ? 10 : 6, y: 2)
            .brightness(configuration.isPressed ? -0.09 : hovered ? 0.05 : 0)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.94 : !reduceMotion && hovered ? 1.05 : 1)
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.38)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : Motion.hover, value: hovered)
            .animation(reduceMotion ? nil : Motion.hover, value: configuration.isPressed)
    }
}

struct AssistantModePicker: View {
    @Binding var selection: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var pressed = false

    private let segmentWidth: CGFloat = 46
    private let height: CGFloat = 26
    private let inset: CGFloat = 2

    private func select(_ asking: Bool) {
        guard selection != asking else { return }
        if reduceMotion {
            selection = asking
        } else {
            // A single thumb with one animated offset retargets from its current
            // presentation value when clicks arrive in quick succession.
            withAnimation(Motion.selection) { selection = asking }
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        }
    }

    private func option(_ asking: Bool) -> some View {
        Button {
            select(asking)
        } label: {
            Text(asking ? tr("问答", "Ask") : tr("起草", "Draft"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(selection == asking ? Color.onAction : Color.captionInk)
                .frame(width: segmentWidth, height: height - inset * 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(AssistantModeButtonStyle(pressed: $pressed))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.20), value: selection)
        .accessibilityLabel(asking ? tr("问答", "Ask") : tr("起草", "Draft"))
        .accessibilityAddTraits(selection == asking ? .isSelected : [])
    }

    private var track: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return shape
            .fill(Color.ink.opacity(scheme == .dark ? 0.20 : 0.055))
            .overlay {
                // Clipped, offset strokes form a restrained inner shadow rather
                // than an exterior border, like a shallow physical key bed.
                shape.stroke(.black.opacity(scheme == .dark ? 0.32 : 0.13), lineWidth: 1.6)
                    .blur(radius: 0.8).offset(y: 0.8).clipShape(shape)
            }
            .overlay {
                shape.stroke(.white.opacity(scheme == .dark ? 0.08 : 0.48), lineWidth: 1)
                    .blur(radius: 0.5).offset(y: -0.6).clipShape(shape)
            }
    }

    @ViewBuilder private var thumb: some View {
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        let surface = shape
            .fill(LinearGradient(colors: [Color.pine, Color.actionBlue],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                RadialGradient(colors: [.white.opacity(0.22), .white.opacity(0)],
                               center: .top, startRadius: 0, endRadius: 28)
                    .clipShape(shape)
            }
            .overlay {
                shape.stroke(LinearGradient(colors: [.white.opacity(0.46),
                                                     .white.opacity(0.10),
                                                     .black.opacity(0.12)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 0.65)
            }
            .shadow(color: Color.pine.opacity(scheme == .dark ? 0.34 : 0.28), radius: 5, y: 1.5)
            .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.14), radius: 1.5, y: 1)
            .frame(width: segmentWidth, height: height - inset * 2)

        if reduceMotion {
            surface
        } else {
            surface.keyframeAnimator(initialValue: AssistantThumbDynamics(), trigger: selection) { content, dynamics in
                content.scaleEffect(x: dynamics.horizontal, y: dynamics.vertical)
            } keyframes: { _ in
                KeyframeTrack(\.horizontal) {
                    CubicKeyframe(1.045, duration: 0.12)
                    SpringKeyframe(1, duration: 0.26)
                }
                KeyframeTrack(\.vertical) {
                    CubicKeyframe(0.975, duration: 0.12)
                    SpringKeyframe(1, duration: 0.26)
                }
            }
        }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            track
            thumb
                .padding(.leading, inset)
                .offset(x: selection ? segmentWidth : 0)
                .scaleEffect(!reduceMotion && pressed ? 0.965 : 1)
                .animation(reduceMotion ? nil : Motion.hover, value: pressed)
            HStack(spacing: 0) {
                option(false)
                option(true)
            }
            .padding(inset)
        }
        .frame(width: segmentWidth * 2 + inset * 2, height: height)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("任务类型", "Task"))
    }
}

private struct AssistantThumbDynamics {
    var horizontal = 1.0
    var vertical = 1.0
}

private struct AssistantModeButtonStyle: ButtonStyle {
    @Binding var pressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, value in pressed = value }
    }
}

private struct WritingQuickAction: View {
    let title: String
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title).font(.system(size: 13)).lineLimit(2)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(hovered ? Color.pine : Color.captionInk)
                    .opacity(hovered ? 1 : 0.45)
            }
            .padding(.horizontal, 7).frame(minHeight: 41)
            .background(LinearGradient(colors: [Color.pine.opacity(0.10), Color.glow.opacity(0.055)],
                                       startPoint: .leading, endPoint: .trailing)
                .opacity(hovered ? 1 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(alignment: .bottom) { Hairline().padding(.horizontal, 7) }
            .offset(x: !reduceMotion && hovered ? 2 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(Color.ink)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : Motion.hover, value: hovered)
    }
}
