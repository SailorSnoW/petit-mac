import AppKit
import CoreGraphics
import PetitMacCore
import SwiftUI

struct CachedLocalImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    var trimTransparentPadding: Bool = false

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                if contentMode == .fill {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .transition(.opacity)
                }
            } else {
                Color.clear
            }
        }
        .animation(.easeOut(duration: 0.3), value: image != nil)
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            let shouldTrim = trimTransparentPadding
            let decoded = await Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled, let loaded = NSImage(contentsOf: url) else {
                    return nil as NSImage?
                }
                if shouldTrim {
                    guard !Task.isCancelled else { return nil }
                    return Self.trimTransparentMargins(from: loaded) ?? loaded
                }
                return loaded
            }.value
            guard !Task.isCancelled else { return }
            image = decoded
        }
    }

    private nonisolated static func trimTransparentMargins(from image: NSImage) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard
            let context = CGContext(
                data: &buffer,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1
        let alphaThreshold: UInt8 = 8

        buffer.withUnsafeBufferPointer { pixels in
            for y in 0..<height {
                let rowOffset = y * bytesPerRow
                for x in 0..<width {
                    if pixels[rowOffset + x * 4 + 3] > alphaThreshold {
                        if x < minX { minX = x }
                        if x > maxX { maxX = x }
                        if y < minY { minY = y }
                        if y > maxY { maxY = y }
                    }
                }
            }
        }

        guard maxX >= minX, maxY >= minY else { return nil }

        // Keep a tiny 2px safety bleed so anti-aliased edges never clip
        let pad = 2
        let cropX = max(0, minX - pad)
        let cropY = max(0, minY - pad)
        let cropMaxX = min(width - 1, maxX + pad)
        let cropMaxY = min(height - 1, maxY + pad)

        // Both the pixel buffer rows after CGContext.draw and CGImage.cropping use top-left origin.
        let cropRect = CGRect(
            x: cropX,
            y: cropY,
            width: cropMaxX - cropX + 1,
            height: cropMaxY - cropY + 1
        )
        guard let cropped = cgImage.cropping(to: cropRect) else { return nil }
        return NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
    }
}

struct FullBleedArtworkBackdrop: View {
    let backgroundURL: URL?
    let accentGlow: Color

    var body: some View {
        ZStack {
            // Instant offline fallback & loading layer
            LauncherBackdrop(accentGlow: accentGlow)

            // Live HoYoPlay Petit Planet artwork when available
            if let backgroundURL {
                Color.clear
                    .overlay {
                        CachedLocalImage(url: backgroundURL, contentMode: .fill)
                    }
                    .clipped()
                    .allowsHitTesting(false)
            }

            // Top scrim for macOS traffic lights, brand header, and floating HUD legibility
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.black.opacity(0.46), .black.opacity(0.18), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 150)

                Spacer()

                // Cinematic bottom vignette for announcements & primary action dock
                LinearGradient(
                    colors: [
                        .clear,
                        .black.opacity(0.28),
                        .black.opacity(0.68),
                        .black.opacity(0.88),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 310)
            }
            .allowsHitTesting(false)

            // Subtle upper-left radial/linear scrim so the brand title & announcements read sharply
            HStack(spacing: 0) {
                LinearGradient(
                    colors: [.black.opacity(0.40), .black.opacity(0.14), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 420)
                Spacer()
            }
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}
