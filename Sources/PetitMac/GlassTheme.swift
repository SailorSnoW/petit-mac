import SwiftUI

enum LauncherTheme: String, CaseIterable, Identifiable {
    case starseaNight
    case solarJournal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .starseaNight:
            "Mer Stellaire"
        case .solarJournal:
            "Carnet Solaire"
        }
    }

    var symbolName: String {
        switch self {
        case .starseaNight:
            "moon.stars.fill"
        case .solarJournal:
            "sun.max.fill"
        }
    }

    var colorScheme: ColorScheme {
        switch self {
        case .starseaNight:
            .dark
        case .solarJournal:
            .light
        }
    }

    var palette: PetitPalette {
        switch self {
        case .starseaNight:
            PetitPalette(
                canvas: Color(hex: 0x101320),
                canvasSecondary: Color(hex: 0x1A2138),
                surface: Color(hex: 0x191E30),
                surfaceTint: Color(hex: 0x232A42),
                border: Color(hex: 0x333C5E),
                inkPrimary: Color(hex: 0xF7F1DE),
                inkSecondary: Color(hex: 0xB8B2A2),
                starGold: Color(hex: 0xF7D768),
                starAmber: Color(hex: 0xE3A452),
                starseaBlue: Color(hex: 0x84BCFF),
                starseaIndigo: Color(hex: 0x7E93FF),
                lavender: Color(hex: 0xBDB4FF),
                meadowGreen: Color(hex: 0x7BC994),
                coral: Color(hex: 0xFF7D66),
                ctaInk: Color(hex: 0x2A1F0E)
            )
        case .solarJournal:
            PetitPalette(
                canvas: Color(hex: 0xFAF4DC),
                canvasSecondary: Color(hex: 0xE9F2FF),
                surface: Color(hex: 0xFFFDF5),
                surfaceTint: Color(hex: 0xF1EBD2),
                border: Color(hex: 0xDFD3B5),
                inkPrimary: Color(hex: 0x594225),
                inkSecondary: Color(hex: 0x7A6345),
                starGold: Color(hex: 0xF2C94C),
                starAmber: Color(hex: 0xD8923B),
                starseaBlue: Color(hex: 0x6FA8F5),
                starseaIndigo: Color(hex: 0x5C73E6),
                lavender: Color(hex: 0xA79DF2),
                meadowGreen: Color(hex: 0x68A878),
                coral: Color(hex: 0xF26449),
                ctaInk: Color(hex: 0x453118)
            )
        }
    }
}

struct PetitPalette {
    let canvas: Color
    let canvasSecondary: Color
    let surface: Color
    let surfaceTint: Color
    let border: Color
    let inkPrimary: Color
    let inkSecondary: Color
    let starGold: Color
    let starAmber: Color
    let starseaBlue: Color
    let starseaIndigo: Color
    let lavender: Color
    let meadowGreen: Color
    let coral: Color
    let ctaInk: Color
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

struct StorybookPlanetStage: View {
    let theme: LauncherTheme

    var body: some View {
        let palette = theme.palette
        ZStack {
            LinearGradient(
                colors: theme == .starseaNight
                    ? [palette.canvas, palette.canvasSecondary, Color(hex: 0x151B30)]
                    : [palette.canvasSecondary, palette.canvas, Color(hex: 0xF6ECCB)],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )

            Circle()
                .fill(palette.starseaBlue.opacity(theme == .starseaNight ? 0.22 : 0.24))
                .frame(width: 440, height: 440)
                .blur(radius: 95)
                .offset(x: 240, y: -130)

            Circle()
                .fill(palette.starGold.opacity(theme == .starseaNight ? 0.16 : 0.26))
                .frame(width: 340, height: 340)
                .blur(radius: 85)
                .offset(x: 220, y: 40)

            Circle()
                .fill(palette.lavender.opacity(theme == .starseaNight ? 0.15 : 0.18))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: -240, y: 150)

            Canvas { context, size in
                drawCelestialScene(in: &context, size: size, palette: palette, theme: theme)
            }
        }
        .ignoresSafeArea()
    }

