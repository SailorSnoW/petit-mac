import AppKit
import SwiftUI

@MainActor
final class StatusIslandController {
    private let viewModel: LauncherViewModel
    private var panel: NSPanel?
    private var isExpanded = false
    private var screenObserver: NSObjectProtocol?

    private let compactSize = NSSize(width: 268, height: 54)
    private let expandedSize = NSSize(width: 372, height: 162)

    init(viewModel: LauncherViewModel) {
        self.viewModel = viewModel
        self.screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reposition(animated: false)
            }
        }
    }

    func setVisible(_ visible: Bool) {
        if visible {
            show()
        } else {
            hide()
        }
    }

    func show() {
        if panel == nil {
            createPanel()
        }
        reposition(animated: false)
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func createPanel() {
        let hasNotch = Self.activeScreenHasNotch()
        let contentView = StatusIslandView(
            viewModel: viewModel,
            hasNotch: hasNotch
        ) { [weak self] expanded in
            Task { @MainActor in
                self?.isExpanded = expanded
                self?.reposition(animated: true)
            }
        }

        let hostingView = NSHostingView(rootView: contentView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: compactSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle,
        ]
        panel.contentView = hostingView
        self.panel = panel
    }

    private func reposition(animated: Bool) {
        guard let panel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let targetSize = isExpanded ? expandedSize : compactSize
        let hasNotch = screen.safeAreaInsets.top > 0
        let originX = screen.frame.midX - (targetSize.width / 2)
        let originY: CGFloat =
            if hasNotch {
                screen.frame.maxY - targetSize.height
            } else {
                screen.visibleFrame.maxY - targetSize.height - 6
            }

        let targetFrame = NSRect(
            origin: NSPoint(x: originX, y: originY),
            size: targetSize
        )

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    private static func activeScreenHasNotch() -> Bool {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return false }
        return screen.safeAreaInsets.top > 0
    }
}
