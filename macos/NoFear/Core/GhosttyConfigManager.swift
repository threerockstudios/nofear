// NoFear — © 2026 Three Rocks Studios. All rights reserved.

import AppKit
import Darwin
import Foundation

// MARK: - GhosttyConfigError

enum GhosttyConfigError: LocalizedError, Equatable {
    case notConnected
    case bookmarkResolutionFailed
    case shaderGenerationFailed(String)
    case writeFailed(String)
    case backupNotFound

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Connect your Ghostty configuration folder first."
        case .bookmarkResolutionFailed:
            return "Could not access the saved Ghostty folder bookmark. Please reconnect the folder."
        case .shaderGenerationFailed(let reason):
            return "Failed to generate shader: \(reason)"
        case .writeFailed(let reason):
            return "Failed to update Ghostty configuration: \(reason)"
        case .backupNotFound:
            return "No original Ghostty configuration backup was found."
        }
    }
}

// MARK: - GhosttyConfigManager

@MainActor
final class GhosttyConfigManager: ObservableObject {
    enum StatusBanner: Equatable {
        case applied
        case disabled
        case restored
        case error(String)

        var message: String {
            switch self {
            case .applied:
                return "Applied to Ghostty. Reload Ghostty config (⇧⌘,) to see changes."
            case .disabled:
                return "NoFear eyes disabled in Ghostty."
            case .restored:
                return "Original Ghostty configuration restored."
            case .error(let text):
                return text
            }
        }

        var isError: Bool {
            if case .error = self { return true }
            return false
        }

        var symbolName: String {
            switch self {
            case .applied:
                return "checkmark.circle.fill"
            case .disabled:
                return "pause.circle.fill"
            case .restored:
                return "arrow.uturn.backward.circle.fill"
            case .error:
                return "exclamationmark.triangle.fill"
            }
        }
    }

    static let ghosttyBundleID = "com.mitchellh.ghostty"
    static let blockStart = "# >>> nofear (managed by NoFear.app)"
    static let blockEnd = "# <<< nofear"
    static let activeShaderRelativePath = "shaders/nofear-active.glsl"
    static let pausedPrefix = "# [nofear-paused] "
    static let backupFilename = "config.nofear-backup"

    private static let folderPathDefaultsKey = "com.threerockstudios.nofear.ghosttyFolderPath"
    private static let legacyBookmarkDefaultsKey = "com.threerockstudios.nofear.ghosttyFolderBookmark"
    private static let appliedConfigDefaultsKey = "com.threerockstudios.nofear.appliedConfig"
    private static let eyeConfigDefaultsKey = "com.threerockstudios.nofear.eyeConfiguration"
    private static let previewThemeDefaultsKey = "com.threerockstudios.nofear.previewTheme"
    private static let sandboxMigrationFlagKey = "com.threerockstudios.nofear.didMigrateSandboxPrefs"

    @Published var isConnected: Bool = false
    @Published var connectedFolderDisplayPath: String? = nil
    @Published var isEnabledInGhostty: Bool = false
    @Published var hasBackup: Bool = false
    @Published var appliedConfig: EyeConfiguration? = nil
    @Published var statusBanner: StatusBanner? = nil
    @Published var isGhosttyRunning: Bool = false

    private(set) var initialDetectedStyle: EyeStyle?
    private var initialDetectedConfig: EyeConfiguration?
    private var connectedFolderURL: URL?

    private final class WorkspaceObserverBag: @unchecked Sendable {
        private let tokens: [NSObjectProtocol]

        init(tokens: [NSObjectProtocol]) {
            self.tokens = tokens
        }

        deinit {
            let center = NSWorkspace.shared.notificationCenter
            for token in tokens {
                center.removeObserver(token)
            }
        }
    }

    private var workspaceObserverBag: WorkspaceObserverBag?

    init() {
        refreshGhosttyRunningState()
        startObservingGhosttyLifecycle()
        connectInitialFolder()
    }

    // MARK: - Public Connection & Config API

    /// Opens `NSOpenPanel` so the user can choose a custom Ghostty config directory,
    /// saves its path, and returns any detected manual shader style.
    @discardableResult
    func connectFolder() -> EyeStyle? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.showsHiddenFiles = true
        panel.prompt = "Choose Folder"
        panel.title = "Select Ghostty Config Folder"
        panel.message = "Select your Ghostty config folder (usually ~/.config/ghostty)"
        panel.directoryURL = connectedFolderURL ?? Self.preferredGhosttyDirectoryURL()

