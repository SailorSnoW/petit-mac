import SwiftUI

enum PetitStyle {
    static let canvas = Color(hex: 0x0E121E)
    static let canvasMid = Color(hex: 0x13192B)
    static let canvasUpper = Color(hex: 0x1A223B)
    static let surface = Color(hex: 0x1A2136)
    static let surfaceWell = Color(hex: 0x121726)
    static let surfaceTint = Color(hex: 0x26304D)
    static let border = Color(hex: 0x3D4970)
    static let borderHighlight = Color(hex: 0x7A8EC2)
    static let inkPrimary = Color(hex: 0xF8F3E4)
    static let inkSecondary = Color(hex: 0xC2BCB0)
    static let inkMuted = Color(hex: 0x8F92A4)
    static let starGold = Color(hex: 0xF7D768)
    static let starWarm = Color(hex: 0xFFE9A8)
    static let starAmber = Color(hex: 0xE6A756)
    static let starseaBlue = Color(hex: 0x84BCFF)
    static let meadowGreen = Color(hex: 0x72CA90)
    static let coral = Color(hex: 0xFF7B66)
    static let ctaInk = Color(hex: 0x241908)
}

extension LauncherStatusTone {
    var color: Color {
        switch self {
        case .active, .ready:
            PetitStyle.meadowGreen
        case .progress:
            PetitStyle.starGold
        case .warning:
            PetitStyle.starAmber
        case .error:
            PetitStyle.coral
        case .neutral:
            PetitStyle.starseaBlue
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

struct LauncherBackdrop: View {
    var accentGlow: Color = PetitStyle.starseaBlue

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [PetitStyle.canvasUpper, PetitStyle.canvasMid, PetitStyle.canvas],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [accentGlow.opacity(0.18), .clear],
                center: UnitPoint(x: 0.85, y: 0.08),
                startRadius: 10,
                endRadius: 340
            )

            RadialGradient(
                colors: [PetitStyle.starGold.opacity(0.10), .clear],
                center: UnitPoint(x: 0.14, y: 0.92),
                startRadius: 10,
                endRadius: 290
            )

            CelestialStarfield()
                .opacity(0.55)
        }
        .ignoresSafeArea()
    }
}

private struct CelestialStarfield: View {
    private struct StarPoint {
        let x: Double
        let y: Double
        let radius: Double
        let opacity: Double
    }

    private static let stars: [StarPoint] = [
        StarPoint(x: 0.12, y: 0.14, radius: 1.1, opacity: 0.55),
        StarPoint(x: 0.24, y: 0.09, radius: 0.8, opacity: 0.35),
        StarPoint(x: 0.42, y: 0.16, radius: 0.9, opacity: 0.30),
        StarPoint(x: 0.68, y: 0.11, radius: 1.2, opacity: 0.50),
        StarPoint(x: 0.82, y: 0.22, radius: 1.0, opacity: 0.45),
        StarPoint(x: 0.91, y: 0.14, radius: 1.4, opacity: 0.60),
        StarPoint(x: 0.08, y: 0.42, radius: 0.8, opacity: 0.25),
        StarPoint(x: 0.94, y: 0.48, radius: 0.9, opacity: 0.30),
        StarPoint(x: 0.16, y: 0.78, radius: 1.1, opacity: 0.35),
        StarPoint(x: 0.78, y: 0.82, radius: 1.0, opacity: 0.32),
        StarPoint(x: 0.89, y: 0.74, radius: 0.8, opacity: 0.28),
    ]

    var body: some View {
        Canvas { context, size in
            var orbitPath = Path()
            orbitPath.addEllipse(
                in: CGRect(
                    x: size.width * 0.46,
                    y: -size.height * 0.32,
                    width: size.width * 0.82,
                    height: size.width * 0.82
                )
            )
            context.stroke(
                orbitPath,
                with: .color(PetitStyle.borderHighlight.opacity(0.08)),
                lineWidth: 1
            )

            for star in Self.stars {
                let rect = CGRect(
                    x: star.x * size.width - star.radius,
                    y: star.y * size.height - star.radius,
                    width: star.radius * 2,
                    height: star.radius * 2
                )
                context.fill(
                    Path(ellipseIn: rect),
                    with: .color(PetitStyle.starWarm.opacity(star.opacity))
                )
            }
        }
        .allowsHitTesting(false)
    }
}

struct PetitPlanetEmblem: View {
    var size: CGFloat = 44
    var isActive: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGlowing = false

