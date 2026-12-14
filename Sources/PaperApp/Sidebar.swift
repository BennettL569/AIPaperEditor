import SwiftUI

struct Side: View {
    @Bindable var d: Desk
    @State private var workspaceHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            workspaceMenu.padding(.top, 4).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    heading(tr("论文", "Manuscript"))
                    ForEach(Array(d.chapters.enumerated()), id: \.element) { index, file in
                        let title = Document(path: file, body: d.notes[file] ?? "").title
                        SidebarItem(title: title, number: index + 1, active: d.path == file && d.area == .write) {
                            d.open(file)
                        }
                        .help(file)
                    }
                    SidebarItem(title: (d.entry as NSString).lastPathComponent, symbol: "doc.badge.gearshape",
                                active: d.path == d.entry && d.area == .write) { d.open(d.entry) }
                    heading(tr("研究资料", "Research")).padding(.top, 19)
                    ForEach([Area.data, .code, .idea, .files, .history]) { area in
                        SidebarItem(title: area.title, symbol: area.symbol, active: d.area == area) {
                            guard d.area != area else { return }
                            d.area = area
                            d.selecting = ""
                            d.answer = ""
                        }
                    }
                }
                .padding(.bottom, 8)
                .disabled(d.inProgress && d.flow == "research")
            }
            .scrollIndicators(.hidden)
            Divider().padding(.horizontal, 10).padding(.vertical, 8)
            Menu {
                Button(tr("导入进度…", "Import Progress…"), systemImage: "tray.and.arrow.down") { d.pickImportProgress() }
                Button(tr("导出进度…", "Export Progress…"), systemImage: "tray.and.arrow.up") { d.pickExportProgress() }
            } label: { menuRow(tr("项目进度", "Project Progress"), "archivebox") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            Menu {
                Button(tr("导入资料…", "Import Files…")) { d.pickImport(template: false) }
                Button(tr("导入 LaTeX 模板…", "Import LaTeX Template…")) { d.pickImport(template: true) }
            } label: { menuRow(tr("导入", "Import"), "plus.circle") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            SidebarItem(title: tr("设置", "Settings"), symbol: "gearshape") { d.sheet = .settings }
                .help(tr("设置  ⌘,", "Settings  ⌘,"))
        }
        .padding(.horizontal, 10).padding(.bottom, 11)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 11).padding(.bottom, 6)
    }

    private func menuRow(_ title: String, _ symbol: String) -> some View {
        SidebarMenuRow(title: title, symbol: symbol)
    }

    private var workspaceMenu: some View {
        Menu {
            Button(tr("新建工作区…", "New Workspace…")) { d.pickSpace(new: true) }
            Button(tr("打开工作区…", "Open Workspace…")) { d.pickSpace(new: false) }
            Button(tr("打开示例论文", "Open Sample Paper")) { d.change(.sample) }
            Divider()
            Button(tr("在 Finder 中显示", "Show in Finder")) { NSWorkspace.shared.open(d.ws.url) }
        } label: {
            HStack(spacing: 10) {
                Mark()
                VStack(alignment: .leading, spacing: 3) {
                    Text(d.ws.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(d.ws.url == Workspace.sample.url ? tr("示例工作区", "Sample workspace") : tr("本地工作区", "Local workspace"))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.primary.opacity(workspaceHovered ? 0.055 : 0),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle()).accessibilityElement(children: .combine)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .onHover { workspaceHovered = $0 }
    }
}

private struct SidebarMenuRow: View {
    let title: String
    let symbol: String
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .frame(width: 19).foregroundStyle(.secondary)
            Text(title).font(.system(size: 13))
            Spacer()
            Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(Color.primary.opacity(hovered ? 0.055 : 0),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct SidebarItem: View {
    let title: String
    var symbol: String?
    var number: Int?
    var active = false
    var action: () -> Void
    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            HStack(spacing: 10) {
                if let number {
                    Text(String(format: "%02d", number))
                        .font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(active ? Color.pine : .secondary).frame(width: 19)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                        .frame(width: 19).foregroundStyle(active ? Color.pine : .secondary)
                }
                Text(title).font(.system(size: 13, weight: active ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(active ? Color.pine : .primary)
            .padding(.horizontal, 10).frame(height: 34)
            .background(active ? Color.pine.opacity(contrast == .increased ? 0.22 : 0.12) : Color.primary.opacity(hovered ? 0.055 : 0),
                        in: shape)
            .overlay(shape.stroke(Color.pine.opacity(active && contrast == .increased ? 0.75 : 0), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovered = $0 }
        .accessibilityLabel(title).accessibilityAddTraits(active ? .isSelected : [])
    }
}