    private func drawCelestialScene(
        in context: inout GraphicsContext,
        size: CGSize,
        palette: PetitPalette,
        theme: LauncherTheme
    ) {
        let planetCenter = CGPoint(x: size.width * 0.80, y: size.height * 0.41)
        let planetRadius = min(size.width, size.height) * 0.23

        // Subtle orbital rings around the miniature planet
        let outerOrbit = Path { path in
            path.addEllipse(
                in: CGRect(
                    x: planetCenter.x - planetRadius * 1.85,
                    y: planetCenter.y - planetRadius * 0.62,
                    width: planetRadius * 3.7,
                    height: planetRadius * 1.24
                )
            )
        }
        let tiltedOrbit = outerOrbit.applying(
            CGAffineTransform(translationX: planetCenter.x, y: planetCenter.y)
                .rotated(by: -0.24)
                .translatedBy(x: -planetCenter.x, y: -planetCenter.y)
        )
        context.stroke(
            tiltedOrbit,
            with: .color(palette.starGold.opacity(theme == .starseaNight ? 0.28 : 0.42)),
            style: StrokeStyle(lineWidth: 1.4, dash: [5, 7])
        )

        let innerOrbit = Path { path in
            path.addEllipse(
                in: CGRect(
                    x: planetCenter.x - planetRadius * 1.45,
                    y: planetCenter.y - planetRadius * 1.45,
                    width: planetRadius * 2.9,
                    height: planetRadius * 2.9
                )
            )
        }
        context.stroke(
            innerOrbit,
            with: .color(palette.starseaBlue.opacity(theme == .starseaNight ? 0.18 : 0.28)),
            lineWidth: 1
        )

        // Atmosphere halo behind the miniature planet
        let haloRect = CGRect(
            x: planetCenter.x - planetRadius * 1.18,
            y: planetCenter.y - planetRadius * 1.18,
            width: planetRadius * 2.36,
            height: planetRadius * 2.36
        )
        context.fill(
            Path(ellipseIn: haloRect),
            with: .radialGradient(
                Gradient(colors: [
                    palette.starGold.opacity(theme == .starseaNight ? 0.30 : 0.34),
                    palette.starseaBlue.opacity(theme == .starseaNight ? 0.14 : 0.16),
                    .clear,
                ]),
                center: planetCenter,
                startRadius: planetRadius * 0.7,
                endRadius: planetRadius * 1.2
            )
        )

        // Planet base sphere (warm starsea ocean + sunlit rim)
        let planetRect = CGRect(
            x: planetCenter.x - planetRadius,
            y: planetCenter.y - planetRadius,
            width: planetRadius * 2,
            height: planetRadius * 2
        )
        let planetPath = Path(ellipseIn: planetRect)
        context.fill(
            planetPath,
            with: .linearGradient(
                Gradient(colors: [
                    palette.starseaBlue.opacity(0.92),
                    palette.starseaIndigo.opacity(0.88),
                    palette.lavender.opacity(0.75),
                ]),
                startPoint: CGPoint(x: planetRect.minX, y: planetRect.minY),
                endPoint: CGPoint(x: planetRect.maxX, y: planetRect.maxY)
            )
        )

        // Clipped cozy meadow island crown & storybook path on the planet
        var clipped = context
        clipped.clip(to: planetPath)

        let meadowHill = Path(
            ellipseIn: CGRect(
                x: planetCenter.x - planetRadius * 1.1,
                y: planetCenter.y - planetRadius * 1.05,
                width: planetRadius * 2.0,
                height: planetRadius * 1.12
            )
        )
        clipped.fill(
            meadowHill,
            with: .linearGradient(
                Gradient(colors: [
                    palette.meadowGreen.opacity(0.95),
                    Color(hex: 0x4E8E68).opacity(0.92),
                ]),
                startPoint: CGPoint(x: planetRect.minX, y: planetRect.minY),
                endPoint: CGPoint(x: planetRect.maxX, y: planetCenter.y)
            )
        )

        let lowerHill = Path(
            ellipseIn: CGRect(
                x: planetCenter.x - planetRadius * 0.25,
                y: planetCenter.y + planetRadius * 0.12,
                width: planetRadius * 1.45,
                height: planetRadius * 0.95
            )
        )
        clipped.fill(
            lowerHill,
            with: .color(palette.meadowGreen.opacity(0.82))
        )

        // Soft sunlit crescent rim
        clipped.stroke(
            planetPath,
            with: .color(palette.starGold.opacity(0.65)),
            lineWidth: 3.5
        )

        // Tiny companion moonlet on the orbit
        let moonCenter = CGPoint(
            x: planetCenter.x - planetRadius * 1.42,
            y: planetCenter.y - planetRadius * 0.58
        )
        let moonRadius: CGFloat = 15
        let moonRect = CGRect(
            x: moonCenter.x - moonRadius,
            y: moonCenter.y - moonRadius,
            width: moonRadius * 2,
            height: moonRadius * 2
        )
        context.fill(
            Path(ellipseIn: moonRect),
            with: .linearGradient(
                Gradient(colors: [palette.starGold, palette.starAmber]),
                startPoint: CGPoint(x: moonRect.minX, y: moonRect.minY),
                endPoint: CGPoint(x: moonRect.maxX, y: moonRect.maxY)
            )
        )

        // Soft floating cloud puff near bottom-right of planet
        let cloudColor =
            theme == .starseaNight
            ? Color.white.opacity(0.14)
            : Color.white.opacity(0.75)
        drawCloud(
            in: &context,
            origin: CGPoint(
                x: planetCenter.x - planetRadius * 1.05, y: planetCenter.y + planetRadius * 0.72),
            scale: 1.0,
            color: cloudColor
        )
        drawCloud(
            in: &context,
            origin: CGPoint(
                x: planetCenter.x + planetRadius * 0.52, y: planetCenter.y - planetRadius * 1.08),
            scale: 0.72,
            color: cloudColor
        )

        // Signature 4-point Luca sparkles (✦)
        let sparkles: [(CGPoint, CGFloat, Color)] = [
            (CGPoint(x: size.width * 0.63, y: size.height * 0.18), 11, palette.starGold),
            (
                CGPoint(x: size.width * 0.91, y: size.height * 0.20), 8,
                palette.starGold.opacity(0.85)
            ),
            (
                CGPoint(x: size.width * 0.58, y: size.height * 0.56), 7,
                palette.lavender.opacity(0.85)
            ),
            (
                CGPoint(x: size.width * 0.92, y: size.height * 0.64), 10,
                palette.starGold.opacity(0.9)
            ),
            (
                CGPoint(x: size.width * 0.44, y: size.height * 0.14), 6,
                palette.starseaBlue.opacity(0.75)
            ),
            (
                CGPoint(x: size.width * 0.72, y: size.height * 0.74), 6,
                palette.starAmber.opacity(0.8)
            ),
        ]
        for (center, radius, color) in sparkles {
            drawFourPointStar(in: &context, center: center, radius: radius, color: color)
        }
    }

