import SwiftUI

enum CosmicPalette {
    static let deepSpace = Color(red: 0.06, green: 0.08, blue: 0.16)
    static let nebulaIndigo = Color(red: 0.13, green: 0.15, blue: 0.30)
    static let starlightTeal = Color(red: 0.25, green: 0.78, blue: 0.80)
    static let auroraMint = Color(red: 0.36, green: 0.86, blue: 0.66)
    static let planetAmber = Color(red: 0.96, green: 0.72, blue: 0.38)
    static let coralWarning = Color(red: 0.95, green: 0.45, blue: 0.42)
}

struct CosmicBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    CosmicPalette.deepSpace,
                    CosmicPalette.nebulaIndigo.opacity(0.92),
                    CosmicPalette.deepSpace,
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(CosmicPalette.starlightTeal.opacity(0.22))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -180, y: -150)

            Circle()
                .fill(CosmicPalette.planetAmber.opacity(0.18))
                .frame(width: 280, height: 280)
                .blur(radius: 95)
                .offset(x: 210, y: -110)

            Circle()
                .fill(CosmicPalette.auroraMint.opacity(0.14))
                .frame(width: 320, height: 320)
                .blur(radius: 100)
                .offset(x: 120, y: 200)
        }
        .ignoresSafeArea()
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
        cornerRadius: CGFloat = 20,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            let glass = makeGlass(tint: tint, interactive: interactive)
            self.glassEffect(glass, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.28), .white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )
        }
    }

    @ViewBuilder
    func adaptiveGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            let glass = makeGlass(tint: tint, interactive: interactive)
            self.glassEffect(glass, in: Capsule())
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    func adaptiveGlassEffectID<ID: Hashable & Sendable>(
        _ id: ID,
        in namespace: Namespace.ID
    ) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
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
