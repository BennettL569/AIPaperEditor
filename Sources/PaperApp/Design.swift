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
        case .knowledge: tr(rawValue, "Knowledge")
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

    // Cool graphite with an electric violet accent. Broad surfaces stay quiet;
    // cyan appears only in reflected light and primary-action gradients.
    static let pine = adaptive(0x6656E8, 0xA796FF)
    static let glow = adaptive(0x258FAF, 0x49C4E5)
    // Neighboring violet, indigo and cyan tones enrich the animated actions
    // without introducing an unrelated accent hue.
    static let flowViolet = adaptive(0x7B5BDD, 0x9B82F5)
    static let flowIndigo = adaptive(0x5269D8, 0x748BED)
    static let flowSky = adaptive(0x328FBE, 0x62B9E2)
    static let flowLilac = adaptive(0x8968DF, 0xB093F4)
    static let ink = adaptive(0x191B26, 0xF5F6FC)
    static let paper = adaptive(0xF7F8FC, 0x12141D)
    static let canvas = adaptive(0xE9ECF4, 0x07080D)
    static let panel = adaptive(0xE2E6F0, 0x10121B)
    static let raised = adaptive(0xFFFFFF, 0x1A1D29)
    static let selection = adaptive(0xDDE1F7, 0x292840)
    static let rule = adaptive(0xCBD1E1, 0x303448)
    static let captionInk = adaptive(0x626A7E, 0x9BA4BA)
    static let success = adaptive(0x16866B, 0x3BC99A)
    static let actionBlue = adaptive(0x6656E8, 0x7563E8)
    static let onAction = adaptive(0xFFFFFF, 0xFFFFFF)
}

struct Motion {
    static let hover = Animation.snappy(duration: 0.18)
    static let selection = Animation.spring(duration: 0.34, bounce: 0.18)
    static let page = Animation.smooth(duration: 0.32)
}

/// A shared two-dimensional color stream for primary controls and the workspace mark.
/// Every interior color region drifts independently in X and Y, while the whole
/// field randomly translates and turns. Random color layouts crossfade smoothly.
struct FlowingGradient: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var seed = Double.random(in: 0..<10_000)

    private let gridSize = 5
    private let palette: [Color] = [
        .actionBlue, .flowViolet, .flowIndigo,
        .flowSky, .glow, .flowLilac, .pine
    ]

    private func random(_ step: Int, channel: Int) -> Double {
        let value = sin(Double(step) * 127.1 + Double(channel) * 311.7 + seed * 0.743) * 43_758.5453
        return value - floor(value)
    }

    private func smoothNoise(_ time: Double, channel: Int) -> Double {
        let position = time + seed * 0.17 + Double(channel) * 11.3
        let lower = floor(position)
        let fraction = position - lower
        let blend = fraction * fraction * (3 - 2 * fraction)
        let first = random(Int(lower), channel: channel)
        let second = random(Int(lower) + 1, channel: channel)
        return first + (second - first) * blend
    }

    private func smoothStep(_ value: Double) -> Double {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }

    private func meshPoints(time: Double) -> [SIMD2<Float>] {
        let last = gridSize - 1
        var points: [SIMD2<Float>] = []
        for row in 0..<gridSize {
            for column in 0..<gridSize {
                let index = row * gridSize + column
                let baseX = Double(column) / Double(last)
                let baseY = Double(row) / Double(last)
                let isCorner = (row == 0 || row == last) && (column == 0 || column == last)
                if isCorner {
                    points.append(SIMD2(Float(baseX), Float(baseY)))
                    continue
                }

                // Independent time scales and noise channels give each region a
                // different, slowly changing velocity instead of a shared drift.
                let speedX = 0.10 + random(index, channel: 500) * 0.08
                let speedY = 0.10 + random(index, channel: 501) * 0.08
                let noiseX = smoothNoise(time * speedX, channel: 300 + index * 2) - 0.5
                let noiseY = smoothNoise(time * speedY, channel: 301 + index * 2) - 0.5
                var x = baseX
                var y = baseY
                if row == 0 || row == last {
                    x += noiseX * 0.24  // Edge points slide along their boundary.
                } else if column == 0 || column == last {
                    y += noiseY * 0.24
                } else {
                    x += noiseX * 0.24  // Interior points roam in both directions.
                    y += noiseY * 0.24
                }
                points.append(SIMD2(Float(min(max(x, 0), 1)), Float(min(max(y, 0), 1))))
            }
        }
        return points
    }

    private func meshColors(epoch: Int) -> [Color] {
        (0..<(gridSize * gridSize)).map { index in
            let pick = Int(random(epoch * 41 + index, channel: 120 + index) * Double(palette.count))
            return palette[min(pick, palette.count - 1)]
        }
    }

    private func coverageScale(width: CGFloat, height: CGFloat, angle: Double,
                               driftX: CGFloat, driftY: CGFloat) -> CGFloat {
        // Find the scale whose rotated rectangle still contains every corner of
        // the control, including the independent two-dimensional translation.
        let radians = angle * Double.pi / 180
        let cosine = abs(cos(radians))
        let sine = abs(sin(radians))
        let halfWidth = Double(width) / 2
        let halfHeight = Double(height) / 2
        let dx = Double(driftX)
        let dy = Double(driftY)
        let horizontal = (cosine * halfWidth + sine * halfHeight +
                          abs(cosine * dx + sine * dy)) / halfWidth
        let vertical = (sine * halfWidth + cosine * halfHeight +
                        abs(-sine * dx + cosine * dy)) / halfHeight
        return CGFloat(max(1.2, max(horizontal, vertical) * 1.06))
    }

    var body: some View {
        if reduceMotion {
            LinearGradient(colors: [Color.actionBlue, Color.flowIndigo, Color.glow],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                GeometryReader { proxy in
                    let width = max(proxy.size.width, 1)
                    let height = max(proxy.size.height, 1)
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    let points = meshPoints(time: time)

                    // Layouts are spatially random, not merely shuffled along an
                    // axis. The next layout is opaque at the epoch boundary.
                    let colorClock = time / 5.8 + seed * 0.31
                    let epoch = Int(floor(colorClock))
                    let fraction = colorClock - floor(colorClock)
                    let transitionStart = 0.45 + random(epoch, channel: 90) * 0.30
                    let blend = smoothStep((fraction - transitionStart) / (1 - transitionStart))
                    let turn = (smoothNoise(time * 0.08, channel: 2) - 0.5) * 240
                    let driftX = (smoothNoise(time * 0.10, channel: 3) - 0.5) * width * 0.34
                    let driftY = (smoothNoise(time * 0.11, channel: 4) - 0.5) * height * 0.52
                    let scale = coverageScale(width: width, height: height, angle: turn,
                                              driftX: driftX, driftY: driftY)
                    ZStack {
                        MeshGradient(width: gridSize, height: gridSize,
                                     points: points, colors: meshColors(epoch: epoch))
                        MeshGradient(width: gridSize, height: gridSize,
                                     points: points, colors: meshColors(epoch: epoch + 1))
                            .opacity(blend)
                    }
                    .frame(width: width, height: height)
                    .scaleEffect(scale)
                    .rotationEffect(.degrees(turn))
                    .offset(x: driftX, y: driftY)
                }
                .clipped()
            }
        }
    }
}

