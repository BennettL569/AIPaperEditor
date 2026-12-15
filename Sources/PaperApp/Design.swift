import SwiftUI
import Observation

/// Keep translations observable even inside a deeply nested body. Changing the
/// language must not recreate NSTextView, PDFView, a running shell or a sheet.
struct InterfaceLanguage: Observable, Sendable {
    static let shared = InterfaceLanguage()
    private let registrar = ObservationRegistrar()

    static func usesEnglish(_ selection: String, preferred: String?) -> Bool {
        selection == "system" ? !(preferred ?? "zh").hasPrefix("zh") : selection == "en"
    }

    var english: Bool {
        registrar.access(self, keyPath: \.english)
        return Self.usesEnglish(UserDefaults.standard.string(forKey: "appLanguage") ?? "zh-Hans",
                                preferred: Locale.preferredLanguages.first)
    }

    func languageChanged() {
        registrar.withMutation(of: self, keyPath: \.english) {}
    }
}

func tr(_ zh: String, _ en: String) -> String {
    InterfaceLanguage.shared.english ? en : zh
}

extension Area {
    var title: String {
        switch self {
        case .write: tr("论文编辑", "Manuscript")
        case .data: tr(rawValue, "Experiments")
        case .code: tr(rawValue, "Projects")
        case .idea: tr(rawValue, "Ideas")
        case .files: tr(rawValue, "Files")
        case .history: tr(rawValue, "History")
        }
    }
}

extension Route {
    var title: String {
        switch self {
        case .offline: tr(rawValue, "Offline demo")
        case .api: tr(rawValue, "API")
        case .replay: tr(rawValue, "Terminal demo")
        case .live: tr(rawValue, "Local terminal")
        }
    }
}

extension Color {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let pine = adaptive(0x145DC1, 0x7AB8FF)
    static let paper = adaptive(0xFFFFFF, 0x1D1F24)
    static let panel = adaptive(0xF3F6FB, 0x23262E)
    static let captionInk = adaptive(0x525D70, 0xB4BDCE)
    static let success = adaptive(0x17714B, 0x6ED8A2)
    static let actionBlue = Color(red: 0.078, green: 0.365, blue: 0.757)
}

@available(macOS 26, *)
private struct GlassSurface: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = radius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        view.cornerRadius = radius
    }
}

private struct FloatingSurface: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque || contrast == .increased {
            content.background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.stroke(.secondary))
        } else if #available(macOS 26, *) {
            content.background(GlassSurface(radius: radius))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        } else {
            content.background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.primary.opacity(0.12), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.10), radius: 10, y: 3)
        }
    }
}

extension View {
    func frosted(_ radius: CGFloat) -> some View {
        modifier(FloatingSurface(radius: radius))
    }
}

struct Primary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14).frame(minHeight: 30)
            .foregroundStyle(.white)
            .background(Color.actionBlue, in: shape)
            .contentShape(shape)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}

struct IconAction: View {
    let symbol: String
    let label: String
    let on: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ symbol: String, _ label: String, _ on: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.on = on
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                .frame(width: 30, height: 30)
                .background(on ? Color.pine.opacity(contrast == .increased ? 0.22 : 0.12) : Color.primary.opacity(hovered ? 0.07 : 0), in: Circle())
                .overlay {
                    if on && contrast == .increased { Circle().stroke(Color.pine, lineWidth: 1) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(on ? Color.pine : .secondary)
        .onHover { hovered = $0 }
        .help(label).accessibilityLabel(label)
    }
}

/// A manuscript with a glint of light at the corner, shared with the app icon.
struct Mark: View {
    var body: some View {
        Image(systemName: "doc.text.fill").font(.system(size: 18, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(Color.actionBlue,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "sparkle").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white).shadow(color: .indigo, radius: 2)
                    .padding(2)
            }
            .accessibilityHidden(true)
    }
}
