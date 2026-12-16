import SwiftUI

struct Side: View {
    @Bindable var d: Desk
    @State private var workspaceHovered = false
    @Namespace private var selectionSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            workspaceMenu.padding(.top, 10).padding(.bottom, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    heading(tr("论文", "Manuscript"))
                    ForEach(Array(d.chapters.enumerated()), id: \.element) { index, file in
                        let title = Document(path: file, body: d.notes[file] ?? "").title
                        SidebarItem(title: title, number: index + 1, namespace: selectionSpace, active: d.path == file && d.area == .write) {
                            d.open(file)
                        }
                        .help(file)
                    }
                    SidebarItem(title: (d.entry as NSString).lastPathComponent, symbol: "doc.badge.gearshape",
                                namespace: selectionSpace, active: d.path == d.entry && d.area == .write) { d.open(d.entry) }
                    heading(tr("研究", "Research")).padding(.top, 20)
                    ForEach([Area.data, .code, .idea, .knowledge]) { area in
                        SidebarItem(title: area.title, symbol: area.symbol, namespace: selectionSpace, active: d.area == area) {
                            select(area)
                        }
                    }
                    heading(tr("工作区", "Workspace")).padding(.top, 20)
                    ForEach([Area.files, .history]) { area in
                        SidebarItem(title: area.title, symbol: area.symbol, namespace: selectionSpace, active: d.area == area) {
                            select(area)
                        }
                    }
                }
                .padding(.bottom, 12)
                .disabled(d.inProgress && (d.flow == "research" || d.flow == "knowledgeDiscover"))
            }
            .scrollIndicators(.hidden)
            Hairline().padding(.vertical, 9)
            SidebarItem(title: tr("设置", "Settings"), symbol: "gearshape") { d.sheet = .settings }
                .help(tr("设置  ⌘,", "Settings  ⌘,"))
        }
        .padding(.horizontal, 12).padding(.bottom, 10)
        .background(Color.panel.opacity(0.52))
        .background(.ultraThinMaterial)
        .animation(reduceMotion ? nil : Motion.selection, value: d.path)
        .animation(reduceMotion ? nil : Motion.selection, value: d.area)
    }

    private func select(_ area: Area) {
        guard d.area != area else { return }
        let update = {
            d.area = area
            d.selecting = ""
            d.answer = ""
        }
        // Sidebar selection has its own scoped matched-geometry animation.
        // Do not interpolate AppKit split-view geometry during page changes.
        update()
    }

    private func heading(_ title: String) -> some View {
        SectionLabel(title)
            .padding(.horizontal, 8).padding(.bottom, 7)
    }

    private var workspaceMenu: some View {
        Menu {
            Button(tr("新建工作区…", "New Workspace…"), systemImage: "plus") { d.pickSpace(new: true) }
            Button(tr("打开工作区…", "Open Workspace…"), systemImage: "folder") { d.pickSpace(new: false) }
            Button(tr("打开示例论文", "Open Sample Paper"), systemImage: "doc.text") { d.change(.sample) }
            Divider()
            Button(tr("导入资料…", "Import Files…"), systemImage: "tray.and.arrow.down") { d.pickImport(template: false) }
            Button(tr("导入 LaTeX 模板…", "Import LaTeX Template…"), systemImage: "doc.badge.plus") { d.pickImport(template: true) }
            Divider()
            Button(tr("导入进度…", "Import Progress…"), systemImage: "arrow.down.doc") { d.pickImportProgress() }
            Button(tr("导出进度…", "Export Progress…"), systemImage: "archivebox") { d.pickExportProgress() }
            Divider()
            Button(tr("在 Finder 中显示", "Show in Finder"), systemImage: "folder") { NSWorkspace.shared.open(d.ws.url) }
        } label: {
            HStack(spacing: 10) {
                Mark()
                VStack(alignment: .leading, spacing: 3) {
                    Text(d.ws.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Text(d.ws.url == Workspace.sample.url ? tr("示例工作区", "Sample workspace") : tr("本地工作区", "Local workspace"))
                        .font(.system(size: 10)).foregroundStyle(Color.captionInk)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.captionInk)
            }
            .padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 46)
            .background(Color.ink.opacity(workspaceHovered ? 0.045 : 0),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle()).accessibilityElement(children: .combine)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .onHover { workspaceHovered = $0 }
    }
}

private struct SidebarItem: View {
    let title: String
    var symbol: String?
    var number: Int?
    var namespace: Namespace.ID?
    var active = false
    var action: () -> Void
    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String, symbol: String? = nil, number: Int? = nil,
         namespace: Namespace.ID? = nil, active: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.number = number
        self.namespace = namespace
        self.active = active
        self.action = action
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Button(action: action) {
            HStack(spacing: 9) {
                if let number {
                    Text(String(format: "%02d", number))
                        .font(.system(size: 10, weight: .medium, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(active ? Color.pine : Color.captionInk).frame(width: 22, alignment: .leading)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                        .frame(width: 22).foregroundStyle(active ? Color.ink : Color.captionInk)
                }
                Text(title).font(.system(size: 13, weight: active ? .medium : .regular)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 9).frame(height: 33)
            .background {
                if active {
                    let selected = shape.fill(LinearGradient(
                        colors: [Color.pine.opacity(0.22), Color.glow.opacity(0.09)],
                        startPoint: .leading, endPoint: .trailing))
                    if let namespace {
                        selected.matchedGeometryEffect(id: "active-item", in: namespace)
                    } else { selected }
                } else {
                    shape.fill(Color.ink.opacity(hovered ? 0.045 : 0))
                }
            }
            .overlay(alignment: .leading) {
                if active {
                    Capsule().fill(Color.pine).frame(width: 2.5, height: 16)
                        .shadow(color: Color.pine.opacity(0.65), radius: 5)
                }
            }
            .overlay(shape.stroke(Color.ink.opacity(active && contrast == .increased ? 0.65 : 0), lineWidth: 1))
            .shadow(color: Color.pine.opacity(active ? 0.12 : 0), radius: 8, y: 2)
            .offset(x: !reduceMotion && hovered && !active ? 2 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovered = $0 }
        .animation(reduceMotion ? nil : Motion.hover, value: hovered)
        .accessibilityLabel(title).accessibilityAddTraits(active ? .isSelected : [])
    }
}