/// A slow, defocused wash visible only through transparent utility surfaces.
/// It never sits above editable content and respects both accessibility switches.
struct AmbientBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Color.canvas
            if !reduceTransparency {
                // Paint only the backdrop. No SwiftUI layout or ancestor view
                // participates in an infinite animation transaction.
                TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion)) { timeline in
                    Canvas { context, size in
                        let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                        let drift = (sin(time * .pi / 10) + 1) / 2
                        let violetRadius = max(240, size.width * 0.28)
                        let cyanRadius = max(210, size.width * 0.23)
                        let violet = CGPoint(x: size.width * (0.34 - drift * 0.12),
                                             y: size.height * (-0.04 + drift * 0.06))
                        let cyan = CGPoint(x: size.width * (0.83 + drift * 0.05),
                                           y: size.height * (0.91 - drift * 0.08))
                        for (center, radius, color) in [
                            (violet, violetRadius, Color.pine.opacity(scheme == .dark ? 0.20 : 0.18)),
                            (cyan, cyanRadius, Color.glow.opacity(scheme == .dark ? 0.14 : 0.16))
                        ] {
                            let rect = CGRect(x: center.x - radius, y: center.y - radius,
                                              width: radius * 2, height: radius * 2)
                            context.fill(Path(ellipseIn: rect), with: .radialGradient(
                                Gradient(colors: [color, color.opacity(0)]), center: center,
                                startRadius: 0, endRadius: radius))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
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
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let edge = LinearGradient(
            colors: [.white.opacity(scheme == .dark ? 0.20 : 0.82),
                     Color.pine.opacity(0.16), Color.rule.opacity(0.45)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        if opaque || contrast == .increased {
            content.clipShape(shape)
                .background(Color.raised, in: shape)
                .overlay(shape.stroke(Color.rule, lineWidth: 1))
        } else if #available(macOS 26, *) {
            content.clipShape(shape)
                .background(Color.paper.opacity(0.26), in: shape)
                .background(GlassSurface(radius: radius))
                .overlay(shape.stroke(edge, lineWidth: 0.8))
                .shadow(color: Color.pine.opacity(0.08), radius: 18, y: 7)
                .shadow(color: .black.opacity(scheme == .dark ? 0.30 : 0.10), radius: 12, y: 5)
        } else {
            content.clipShape(shape)
                .background(.thinMaterial, in: shape)
                .overlay(shape.stroke(edge, lineWidth: 0.8))
                .shadow(color: Color.pine.opacity(0.08), radius: 16, y: 6)
                .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
        }
    }
}

extension View {
    func frosted(_ radius: CGFloat = 12) -> some View {
        modifier(FloatingSurface(radius: radius))
    }
}

struct Primary: ButtonStyle {
    var compact = false
    var flowing = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
        configuration.label.font(.system(size: compact ? 11 : 12, weight: .semibold))
            .imageScale(compact ? .small : .medium)
            .padding(.horizontal, compact ? 10 : 14).frame(minHeight: compact ? 26 : 31)
            .foregroundStyle(Color.onAction)
            .background {
                if flowing {
                    FlowingGradient().clipShape(shape)
                } else {
                    LinearGradient(colors: [Color.actionBlue, Color.glow],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .clipShape(shape)
                }
            }
            .overlay(shape.stroke(.white.opacity(0.28), lineWidth: 0.6))
            .shadow(color: Color.pine.opacity(enabled ? (hovered ? 0.32 : 0.18) : 0),
                    radius: hovered ? 12 : 7, y: 3)
            .brightness(configuration.isPressed ? -0.09 : hovered ? 0.05 : 0)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : !reduceMotion && hovered ? 1.02 : 1)
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.38)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : Motion.hover, value: hovered)
            .animation(reduceMotion ? nil : Motion.hover, value: configuration.isPressed)
    }
}

