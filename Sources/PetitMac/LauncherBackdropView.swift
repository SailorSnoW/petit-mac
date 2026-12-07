import AppKit
import CoreGraphics
import PetitMacCore
import SwiftUI
import WebKit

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
    let videoURL: URL?
    let isVideoPaused: Bool
    let accentGlow: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // Instant offline fallback & loading layer
            LauncherBackdrop(accentGlow: accentGlow)

            // Live HoYoPlay Petit Planet static artwork (instant poster + Reduce Motion fallback)
            if let backgroundURL {
                Color.clear
                    .overlay {
                        CachedLocalImage(url: backgroundURL, contentMode: .fill)
                    }
                    .clipped()
                    .allowsHitTesting(false)
            }

            // Live HoYoPlay Petit Planet looping WebM video backdrop when motion is enabled
            if let videoURL, !reduceMotion {
                LoopingVideoBackdropView(videoURL: videoURL, isPaused: isVideoPaused)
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

private final class PassiveBackdropWebView: WKWebView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func scrollWheel(with event: NSEvent) {}
}

private struct LoopingVideoBackdropView: NSViewRepresentable {
    let videoURL: URL
    let isPaused: Bool

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var loadedVideoURL: URL?
        var hostPaused = false
        var isPageLoaded = false
        var lastAppliedPaused: Bool?
        private var observers: [NSObjectProtocol] = []

        func startObserving(webView: WKWebView) {
            self.webView = webView
            guard observers.isEmpty else { return }

            let center = NotificationCenter.default
            let names: [Notification.Name] = [
                NSApplication.didHideNotification,
                NSApplication.didUnhideNotification,
                NSWindow.didChangeOcclusionStateNotification,
                NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification,
            ]
            for name in names {
                let token = center.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.syncPauseState()
                    }
                }
                observers.append(token)
            }
        }

        func tearDown() {
            let center = NotificationCenter.default
            for token in observers {
                center.removeObserver(token)
            }
            observers.removeAll()
            webView = nil
        }

        func syncPauseState() {
            guard isPageLoaded, let webView else { return }
            let effectivePaused = computeEffectivePaused(for: webView)
            guard lastAppliedPaused != effectivePaused else { return }
            lastAppliedPaused = effectivePaused
            webView.evaluateJavaScript(
                "window.__setPaused && window.__setPaused(\(effectivePaused ? "true" : "false"))"
            )
        }

        func computeEffectivePaused(for webView: WKWebView) -> Bool {
            if hostPaused || NSApp.isHidden {
                return true
            }
            if let window = webView.window {
                return window.isMiniaturized || !window.occlusionState.contains(.visible)
            }
            return false
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isPageLoaded = true
            lastAppliedPaused = nil
            syncPauseState()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .nonPersistent()

        let webView = PassiveBackdropWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.startObserving(webView: webView)
        context.coordinator.hostPaused = isPaused
        loadVideo(videoURL, into: webView, coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.hostPaused = isPaused
        if context.coordinator.loadedVideoURL != videoURL {
            loadVideo(videoURL, into: webView, coordinator: context.coordinator)
        } else {
            context.coordinator.syncPauseState()
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.tearDown()
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
    }

    private func loadVideo(_ videoURL: URL, into webView: WKWebView, coordinator: Coordinator) {
        coordinator.loadedVideoURL = videoURL
        coordinator.isPageLoaded = false
        coordinator.lastAppliedPaused = nil

        let directory = videoURL.deletingLastPathComponent()
        let filename = videoURL.lastPathComponent
        let encodedName =
            filename.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? filename
        let mimeType = videoURL.pathExtension.lowercased() == "mp4" ? "video/mp4" : "video/webm"
        let initiallyPaused = coordinator.computeEffectivePaused(for: webView)

        let html = """
            <!doctype html>
            <html>
            <head>
            <meta charset="utf-8">
            <style>
              html, body {
                margin: 0;
                padding: 0;
                width: 100%;
                height: 100%;
                overflow: hidden;
                background: transparent;
              }
              video {
                width: 100%;
                height: 100%;
                object-fit: cover;
                display: block;
                opacity: 0;
                transition: opacity 0.35s ease-out;
              }
              video.ready {
                opacity: 1;
              }
            </style>
            </head>
            <body>
              <video id="bg" autoplay loop muted playsinline preload="auto">
                <source src="\(encodedName)" type="\(mimeType)">
              </video>
              <script>
                const v = document.getElementById('bg');
                let pausedByHost = \(initiallyPaused ? "true" : "false");
                const markReady = () => v.classList.add('ready');
                if (v.readyState >= 2) markReady();
                v.addEventListener('playing', markReady, { once: true });
                v.addEventListener('loadeddata', () => {
                  markReady();
                  if (pausedByHost) { v.pause(); } else { v.play().catch(() => {}); }
                }, { once: true });
                window.__setPaused = (paused) => {
                  pausedByHost = paused;
                  if (paused) { v.pause(); } else { v.play().catch(() => {}); }
                };
              </script>
            </body>
            </html>
            """

        let playerHTMLURL = directory.appendingPathComponent(".backdrop-player.html")
        do {
            try html.write(to: playerHTMLURL, atomically: true, encoding: .utf8)
            webView.loadFileURL(playerHTMLURL, allowingReadAccessTo: directory)
        } catch {
            coordinator.loadedVideoURL = nil
        }
    }
}
