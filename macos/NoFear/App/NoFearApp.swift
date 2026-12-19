// NoFear — © 2026 Three Rocks Studios. All rights reserved.

import AppKit
import Sparkle
import SwiftUI

// MARK: - App Command Bridge

/// Main-actor bridge connecting macOS Menu Bar commands to the active single-window UI
/// without relying on fragile SwiftUI focus chains.
@MainActor
final class NoFearCommandState: ObservableObject {
    static let shared = NoFearCommandState()

    @Published var canReset: Bool = false

    var applyAction: (() -> Void)?
    var resetAction: (() -> Void)?
    var connectFolderAction: (() -> Void)?
    var removeFromGhosttyAction: (() -> Void)?
    var previousStyleAction: (() -> Void)?
    var nextStyleAction: (() -> Void)?
    var checkForUpdatesAction: (() -> Void)?

    private init() {}
}

// MARK: - App Delegate

@MainActor
final class NoFearAppDelegate: NSObject, NSApplicationDelegate {
    private(set) var updaterController: SPUStandardUpdaterController?
    private var pendingUpdateCheck = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        DockEyeAnimator.shared.start()
        NoFearMetrics.trackActive()

        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.updaterController = controller
        NoFearCommandState.shared.checkForUpdatesAction = { [weak self] in
            self?.checkForUpdates(nil)
        }

        if pendingUpdateCheck {
            pendingUpdateCheck = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.checkForUpdates(nil)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        NoFearMetrics.trackActive()
    }

    func applicationWillTerminate(_ notification: Notification) {
        DockEyeAnimator.shared.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        bringMainWindowToFront()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let wantsUpdate = urls.contains { url in
            guard url.scheme?.lowercased() == "nofear" else { return false }
            let host = url.host?.lowercased() ?? ""
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            return host == "update" || path == "update"
        }
        guard wantsUpdate else { return }

        bringMainWindowToFront()

        if updaterController != nil {
            checkForUpdates(nil)
        } else {
            pendingUpdateCheck = true
        }
    }

    func checkForUpdates(_ sender: Any? = nil) {
        bringMainWindowToFront()
        updaterController?.checkForUpdates(sender)
    }

    private func bringMainWindowToFront() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }

        if let window = NSApp.windows.first(where: { $0.canBecomeKey }) ?? NSApp.windows.first {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
    }
}

// MARK: - App Entry Point

@main
struct NoFearApp: App {
    @NSApplicationDelegateAdaptor(NoFearAppDelegate.self) private var appDelegate
    @StateObject private var ghosttyManager: GhosttyConfigManager
    @ObservedObject private var commandState = NoFearCommandState.shared

    init() {
        NoFearMetrics.configure()
        _ghosttyManager = StateObject(wrappedValue: GhosttyConfigManager())
    }

    var body: some Scene {
        Window("NoFear", id: "main") {
            ContentView()
                .environmentObject(ghosttyManager)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 512, height: 536)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    appDelegate.checkForUpdates(nil)
                }
            }

            CommandGroup(replacing: .newItem) {}

            CommandMenu("Style") {
                Button("Previous Eye Style") {
                    commandState.previousStyleAction?()
                }
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button("Next Eye Style") {
                    commandState.nextStyleAction?()
                }
                .keyboardShortcut(.rightArrow, modifiers: [])
            }

            CommandMenu("Ghostty") {
                Button("Apply to Ghostty") {
                    commandState.applyAction?()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!ghosttyManager.isConnected)

                Button("Reset Style") {
                    commandState.resetAction?()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!commandState.canReset)

                Divider()

                Button(ghosttyManager.isConnected ? "Change Ghostty Folder…" : "Connect Ghostty Folder…") {
                    commandState.connectFolderAction?()
                }

                Button("View in Ghostty") {
                    ghosttyManager.openGhostty()
                }

                Divider()

                Button("Remove NoFear from Ghostty…") {
                    commandState.removeFromGhosttyAction?()
                }
                .disabled(!ghosttyManager.isConnected || !ghosttyManager.isEnabledInGhostty)
            }
        }
    }
}