struct Secondary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        configuration.label.font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12).frame(minHeight: 30)
            .foregroundStyle(Color.ink)
            .background(configuration.isPressed ? Color.selection : Color.paper, in: shape)
            .overlay(shape.stroke(Color.rule, lineWidth: 0.75))
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.38)
    }
}

struct IconAction: View {
    let symbol: String
    let label: String
    let on: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ symbol: String, _ label: String, _ on: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.on = on
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .background(
                    on ? Color.selection : Color.ink.opacity(hovered ? 0.055 : 0),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .overlay {
                    if on && contrast == .increased {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.pine, lineWidth: 1)
                    }
                }
                .scaleEffect(!reduceMotion && hovered ? 1.06 : 1)
                .shadow(color: Color.pine.opacity(on ? 0.22 : hovered ? 0.10 : 0), radius: 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(on ? Color.pine : Color.captionInk)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : Motion.hover, value: hovered)
        .help(label).accessibilityLabel(label)
    }
}

struct Mark: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        ZStack {
            FlowingGradient().clipShape(shape)
            Text("A")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.onAction)
            shape.stroke(.white.opacity(0.32), lineWidth: 0.7)
        }
        .frame(width: 31, height: 31)
        .shadow(color: Color.pine.opacity(0.26), radius: 8, y: 3)
        .accessibilityHidden(true)
    }
}

struct PageHeader: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 23, weight: .medium)).foregroundStyle(Color.ink)
                .lineLimit(2).truncationMode(.middle)
            Text(detail).font(.system(size: 12)).foregroundStyle(Color.captionInk)
                .lineSpacing(3).lineLimit(3).truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionLabel: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title).font(.system(size: 10, weight: .semibold))
            .tracking(0.7)
            .foregroundStyle(Color.captionInk)
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Color.rule).frame(height: 0.75)
    }
}

struct WritingModePicker: View {
    @Binding var selection: Layout
    @Namespace private var slidingSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func title(_ mode: Layout) -> String {
        switch mode {
        case .source: tr("源码", "Source")
        case .split: tr("分栏", "Split")
        case .preview: tr("预览", "Preview")
        }
    }

    private func select(_ mode: Layout) {
        if reduceMotion { selection = mode }
        else { withAnimation(Motion.selection) { selection = mode } }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Layout.allCases, id: \.self) { mode in
                Button { select(mode) } label: {
                    Text(title(mode))
                        .font(.system(size: 12, weight: selection == mode ? .semibold : .regular))
                        .foregroundStyle(selection == mode ? Color.pine : Color.captionInk)
                        .frame(width: 51, height: 28)
                        .background {
                            if selection == mode {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.paper.opacity(0.84))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.30), lineWidth: 0.6))
                                    .shadow(color: Color.pine.opacity(0.18), radius: 6, y: 2)
                                    .matchedGeometryEffect(id: "writing-mode", in: slidingSelection)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title(mode))
                .accessibilityAddTraits(selection == mode ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.rule.opacity(0.7), lineWidth: 0.6))
        .accessibilityLabel(tr("编辑视图", "Editor view"))
    }
}