        guard panel.runModal() == .OK, let folderURL = panel.url else {
            return nil
        }

        UserDefaults.standard.set(folderURL.path, forKey: Self.folderPathDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.legacyBookmarkDefaultsKey)

        connectedFolderURL = folderURL
        isConnected = true
        connectedFolderDisplayPath = Self.abbreviatedDisplayPath(for: folderURL.path)
        statusBanner = nil

        return inspectConnectedFolder(folderURL)
    }

    /// Clears any custom Ghostty folder override and resets connection state.
    func disconnectFolder() {
        UserDefaults.standard.removeObject(forKey: Self.folderPathDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.legacyBookmarkDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.appliedConfigDefaultsKey)
        connectedFolderURL = nil
        isConnected = false
        connectedFolderDisplayPath = nil
        isEnabledInGhostty = false
        hasBackup = false
        appliedConfig = nil
        statusBanner = nil
    }

    /// Writes the selected/customized shader into Ghostty's `shaders/` folder and updates `config`.
    func apply(_ config: EyeConfiguration) throws {
        guard isConnected else {
            statusBanner = .error(GhosttyConfigError.notConnected.localizedDescription)
            throw GhosttyConfigError.notConnected
        }

        let glslSource: String
        do {
            glslSource = try ShaderGenerator.generateGLSL(for: config)
        } catch {
            let err = GhosttyConfigError.shaderGenerationFailed(error.localizedDescription)
            statusBanner = .error(err.localizedDescription)
            throw err
        }

        do {
            try withGhosttyFolder { folderURL in
                let fm = FileManager.default

                // 1. Write shaders/nofear-active.glsl atomically.
                let shadersDir = folderURL.appendingPathComponent("shaders", isDirectory: true)
                try fm.createDirectory(at: shadersDir, withIntermediateDirectories: true)
                let activeShaderURL = folderURL.appendingPathComponent(Self.activeShaderRelativePath, isDirectory: false)
                try Data(glslSource.utf8).write(to: activeShaderURL, options: [.atomic])

                // 2. Locate active Ghostty config file (never creates a duplicate config file).
                let configURL = Self.resolveActiveConfigURL(in: folderURL)
                let backupURL = folderURL.appendingPathComponent(Self.backupFilename, isDirectory: false)

                let existingData: Data?
                if fm.fileExists(atPath: configURL.path) {
                    existingData = try Data(contentsOf: configURL)
                } else {
                    existingData = nil
                }

                // 3. Create one-time immutable backup before NoFear's first edit.
                if let existingData, !fm.fileExists(atPath: backupURL.path) {
                    try existingData.write(to: backupURL, options: [.atomic])
                }

                let existingText = existingData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let updatedText = Self.applyManagedBlock(to: existingText)
                try Data(updatedText.utf8).write(to: configURL, options: [.atomic])

                self.hasBackup = fm.fileExists(atPath: backupURL.path)
            }
        } catch let err as GhosttyConfigError {
            statusBanner = .error(err.localizedDescription)
            throw err
        } catch {
            let err = GhosttyConfigError.writeFailed(error.localizedDescription)
            statusBanner = .error(err.localizedDescription)
            throw err
        }

        let clamped = config.clamped()
        appliedConfig = clamped
        persistAppliedConfig(clamped)
        isEnabledInGhostty = true
        statusBanner = .applied
    }

    /// Enables or disables the NoFear custom-shader line in Ghostty's `config`.
    func setEnabled(_ enabled: Bool, currentConfig: EyeConfiguration) throws {
        guard isConnected else {
            statusBanner = .error(GhosttyConfigError.notConnected.localizedDescription)
            throw GhosttyConfigError.notConnected
        }

        if enabled {
            try apply(currentConfig)
            return
        }

        do {
            try withGhosttyFolder { folderURL in
                let fm = FileManager.default
                let configURL = Self.resolveActiveConfigURL(in: folderURL)
                guard fm.fileExists(atPath: configURL.path) else {
                    return
                }
                let existingText = try String(contentsOf: configURL, encoding: .utf8)
                let updatedText = Self.removeManagedBlock(from: existingText, uncommentPaused: false)
                try Data(updatedText.utf8).write(to: configURL, options: [.atomic])
            }
        } catch let err as GhosttyConfigError {
            statusBanner = .error(err.localizedDescription)
            throw err
        } catch {
            let err = GhosttyConfigError.writeFailed(error.localizedDescription)
            statusBanner = .error(err.localizedDescription)
            throw err
        }

        isEnabledInGhostty = false
        statusBanner = .disabled
    }

    /// Restores the user's original Ghostty `config` state by cleanly removing the NoFear
    /// managed block, uncommenting any paused manual shaders, removing `nofear-active.glsl`,
    /// or falling back to `config.nofear-backup` when no managed markers remain.
    func restoreOriginalConfig() throws {
        guard isConnected else {
            statusBanner = .error(GhosttyConfigError.notConnected.localizedDescription)
            throw GhosttyConfigError.notConnected
        }

        do {
            try withGhosttyFolder { folderURL in
                let fm = FileManager.default
                let configURL = Self.resolveActiveConfigURL(in: folderURL)
                let backupURL = folderURL.appendingPathComponent(Self.backupFilename, isDirectory: false)
                let activeShaderURL = folderURL.appendingPathComponent(Self.activeShaderRelativePath, isDirectory: false)

                let backupExists = fm.fileExists(atPath: backupURL.path)
                let configExists = fm.fileExists(atPath: configURL.path)
                let existingText = configExists ? (try String(contentsOf: configURL, encoding: .utf8)) : ""
                let hasMarkers = Self.containsManagedBlock(existingText) || existingText.contains(Self.pausedPrefix)

                guard backupExists || hasMarkers else {
                    throw GhosttyConfigError.backupNotFound
                }

                if hasMarkers {
                    let restoredText = Self.removeManagedBlock(from: existingText, uncommentPaused: true)
                    try Data(restoredText.utf8).write(to: configURL, options: [.atomic])
                } else if backupExists {
                    let backupData = try Data(contentsOf: backupURL)
                    try backupData.write(to: configURL, options: [.atomic])
                }

                if fm.fileExists(atPath: activeShaderURL.path) {
                    try? fm.removeItem(at: activeShaderURL)
                }

                self.hasBackup = fm.fileExists(atPath: backupURL.path)
            }
        } catch let err as GhosttyConfigError {
            statusBanner = .error(err.localizedDescription)
            throw err
        } catch {
            let err = GhosttyConfigError.writeFailed(error.localizedDescription)
            statusBanner = .error(err.localizedDescription)
            throw err
        }

        isEnabledInGhostty = false
        appliedConfig = nil
        UserDefaults.standard.removeObject(forKey: Self.appliedConfigDefaultsKey)
        statusBanner = .restored
    }

    /// Brings Ghostty to the foreground (triggering a native LaunchServices reopen event so
    /// Quick Terminal and windowless sessions visibly open a window) or launches it if installed.
    func openGhostty() {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.ghosttyBundleID).first
        let targetURL = running?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.ghosttyBundleID)

        if let running {
            isGhosttyRunning = true
            if #available(macOS 14.0, *) {
                NSApp.yieldActivation(to: running)
            }
        }

        guard let targetURL else {
            running?.activate(options: [.activateIgnoringOtherApps])
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: targetURL, configuration: configuration) { [weak self] _, error in
            Task { @MainActor [weak self] in
                if error != nil {
                    NSRunningApplication
                        .runningApplications(withBundleIdentifier: Self.ghosttyBundleID)
                        .first?
                        .activate(options: [.activateIgnoringOtherApps])
                }
                self?.refreshGhosttyRunningState()
            }
        }
    }

    /// Refreshes whether Ghostty (`com.mitchellh.ghostty`) is currently running.
    func refreshGhosttyRunningState() {
        isGhosttyRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.ghosttyBundleID).isEmpty
    }

    /// Dismisses the active status banner.
    func clearStatusBanner() {
        statusBanner = nil
    }

    /// Consumes a live Ghostty configuration recovered on launch (from `shaders/nofear-active.glsl`,
    /// a manual `custom-shader` line, or a migrated sandboxed plist) so the UI starts in sync with Ghostty.
    func consumeInitialDetectedConfig() -> EyeConfiguration? {
        defer { initialDetectedConfig = nil }
        return initialDetectedConfig
    }

    // MARK: - Direct Folder Auto-Connect & Inspection

    private func connectInitialFolder() {
        let migratedSandbox = migrateLegacySandboxedPreferencesIfNeeded()
        let folderURL = resolveInitialFolderURL()
        connectedFolderURL = folderURL
        isConnected = true
        connectedFolderDisplayPath = Self.abbreviatedDisplayPath(for: folderURL.path)
        initialDetectedStyle = inspectConnectedFolder(folderURL, didMigrateSandbox: migratedSandbox)
    }

    /// One-time seamless migration for users upgrading from an earlier App Sandbox (MAS) build
    /// whose `UserDefaults` lived inside `~/Library/Containers/com.threerockstudios.nofear/...`.
    @discardableResult
    private func migrateLegacySandboxedPreferencesIfNeeded() -> Bool {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Self.sandboxMigrationFlagKey) {
            return false
        }
        defaults.set(true, forKey: Self.sandboxMigrationFlagKey)

        // Never overwrite an unsandboxed install that already applied a configuration.
        if defaults.data(forKey: Self.appliedConfigDefaultsKey) != nil {
            return false
        }

        let sandboxPlistURL = URL(fileURLWithPath: Self.realUserHomePath(), isDirectory: true)
            .appendingPathComponent("Library/Containers/com.threerockstudios.nofear/Data/Library/Preferences/com.threerockstudios.nofear.plist")
        guard let plistData = try? Data(contentsOf: sandboxPlistURL),
              let dict = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            return false
        }

        var migrated = false
        if let appliedData = dict[Self.appliedConfigDefaultsKey] as? Data,
           (try? JSONDecoder().decode(EyeConfiguration.self, from: appliedData)) != nil {
            defaults.set(appliedData, forKey: Self.appliedConfigDefaultsKey)
            migrated = true
        }
        if let eyeData = dict[Self.eyeConfigDefaultsKey] as? Data,
           (try? JSONDecoder().decode(EyeConfiguration.self, from: eyeData)) != nil {
            defaults.set(eyeData, forKey: Self.eyeConfigDefaultsKey)
            migrated = true
        }
        if let themeRaw = dict[Self.previewThemeDefaultsKey] as? String,
           PreviewTheme(rawValue: themeRaw) != nil {
            defaults.set(themeRaw, forKey: Self.previewThemeDefaultsKey)
        }
        return migrated
    }

    private func resolveInitialFolderURL() -> URL {
        if let savedPath = UserDefaults.standard.string(forKey: Self.folderPathDefaultsKey),
           !savedPath.isEmpty {
            return URL(fileURLWithPath: savedPath, isDirectory: true)
        }

        // Seamless migration from earlier sandboxed builds that stored a bookmark.
        if let legacyData = UserDefaults.standard.data(forKey: Self.legacyBookmarkDefaultsKey) {
            var isStale = false
            if let legacyURL = try? URL(
                resolvingBookmarkData: legacyData,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                UserDefaults.standard.set(legacyURL.path, forKey: Self.folderPathDefaultsKey)
                UserDefaults.standard.removeObject(forKey: Self.legacyBookmarkDefaultsKey)
                return legacyURL
            }
            UserDefaults.standard.removeObject(forKey: Self.legacyBookmarkDefaultsKey)
        }

        return Self.preferredGhosttyDirectoryURL()
    }

    private func withGhosttyFolder<T>(_ body: (URL) throws -> T) throws -> T {
        guard isConnected else {
            throw GhosttyConfigError.notConnected
        }
        let folderURL = connectedFolderURL ?? resolveInitialFolderURL()
        connectedFolderURL = folderURL
        return try body(folderURL)
    }

    @discardableResult
    private func inspectConnectedFolder(_ folderURL: URL, didMigrateSandbox: Bool = false) -> EyeStyle? {
        let fm = FileManager.default
        let configURL = Self.resolveActiveConfigURL(in: folderURL)
        let backupURL = folderURL.appendingPathComponent(Self.backupFilename, isDirectory: false)
        let activeShaderURL = folderURL.appendingPathComponent(Self.activeShaderRelativePath, isDirectory: false)

        hasBackup = fm.fileExists(atPath: backupURL.path)

        let configText = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        isEnabledInGhostty = Self.containsManagedBlock(configText)

        let savedApplied = isEnabledInGhostty ? loadPersistedAppliedConfig() : nil
        appliedConfig = savedApplied

        // Detect either an active manual NoFear shader line in `config` or our active generated shader.
        if let manualStyle = Self.detectManualNoFearStyle(in: configText) {
            if !isEnabledInGhostty && UserDefaults.standard.data(forKey: Self.eyeConfigDefaultsKey) == nil {
                initialDetectedConfig = EyeConfiguration(style: manualStyle)
            }
            return manualStyle
        }

        if isEnabledInGhostty,
           let activeShaderText = try? String(contentsOf: activeShaderURL, encoding: .utf8),
           let headerConfig = Self.parseGeneratedHeaderConfig(activeShaderText) {
            if let existing = savedApplied, existing.isVisuallyEquivalent(to: headerConfig) {
                if didMigrateSandbox {
                    initialDetectedConfig = existing
                }
            } else {
                // Live `shaders/nofear-active.glsl` on disk is newer or from another Mac / fresh install.
                appliedConfig = headerConfig
                persistAppliedConfig(headerConfig)
                initialDetectedConfig = headerConfig
            }
            return headerConfig.style
        }
        return nil
    }

    private func persistAppliedConfig(_ config: EyeConfiguration) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.appliedConfigDefaultsKey)
        }
    }

    private func loadPersistedAppliedConfig() -> EyeConfiguration? {
        guard let data = UserDefaults.standard.data(forKey: Self.appliedConfigDefaultsKey),
              let decoded = try? JSONDecoder().decode(EyeConfiguration.self, from: data) else {
            return nil
        }
        return decoded.clamped()
    }

    private func startObservingGhosttyLifecycle() {
        let center = NSWorkspace.shared.notificationCenter
        let launchObs = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshGhosttyRunningState()
            }
        }
        let termObs = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshGhosttyRunningState()
            }
        }
        workspaceObserverBag = WorkspaceObserverBag(tokens: [launchObs, termObs])
    }

    // MARK: - Sandbox-Safe Home & Config File Resolution

    /// Returns the real user home directory (`/Users/<name>`) even when running inside App Sandbox.
    static func realUserHomePath() -> String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return String(cString: dir)
        }
        return NSHomeDirectory()
    }

    static func preferredGhosttyDirectoryURL() -> URL {
        let home = realUserHomePath()
        let xdgURL = URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("ghostty", isDirectory: true)
        let appSupportURL = URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("com.mitchellh.ghostty", isDirectory: true)

        let fm = FileManager.default
        if fm.fileExists(atPath: xdgURL.path) {
            return xdgURL
        }
        if fm.fileExists(atPath: appSupportURL.path) {
            return appSupportURL
        }
        return xdgURL
    }

    static func abbreviatedDisplayPath(for fullPath: String) -> String {
        let home = realUserHomePath()
        if fullPath == home {
            return "~"
        }
        if fullPath.hasPrefix(home + "/") {
            return "~" + fullPath.dropFirst(home.count)
        }
        return fullPath
    }

    /// Prefers existing non-empty `config.ghostty` or `config` inside `folderURL` (never creates a duplicate).
    static func resolveActiveConfigURL(in folderURL: URL) -> URL {
        let fm = FileManager.default
        let ghosttyExtURL = folderURL.appendingPathComponent("config.ghostty", isDirectory: false)
        let plainURL = folderURL.appendingPathComponent("config", isDirectory: false)

        let ghosttySize = fileSizeIfExists(ghosttyExtURL, fm: fm)
        let plainSize = fileSizeIfExists(plainURL, fm: fm)

        if let s = ghosttySize, s > 0 { return ghosttyExtURL }
        if let s = plainSize, s > 0 { return plainURL }
        if ghosttySize != nil { return ghosttyExtURL }
        return plainURL
    }

    private static func fileSizeIfExists(_ url: URL, fm: FileManager) -> Int? {
        guard fm.fileExists(atPath: url.path) else { return nil }
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.intValue ?? 0
    }

    // MARK: - Pure Config Text Transformations (Deterministic & Unit-Testable)

    static func containsManagedBlock(_ text: String) -> Bool {
        let lines = splitPreservingLineEndings(text).lines
        var sawStart = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == blockStart {
                sawStart = true
            } else if sawStart && trimmed == blockEnd {
                return true
            }
        }
        return false
    }

    /// Detects an active (uncommented) manual `custom-shader = ...` line referencing any of the 7 NoFear shaders.
    static func detectManualNoFearStyle(in text: String) -> EyeStyle? {
        let lines = splitPreservingLineEndings(text).lines
        var insideManaged = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == blockStart { insideManaged = true; continue }
            if trimmed == blockEnd { insideManaged = false; continue }
            if insideManaged { continue }
            if let style = matchedManualNoFearStyle(onLine: line) {
                return style
            }
        }
        return nil
    }

    nonisolated static func detectStyleFromGeneratedHeader(_ glsl: String) -> EyeStyle? {
        parseGeneratedHeaderConfig(glsl)?.style
    }

    /// Parses the first-line `// Generated by NoFear (...)` header written by `ShaderGenerator`
    /// so fresh installs, sandbox-to-direct upgrades, and synced dotfiles recover the exact active
    /// style, colors, sliders, blink toggle, and dark/light overrides directly from Ghostty's shader.
    nonisolated static func parseGeneratedHeaderConfig(_ glsl: String) -> EyeConfiguration? {
        guard let firstLine = glsl.split(separator: "\n", maxSplits: 1).first else { return nil }
        let line = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "// Generated by NoFear ("
        guard line.hasPrefix(prefix), line.hasSuffix(")") else { return nil }

        let inner = String(line.dropFirst(prefix.count).dropLast())

        if inner.hasPrefix("stock ") {
            let rawStyle = inner.dropFirst("stock ".count).trimmingCharacters(in: .whitespaces)
            guard let style = EyeStyle(rawValue: rawStyle) else { return nil }
            return EyeConfiguration(style: style)
        }

        guard inner.hasPrefix("custom ") else { return nil }
        let rest = String(inner.dropFirst("custom ".count))
        let parts = rest.split(separator: ";", maxSplits: 1)
        let rawStyle = parts[0].trimmingCharacters(in: .whitespaces)
        guard let style = EyeStyle(rawValue: rawStyle) else { return nil }

        guard parts.count == 2 else {
            return EyeConfiguration(style: style)
        }
        let body = parts[1].trimmingCharacters(in: .whitespaces)

        // Dual-theme format: `dark[...], light[...]`
        if body.hasPrefix("dark["),
           let darkClose = body.firstIndex(of: "]"),
           let lightRange = body.range(of: "light["),
           body.hasSuffix("]") {
            let darkStart = body.index(body.startIndex, offsetBy: 5)
            let darkStr = String(body[darkStart..<darkClose])
            let lightStr = String(body[lightRange.upperBound..<body.index(before: body.endIndex)])
            let darkAdj = parseHeaderAdjustments(darkStr)
            let lightAdj = parseHeaderAdjustments(lightStr)
            return EyeConfiguration(
                style: style,
                separateThemes: true,
                dark: darkAdj,
                light: lightAdj
            ).clamped()
        }

        // Unified custom format: `iris=#FDF67D, browIntensity=0.40, opacity=0.25`
        let adj = parseHeaderAdjustments(body)
        return EyeConfiguration(
            style: style,
            separateThemes: false,
            dark: adj,
            light: adj
        ).clamped()
    }

    nonisolated private static func parseHeaderAdjustments(_ summary: String) -> EyeThemeAdjustments {
        let trimmed = summary.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == "stock" {
            return .stock
        }
        var adj = EyeThemeAdjustments.stock
        for token in trimmed.split(separator: ",") {
            let kv = token.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = kv[0].trimmingCharacters(in: .whitespaces)
            let val = kv[1].trimmingCharacters(in: .whitespaces)
            switch key {
            case "iris":
                adj.customIrisColor = RGBColor.parse(hex: val)
            case "brow":
                adj.customBrowColor = RGBColor.parse(hex: val)
            case "browIntensity":
                if let v = Double(val) { adj.browIntensity = v }
            case "scale":
                if let v = Double(val) { adj.eyeScale = v }
            case "opacity":
                if let v = Double(val) { adj.eyeOpacity = v }
            case "blink":
                switch val.lowercased() {
                case "off", "false":
                    adj.blinkMode = .off
                case "rare", "less", "calm":
                    adj.blinkMode = .rare
                default:
                    adj.blinkMode = .normal
                }
            case "pupil":
                if let p = AsciiPupilStyle(rawValue: val.lowercased()) { adj.asciiPupil = p }
            default:
                break
            }
        }
        return adj.clamped()
    }

    /// Inserts or updates the managed NoFear block, pausing any manual NoFear `custom-shader` lines
    /// while leaving all other lines and non-NoFear `custom-shader` directives untouched.
    static func applyManagedBlock(to originalText: String) -> String {
        let parsed = splitPreservingLineEndings(originalText)
        let cleaned = stripManagedBlockLines(parsed.lines)

        // Pause any active manual NoFear `custom-shader` lines so Ghostty never renders double eyes.
        var transformed: [String] = []
        transformed.reserveCapacity(cleaned.count + 3)
        for line in cleaned {
            if matchedManualNoFearStyle(onLine: line) != nil {
                transformed.append(pausedPrefix + line)
            } else {
                transformed.append(line)
            }
        }

        let managedBlock = [
            blockStart,
            "custom-shader = \(activeShaderRelativePath)",
            blockEnd
        ]

        // Insert right before the first remaining active non-NoFear `custom-shader` line
        // so cursor-trail shaders (e.g. cursor_blaze.glsl) draw cleanly on top of the eyes.
        if let firstOtherShaderIdx = transformed.firstIndex(where: { isActiveCustomShaderLine($0) }) {
            transformed.insert(contentsOf: managedBlock, at: firstOtherShaderIdx)
        } else {
            transformed.append(contentsOf: managedBlock)
        }

        return joinLines(transformed, lineEnding: parsed.lineEnding, trailingNewline: parsed.hadTrailingNewline || originalText.isEmpty)
    }

    /// Removes the managed NoFear block. When `uncommentPaused` is `true`, also restores any
    /// `# [nofear-paused] ` manual shader lines verbatim.
    static func removeManagedBlock(from originalText: String, uncommentPaused: Bool) -> String {
        let parsed = splitPreservingLineEndings(originalText)
        var lines = stripManagedBlockLines(parsed.lines)

        if uncommentPaused {
            lines = lines.map { line in
                if line.hasPrefix(pausedPrefix) {
                    return String(line.dropFirst(pausedPrefix.count))
                }
                return line
            }
        }

        return joinLines(lines, lineEnding: parsed.lineEnding, trailingNewline: parsed.hadTrailingNewline)
    }

    // MARK: - Line Parsing Utilities

    private static func splitPreservingLineEndings(_ text: String) -> (lines: [String], lineEnding: String, hadTrailingNewline: Bool) {
        let lineEnding = text.contains("\r\n") ? "\r\n" : "\n"
        if text.isEmpty {
            return ([], "\n", false)
        }
        let hadTrailingNewline = text.hasSuffix("\n")
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        if hadTrailingNewline && lines.last == "" {
            lines.removeLast()
        }
        return (lines, lineEnding, hadTrailingNewline)
    }

    private static func joinLines(_ lines: [String], lineEnding: String, trailingNewline: Bool) -> String {
        if lines.isEmpty {
            return ""
        }
        let body = lines.joined(separator: lineEnding)
        return trailingNewline ? (body + lineEnding) : body
    }

    private static func stripManagedBlockLines(_ lines: [String]) -> [String] {
        var result: [String] = []
        result.reserveCapacity(lines.count)
        var insideManaged = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == blockStart {
                insideManaged = true
                continue
            }
            if insideManaged {
                if trimmed == blockEnd {
                    insideManaged = false
                }
                continue
            }
            result.append(line)
        }
        return result
    }

    private static func parseActiveCustomShaderValue(onLine line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        guard let eqIdx = trimmed.firstIndex(of: "=") else { return nil }
        let key = trimmed[..<eqIdx].trimmingCharacters(in: .whitespaces).lowercased()
        guard key == "custom-shader" else { return nil }
        var val = trimmed[trimmed.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
        if (val.hasPrefix("\"") && val.hasSuffix("\"")) || (val.hasPrefix("'") && val.hasSuffix("'")),
           val.count >= 2 {
            val = String(val.dropFirst().dropLast())
        }
        return val.isEmpty ? nil : val
    }

    private static func isActiveCustomShaderLine(_ line: String) -> Bool {
        parseActiveCustomShaderValue(onLine: line) != nil
    }

    private static func matchedManualNoFearStyle(onLine line: String) -> EyeStyle? {
        guard let pathValue = parseActiveCustomShaderValue(onLine: line) else { return nil }
        let filename = URL(fileURLWithPath: pathValue).lastPathComponent.lowercased()
        return EyeStyle.allCases.first { $0.glslFilename.lowercased() == filename }
    }
}