    private func drawCloud(
        in context: inout GraphicsContext,
        origin: CGPoint,
        scale: CGFloat,
        color: Color
    ) {
        let puffs: [(CGFloat, CGFloat, CGFloat)] = [
            (0, 8, 16),
            (18, 2, 22),
            (40, 8, 17),
        ]
        for (dx, dy, radius) in puffs {
            let r = radius * scale
            let rect = CGRect(
                x: origin.x + dx * scale - r,
                y: origin.y + dy * scale - r,
                width: r * 2,
                height: r * 2
            )
            context.fill(Path(ellipseIn: rect), with: .color(color))
        }
    }

    private func drawFourPointStar(
        in context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        color: Color
    ) {
        let inner = radius * 0.24
        var path = Path()
        path.move(to: CGPoint(x: center.x, y: center.y - radius))
        path.addQuadCurve(
            to: CGPoint(x: center.x + radius, y: center.y),
            control: CGPoint(x: center.x + inner, y: center.y - inner)
        )
        path.addQuadCurve(
            to: CGPoint(x: center.x, y: center.y + radius),
            control: CGPoint(x: center.x + inner, y: center.y + inner)
        )
        path.addQuadCurve(
            to: CGPoint(x: center.x - radius, y: center.y),
            control: CGPoint(x: center.x - inner, y: center.y + inner)
        )
        path.addQuadCurve(
            to: CGPoint(x: center.x, y: center.y - radius),
            control: CGPoint(x: center.x - inner, y: center.y - inner)
        )
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }
}

struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 14, @ViewBuilder content: @escaping () -> Content) {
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
        cornerRadius: CGFloat = 22,
        tint: Color? = nil,
        borderColor: Color = .white.opacity(0.18),
        interactive: Bool = false
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            let glass = makeGlass(tint: tint, interactive: interactive)
            self
                .glassEffect(glass, in: shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: 1.2))
        }
    }

    @ViewBuilder
    func adaptiveGlassCapsule(
        tint: Color? = nil,
        borderColor: Color = .white.opacity(0.22),
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            let glass = makeGlass(tint: tint, interactive: interactive)
            self
                .glassEffect(glass, in: Capsule())
                .overlay(Capsule().strokeBorder(borderColor, lineWidth: 1))
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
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
private func makeGlass(tint: Color?, interactive: Bool) -> Glass {
    var glass: Glass = .regular
    if let tint {
        glass = glass.tint(tint)
    }
    if interactive {
        glass = glass.interactive()
    }
    return glass
}