    var body: some View {
        ZStack {
            if isActive {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                PetitStyle.meadowGreen.opacity(isGlowing ? 0.36 : 0.20),
                                .clear,
                            ],
                            center: .center,
                            startRadius: size * 0.15,
                            endRadius: size * 0.85
                        )
                    )
                    .frame(width: size * 1.55, height: size * 1.55)
            } else {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [PetitStyle.starGold.opacity(0.24), .clear],
                            center: .center,
                            startRadius: size * 0.1,
                            endRadius: size * 0.8
                        )
                    )
                    .frame(width: size * 1.45, height: size * 1.45)
            }

            // Back half of orbital ring
            Ellipse()
                .trim(from: 0.5, to: 1.0)
                .stroke(
                    LinearGradient(
                        colors: [
                            PetitStyle.starWarm.opacity(0.25),
                            PetitStyle.starseaBlue.opacity(0.55),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: max(1.5, size * 0.06), lineCap: .round)
                )
                .frame(width: size * 1.24, height: size * 0.42)
                .rotationEffect(.degrees(-22))

            // Planet sphere
            Circle()
                .fill(
                    LinearGradient(
                        colors: isActive
                            ? [PetitStyle.starWarm, PetitStyle.meadowGreen]
                            : [PetitStyle.starWarm, PetitStyle.starGold, PetitStyle.starAmber],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size * 0.72, height: size * 0.72)
                .overlay(
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [.white.opacity(0.45), .clear],
                                center: UnitPoint(x: 0.32, y: 0.28),
                                startRadius: 0,
                                endRadius: size * 0.34
                            )
                        )
                )
                .overlay(
                    Circle()
                        .strokeBorder(.white.opacity(0.28), lineWidth: max(0.75, size * 0.02))
                )
                .shadow(color: PetitStyle.starGold.opacity(0.28), radius: size * 0.18, y: 2)

            // Front half of orbital ring
            Ellipse()
                .trim(from: 0.0, to: 0.5)
                .stroke(
                    LinearGradient(
                        colors: [
                            PetitStyle.starWarm.opacity(0.92),
                            PetitStyle.starseaBlue.opacity(0.85),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: max(1.5, size * 0.06), lineCap: .round)
                )
                .frame(width: size * 1.24, height: size * 0.42)
                .rotationEffect(.degrees(-22))

            // Accent star
            Image(systemName: "sparkle")
                .font(.system(size: max(7, size * 0.22), weight: .bold))
                .foregroundStyle(PetitStyle.starWarm)
                .offset(x: size * 0.46, y: -size * 0.36)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onAppear {
            updateGlowAnimation()
        }
        .onChange(of: isActive) { _, _ in
            updateGlowAnimation()
        }
        .onChange(of: reduceMotion) { _, _ in
            updateGlowAnimation()
        }
    }

    private func updateGlowAnimation() {
        if isActive, !reduceMotion {
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                isGlowing = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                isGlowing = false
            }
        }
    }
}

struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    @ViewBuilder
    func adaptiveGlassCard(
        cornerRadius: CGFloat = 18,
        tint: Color? = nil,
        borderColor: Color = PetitStyle.border.opacity(0.55)
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let specularStroke = LinearGradient(
            colors: [
                PetitStyle.borderHighlight.opacity(0.45),
                borderColor,
                borderColor.opacity(0.45),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        if #available(macOS 26.0, *) {
            let glass = makeGlass(tint: tint)
            self
                .glassEffect(glass, in: shape)
                .overlay(shape.strokeBorder(specularStroke, lineWidth: 1))
        } else {
            self
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint {
                                shape.fill(tint)
                            }
                        }
                }
                .overlay(shape.strokeBorder(specularStroke, lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        }
    }

    @ViewBuilder
    func adaptiveGlassCapsule(
        tint: Color? = nil,
        borderColor: Color = PetitStyle.border.opacity(0.55)
    ) -> some View {
        if #available(macOS 26.0, *) {
            let glass = makeGlass(tint: tint)
            self
                .glassEffect(glass, in: Capsule())
                .overlay(Capsule().strokeBorder(borderColor, lineWidth: 1))
        } else {
            self
                .background {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint {
                                Capsule().fill(tint)
                            }
                        }
                }
                .overlay(Capsule().strokeBorder(borderColor, lineWidth: 1))
        }
    }

    @ViewBuilder
    func adaptiveGlassProminentButton() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func adaptiveGlassButton() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }
}

@available(macOS 26.0, *)
private func makeGlass(tint: Color?) -> Glass {
    var glass: Glass = .regular
    if let tint {
        glass = glass.tint(tint)
    }
    return glass
}
