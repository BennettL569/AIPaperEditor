import SwiftUI

/// A luminous, continuously flowing edge for panes receiving AI-written prose.
/// The timeline exists only while drafting is active and the time-based angle
/// keeps the source and preview borders visually synchronized.
private struct WritingGlowBorder: ViewModifier {
    let isActive: Bool
    let radius: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    private let colors: [Color] = [
        Color(red: 0.25, green: 0.78, blue: 1.00),
        Color(red: 0.30, green: 0.45, blue: 1.00),
        Color(red: 0.62, green: 0.35, blue: 0.98),
        Color(red: 0.95, green: 0.32, blue: 0.67),
        Color(red: 1.00, green: 0.61, blue: 0.30),
        Color(red: 0.62, green: 0.35, blue: 0.98),
        Color(red: 0.30, green: 0.45, blue: 1.00),
        Color(red: 0.25, green: 0.78, blue: 1.00),
    ]

    func body(content: Content) -> some View {
        content.overlay {
            if isActive {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    let angle = reduceMotion ? -35 : (time * 48).truncatingRemainder(dividingBy: 360)
                    let intensity = reduceMotion ? 1 : 0.92 + 0.08 * sin(time * 2.4)
                    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                    let gradient = AngularGradient(
                        gradient: Gradient(colors: colors),
                        center: .center,
                        startAngle: .degrees(angle),
                        endAngle: .degrees(angle + 360)
                    )

                    ZStack {
                        if !reduceTransparency && contrast != .increased {
                            shape.stroke(gradient, lineWidth: 6)
                                .blur(radius: 6)
                                .opacity((scheme == .dark ? 0.72 : 0.52) * intensity)
                            shape.stroke(gradient, lineWidth: 2.8)
                                .blur(radius: 1.6)
                                .opacity(0.9)
                        }
                        shape.stroke(gradient, lineWidth: contrast == .increased ? 1.8 : 1.25)
                            .opacity(intensity)
                    }
                }
                .transition(.opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: isActive)
    }
}

extension View {
    func writingGlow(isActive: Bool, radius: CGFloat = 14) -> some View {
        modifier(WritingGlowBorder(isActive: isActive, radius: radius))
    }
}
