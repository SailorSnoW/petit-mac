import PetitMacCore
import SwiftUI

struct HUDIconButton: View {
    let symbol: String
    let help: String
    var dotColor: Color? = nil
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.88))
                    .frame(width: 30, height: 30)
                    .background(
                        Circle()
                            .fill(.white.opacity(isHovered ? 0.16 : 0))
                    )
                    .contentShape(Circle())

                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                        .shadow(color: .black.opacity(0.6), radius: 2)
                        .offset(x: -4, y: 4)
                }
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.04 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .clipShape(Circle())
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct HighlightsPillButton: View {
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PetitStyle.starGold)

                Text("Version Highlights")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.96))
                    .lineLimit(1)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(isHovered ? 0.95 : 0.65))
                    .offset(
                        x: isHovered && !reduceMotion ? 1.5 : 0,
                        y: isHovered && !reduceMotion ? -1.5 : 0
                    )
            }
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .adaptiveGlassCapsule(
                tint: isHovered ? .white.opacity(0.14) : .black.opacity(0.38),
                borderColor: .white.opacity(isHovered ? 0.32 : 0.20)
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .help("Open Petit Planet Official Highlights")
    }
}

struct AnnouncementRowButton: View {
    let post: HoYoPlayPost
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var badgeColor: Color {
        switch post.category {
        case "Event":
            PetitStyle.starseaBlue
        case "Info":
            PetitStyle.meadowGreen
        default:
            PetitStyle.starGold
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(post.category)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(
                        badgeColor == PetitStyle.starGold ? PetitStyle.starWarm : badgeColor
                    )
                    .frame(minWidth: 44)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(badgeColor.opacity(0.18), in: Capsule())

                Text(post.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.90))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                Text(post.date)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))

                if post.link != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(isHovered ? 0.85 : 0.28))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.white.opacity(isHovered && post.link != nil ? 0.10 : 0))
            )
            .padding(.horizontal, -8)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(post.link == nil)
        .onHover { isHovered = $0 }
    }
}

struct SocialPillButton: View {
    let label: String
    let symbolName: String
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbolName)
                    .font(.system(size: 11, weight: .medium))
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize()
            .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.84))
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .adaptiveGlassCapsule(
                tint: isHovered ? .white.opacity(0.14) : .black.opacity(0.36),
                borderColor: .white.opacity(isHovered ? 0.28 : 0.15)
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}

struct PrimaryCTAButtonStyle: ButtonStyle {
    enum Variant {
        case gold
        case destructive
    }

    let variant: Variant
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(variant == .gold ? PetitStyle.ctaInk : .white)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 24)
            .frame(minWidth: 220, minHeight: 50, maxHeight: 50)
            .background {
                switch variant {
                case .gold:
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [PetitStyle.starWarm, PetitStyle.starGold],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                case .destructive:
                    Capsule()
                        .fill(PetitStyle.coral.gradient)
                }
            }
            .overlay {
                Capsule()
                    .fill(.white.opacity(isHovered ? 0.14 : 0))
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        .white.opacity(variant == .gold ? 0.50 : 0.28),
                        lineWidth: 1
                    )
            }
            .shadow(
                color: (variant == .gold ? PetitStyle.starGold : PetitStyle.coral)
                    .opacity(isHovered ? 0.48 : 0.34),
                radius: isHovered ? 20 : 14,
                y: isHovered ? 6 : 4
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.10), value: configuration.isPressed
            )
            .onHover { isHovered = $0 }
    }
}
