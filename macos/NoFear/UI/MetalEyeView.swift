// NoFear — © 2026 Three Rocks Studios. All rights reserved.

import AppKit
import MetalKit
import SwiftUI

/// Interactive `MTKView` subclass that forwards clicks inside the simulated terminal preview
/// to trigger authentic Ghostty caret saccades, and manages window occlusion / active-state
/// power throttling (`60 FPS` active, `30 FPS` visible-inactive, paused when occluded/hidden).
final class InteractiveEyeMTKView: MTKView {
    var onClickPoint: ((NSPoint, MTKView) -> Void)?

    private weak var observedWindow: NSWindow?

    override var acceptsFirstResponder: Bool { true }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebindLifecycleObservers(for: window)
        updatePlaybackPowerState()

        // Re-check once on the next runloop turn after initial window order-front completes.
        DispatchQueue.main.async { [weak self] in
            self?.updatePlaybackPowerState()
        }
    }

    override func layout() {
        super.layout()
        updatePlaybackPowerState()
    }

    override func mouseDown(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        onClickPoint?(localPoint, self)
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        onClickPoint?(localPoint, self)
        super.mouseDragged(with: event)
    }

    // MARK: - Occlusion & Active-State Power Management

    private func rebindLifecycleObservers(for newWindow: NSWindow?) {
        let center = NotificationCenter.default
        center.removeObserver(self)
        observedWindow = newWindow

        guard let newWindow else { return }

        let windowNotifications: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didExposeNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification
        ]
        for name in windowNotifications {
            center.addObserver(
                self,
                selector: #selector(handlePowerStateNotification(_:)),
                name: name,
                object: newWindow
            )
        }

        let appNotifications: [Notification.Name] = [
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
            NSApplication.didHideNotification,
            NSApplication.didUnhideNotification
        ]
        for name in appNotifications {
            center.addObserver(
                self,
                selector: #selector(handlePowerStateNotification(_:)),
                name: name,
                object: NSApp
            )
        }
    }

    @objc private func handlePowerStateNotification(_ notification: Notification) {
        updatePlaybackPowerState()
    }

    func updatePlaybackPowerState() {
        guard let window else {
            isPaused = true
            return
        }

        let isVisibleOnScreen = window.occlusionState.contains(.visible)
            && window.isVisible
            && !window.isMiniaturized
            && !NSApp.isHidden

        if !isVisibleOnScreen {
            isPaused = true
        } else {
            isPaused = false
            preferredFramesPerSecond = NSApp.isActive ? 60 : 30
        }
    }
}

/// SwiftUI bridge around `MTKView` and `MetalEyeRenderer`.
struct MetalEyeView: NSViewRepresentable {
    let config: EyeConfiguration
    let previewTheme: PreviewTheme
    var showTerminalText: Bool = false

    final class Coordinator {
        var renderer: MetalEyeRenderer?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> MTKView {
        let view = InteractiveEyeMTKView()
        view.wantsLayer = true
        view.layer?.isOpaque = true

        let renderer = MetalEyeRenderer(
            metalView: view,
            config: config,
            previewTheme: previewTheme,
            showTerminalText: showTerminalText
        )
        context.coordinator.renderer = renderer

        view.onClickPoint = { [weak renderer] point, mtkView in
            renderer?.handleClick(atViewPoint: point, in: mtkView)
        }
        return view
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        context.coordinator.renderer?.config = config
        context.coordinator.renderer?.previewTheme = previewTheme
        context.coordinator.renderer?.showTerminalText = showTerminalText
        (nsView as? InteractiveEyeMTKView)?.updatePlaybackPowerState()
    }
}
