import SwiftUI

enum PetitStyle {
    static let canvas = Color(hex: 0x101320)
    static let canvasUpper = Color(hex: 0x192038)
    static let surface = Color(hex: 0x1A2033)
    static let surfaceTint = Color(hex: 0x242C46)
    static let border = Color(hex: 0x364066)
    static let inkPrimary = Color(hex: 0xF7F1DE)
    static let inkSecondary = Color(hex: 0xB8B2A2)
    static let starGold = Color(hex: 0xF7D768)
    static let starAmber = Color(hex: 0xE3A452)
    static let starseaBlue = Color(hex: 0x84BCFF)
    static let meadowGreen = Color(hex: 0x7BC994)
    static let coral = Color(hex: 0xFF7D66)
    static let ctaInk = Color(hex: 0x281D0D)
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
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [PetitStyle.canvasUpper, PetitStyle.canvas],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )

            Circle()
                .fill(PetitStyle.starseaBlue.opacity(0.18))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: 160, y: -140)

            Circle()
                .fill(PetitStyle.starGold.opacity(0.12))
                .frame(width: 260, height: 260)
                .blur(radius: 85)
                .offset(x: -160, y: 150)
        }
        .ignoresSafeArea()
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
        cornerRadius: CGFloat = 20,
        tint: Color? = nil,
        borderColor: Color = PetitStyle.border.opacity(0.6)
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            let glass = makeGlass(tint: tint)
            self
                .glassEffect(glass, in: shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
        }
    }

    @ViewBuilder
    func adaptiveGlassCapsule(
        tint: Color? = nil,
        borderColor: Color = PetitStyle.border.opacity(0.6)
    ) -> some View {
        if #available(macOS 26.0, *) {
            let glass = makeGlass(tint: tint)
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
private func makeGlass(tint: Color?) -> Glass {
    var glass: Glass = .regular
    if let tint {
        glass = glass.tint(tint)
    }
    return glass
}
