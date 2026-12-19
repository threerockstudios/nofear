// NoFear — © 2026 Three Rocks Studios. All rights reserved.

import AppKit
import SwiftUI

// MARK: - Apple Studio Theme (Increase-Contrast Safe)

struct NoFearTheme {
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    // MARK: Studio Window Canvas

    var windowCanvasGradient: LinearGradient {
        if isDark {
            return LinearGradient(
                colors: [Color(rgbHex: 0x1E2026), Color(rgbHex: 0x181A1F)],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                colors: [Color(rgbHex: 0xEFF1F5), Color(rgbHex: 0xE7EAF0)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    var windowBackgroundNSColor: NSColor {
        if isDark {
            return NSColor(srgbRed: 30.0 / 255.0, green: 32.0 / 255.0, blue: 38.0 / 255.0, alpha: 1.0)
        } else {
            return NSColor(srgbRed: 239.0 / 255.0, green: 241.0 / 255.0, blue: 245.0 / 255.0, alpha: 1.0)
        }
    }

    // MARK: Brand Accent (Ruby Crimson)

    var crimson: Color {
        isDark ? Color(rgbHex: 0xD62E2E) : Color(rgbHex: 0xC92525)
    }

    var crimsonAccent: Color { crimson }

    var crimsonHover: Color {
        isDark ? Color(rgbHex: 0xE33B3B) : Color(rgbHex: 0xB31E1E)
    }

    // MARK: Tactile Elevated & Recessed Surfaces

    var cardFill: Color {
        isDark ? Color(rgbHex: 0x252830) : Color.white
    }

    var cardBorder: Color {
        isDark ? Color.white.opacity(0.085) : Color.black.opacity(0.075)
    }

    var cardShadow: Color {
        isDark ? Color.black.opacity(0.26) : Color.black.opacity(0.045)
    }

    var controlFill: Color {
        isDark ? Color(rgbHex: 0x2A2D36) : Color.white
    }

    var controlHoverFill: Color {
        isDark ? Color(rgbHex: 0x323642) : Color(rgbHex: 0xFAFBFC)
    }

    var controlBorder: Color {
        isDark ? Color.white.opacity(0.095) : Color.black.opacity(0.085)
    }

    var controlHoverBorder: Color {
        isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.15)
    }

    var footerFill: Color {
        isDark ? Color(rgbHex: 0x16181D) : Color(rgbHex: 0xE6E9F0)
    }

    var hairline: Color {
        isDark ? Color.white.opacity(0.075) : Color.black.opacity(0.075)
    }

    // MARK: Custom Studio Controls

    var sliderTrack: Color {
        isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.10)
    }

    var sliderDefaultFill: Color {
        isDark ? Color.white.opacity(0.30) : Color.black.opacity(0.28)
    }

    var switchTrackOff: Color {
        isDark ? Color.white.opacity(0.15) : Color.black.opacity(0.14)
    }

    // MARK: Semantic Typography & Status

    var textTertiary: Color {
        isDark ? Color.white.opacity(0.42) : Color.black.opacity(0.42)
    }

    var statusGreen: Color {
        isDark ? Color(rgbHex: 0x3FB950) : Color(rgbHex: 0x1F883D)
    }

    var statusRed: Color {
        isDark ? Color(rgbHex: 0xF85149) : Color(rgbHex: 0xCF222E)
    }
}

extension Color {
    init(rgbHex: UInt32, opacity: Double = 1.0) {
        let r = Double((rgbHex >> 16) & 0xFF) / 255.0
        let g = Double((rgbHex >> 8) & 0xFF) / 255.0
        let b = Double(rgbHex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

// MARK: - Native NSColorPanel Coordinator

@MainActor
private final class StudioColorPanelController: NSObject {
    enum Target: Equatable {
        case iris
        case brows
    }

    static let shared = StudioColorPanelController()

    private var activeTarget: Target?
    private var onColorChange: ((RGBColor) -> Void)?
    private var isSyncingColor = false
    private var isObservingClose = false

    private override init() {
        super.init()
    }

    func open(target: Target, initialColor: RGBColor, onChange: @escaping (RGBColor) -> Void) {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = true

        activeTarget = target
        onColorChange = onChange

        isSyncingColor = true
        panel.color = initialColor.nsColor
        isSyncingColor = false

        panel.setTarget(self)
        panel.setAction(#selector(panelColorDidChange(_:)))

        if !isObservingClose {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(panelWillClose(_:)),
                name: NSWindow.willCloseNotification,
                object: panel
            )
            isObservingClose = true
        }

        panel.orderFront(nil)
    }

    func syncIfActive(target: Target, color: RGBColor) {
        guard activeTarget == target else { return }
        let panel = NSColorPanel.shared
        guard panel.isVisible else { return }
        isSyncingColor = true
        panel.color = color.nsColor
        isSyncingColor = false
    }

    @objc private func panelWillClose(_ notification: Notification) {
        activeTarget = nil
        onColorChange = nil
    }

    @objc private func panelColorDidChange(_ sender: NSColorPanel) {
        guard !isSyncingColor, activeTarget != nil else { return }
        let picked = sender.color
        if let srgb = picked.usingColorSpace(.sRGB) {
            let rgb = RGBColor(
                r: Double(srgb.redComponent),
                g: Double(srgb.greenComponent),
                b: Double(srgb.blueComponent)
            )
            onColorChange?(rgb)
        } else if let deviceRGB = picked.usingColorSpace(.deviceRGB) {
            let rgb = RGBColor(
                r: Double(deviceRGB.redComponent),
                g: Double(deviceRGB.greenComponent),
                b: Double(deviceRGB.blueComponent)
            )
            onColorChange?(rgb)
        }
    }
}

// MARK: - Main Content View

struct ContentView: View {
    @EnvironmentObject private var ghosttyManager: GhosttyConfigManager
    @Environment(\.colorScheme) private var colorScheme

    @State private var config: EyeConfiguration
    @State private var previewTheme: PreviewTheme
    @State private var showTerminalText: Bool
    @State private var styleThumbnails: [EyeStyle: NSImage]
    @State private var showingRemoveConfirm: Bool = false
    @State private var showingResetConfirm: Bool = false
    @State private var previewToastText: String? = nil
    @State private var previewToastWasRemoved: Bool = false
    @State private var previewToastTask: Task<Void, Never>? = nil

    init(
        initialConfig: EyeConfiguration = EyeConfiguration.load(),
        initialPreviewTheme: PreviewTheme = PreviewTheme.load(),
        initialShowTerminalText: Bool = false
    ) {
        _config = State(initialValue: initialConfig)
        _previewTheme = State(initialValue: initialPreviewTheme)
        _showTerminalText = State(initialValue: initialShowTerminalText)
        _styleThumbnails = State(initialValue: MetalEyeRenderer.renderThumbnails(for: initialPreviewTheme))
    }

    private static let productPageURL = URL(string: "https://www.threerockstudios.com/nofear")!

    private static let curatedIrisPresets: [ColorPreset] = [
        ColorPreset(name: "Ruby", hex: "#C92525"),
        ColorPreset(name: "Teal", hex: "#1F8A8C"),
        ColorPreset(name: "Emerald", hex: "#22A55B"),
        ColorPreset(name: "Amber", hex: "#E08A1E"),
        ColorPreset(name: "Yellow", hex: "#F7EA2C"),
        ColorPreset(name: "Violet", hex: "#8A3FFC"),
        ColorPreset(name: "Ice", hex: "#C8D6E5")
    ]

    private static let curatedBrowPresets: [ColorPreset] = [
        ColorPreset(name: "Obsidian", hex: "#121216"),
        ColorPreset(name: "Graphite", hex: "#4A505C"),
        ColorPreset(name: "Slate", hex: "#6B7688"),
        ColorPreset(name: "Silver", hex: "#C8CFD8")
    ]

    private static let asciiBrowPresets: [ColorPreset] = [
        ColorPreset(name: "Obsidian", hex: "#121216"),
        ColorPreset(name: "Slate", hex: "#6B7688"),
        ColorPreset(name: "Silver", hex: "#C8CFD8")
    ]

    private var displayedBrowPresets: [ColorPreset] {
        config.style == .cowsayEyesAscii ? Self.asciiBrowPresets : Self.curatedBrowPresets
    }

    // MARK: Derived State

    private var theme: NoFearTheme {
        NoFearTheme(colorScheme: colorScheme)
    }

    private var activeAdjustments: EyeThemeAdjustments {
        config.adjustments(for: previewTheme)
    }

    private var activeEffectiveIrisColor: RGBColor {
        config.effectiveIrisColor(for: previewTheme)
    }

    private var activeEffectiveBrowColor: RGBColor {
        config.effectiveBrowColor(for: previewTheme)
    }

    private var browIntensityBinding: Binding<Double> {
        Binding(
            get: { config.adjustments(for: previewTheme).browIntensity },
            set: { newValue in
                config.updateAdjustments(for: previewTheme) { $0.browIntensity = newValue }
            }
        )
    }

    private var eyeScaleBinding: Binding<Double> {
        Binding(
            get: { config.adjustments(for: previewTheme).eyeScale },
            set: { newValue in
                config.updateAdjustments(for: previewTheme) { $0.eyeScale = newValue }
            }
        )
    }

    private var eyeOpacityBinding: Binding<Double> {
        Binding(
            get: { config.adjustments(for: previewTheme).eyeOpacity },
            set: { newValue in
                config.updateAdjustments(for: previewTheme) { $0.eyeOpacity = newValue }
            }
        )
    }

    private var blinkModeBinding: Binding<BlinkMode> {
        Binding(
            get: { config.adjustments(for: previewTheme).blinkMode },
            set: { newValue in
                config.updateAdjustments(for: previewTheme) { $0.blinkMode = newValue }
            }
        )
    }

    private var asciiPupilBinding: Binding<AsciiPupilStyle> {
        Binding(
            get: { config.adjustments(for: previewTheme).asciiPupil },
            set: { newValue in
                config.updateAdjustments(for: previewTheme) { $0.asciiPupil = newValue }
            }
        )
    }

    private var hasUnappliedChanges: Bool {
        guard ghosttyManager.isEnabledInGhostty, let applied = ghosttyManager.appliedConfig else {
            return true
        }
        return !config.isVisuallyEquivalent(to: applied)
    }

    private var revertableAppliedConfig: EyeConfiguration? {
        guard ghosttyManager.isConnected,
              ghosttyManager.isEnabledInGhostty,
              let applied = ghosttyManager.appliedConfig,
              !config.isVisuallyEquivalent(to: applied) else {
            return nil
        }
        return applied
    }

    private var canRevertAfterReset: Bool {
        guard ghosttyManager.isConnected,
              ghosttyManager.isEnabledInGhostty,
              let applied = ghosttyManager.appliedConfig else {
            return false
        }
        return config.isVisuallyEquivalent(to: applied)
            && !config.stockOnly().isVisuallyEquivalent(to: applied)
    }

    private func triggerResetStyle() {
        guard config.isCustomized, !showingRemoveConfirm else { return }
        if canRevertAfterReset {
            performResetStyle()
        } else {
            showingResetConfirm = true
        }
    }

    private func performResetStyle() {
        withAnimation(.easeInOut(duration: 0.14)) {
            config.resetCustomizations()
        }
        syncColorPanels(for: previewTheme)
    }

    private var activeErrorMessage: String? {
        if case .error(let message) = ghosttyManager.statusBanner {
            return message
        }
        return nil
    }

    private var isGhosttyAvailable: Bool {
        ghosttyManager.isGhosttyRunning
            || NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mitchellh.ghostty") != nil
    }

    private var canRemoveFromGhostty: Bool {
        ghosttyManager.isConnected && ghosttyManager.isEnabledInGhostty
    }

    private var isCustomIrisWheelActive: Bool {
        guard let custom = activeAdjustments.customIrisColor else { return false }
        return !Self.curatedIrisPresets.contains(where: { $0.color.hex == custom.hex })
    }

    private var isCustomBrowWheelActive: Bool {
        guard let custom = activeAdjustments.customBrowColor else { return false }
        return !displayedBrowPresets.contains(where: { $0.color.hex == custom.hex })
    }

    private func nativeIrisHex(for style: EyeStyle) -> String {
        switch style {
        case .cowsayEyes:
            return "#1F8A8C"
        case .cowsayEyesAscii:
            return "#00D438"
        case .cowsayEyesRed,
             .cowsayEyesNofear,
             .nofearTwin,
             .nofearPerspective,
             .nofearPerspectiveRight,
             .nofearCocked:
            return "#C92525"
        }
    }

    private func nativeBrowHex(for style: EyeStyle) -> String {
        switch style {
        case .cowsayEyesRed, .cowsayEyes:
            return "#6B7688"
        case .cowsayEyesAscii:
            return "#00D438"
        case .cowsayEyesNofear,
             .nofearTwin,
             .nofearPerspective,
             .nofearPerspectiveRight,
             .nofearCocked:
            return "#121216"
        }
    }

    private func isIrisPresetSelected(_ preset: ColorPreset) -> Bool {
        (activeAdjustments.customIrisColor == nil && preset.color.hex == nativeIrisHex(for: config.style))
            || activeAdjustments.customIrisColor?.hex == preset.color.hex
    }

    private func isBrowPresetSelected(_ preset: ColorPreset) -> Bool {
        (activeAdjustments.customBrowColor == nil && preset.color.hex == nativeBrowHex(for: config.style))
            || activeAdjustments.customBrowColor?.hex == preset.color.hex
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            VStack(spacing: 8) {
                heroPreviewCard
                styleThumbnailStrip
                customizationCard
            }
            .padding(.horizontal, 12)
            .padding(.top, 2)
            .padding(.bottom, 8)

            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            footerBar
        }
        .frame(
            minWidth: 508,
            idealWidth: 512,
            maxWidth: 620,
            minHeight: 526,
            idealHeight: 536,
            maxHeight: 640
        )
        .background(
            theme.windowCanvasGradient
                .ignoresSafeArea()
        )
        .background(WindowChromeConfigurator(backgroundColor: theme.windowBackgroundNSColor))
        .ignoresSafeArea(.container, edges: .top)
        .alert("Remove NoFear from Ghostty?", isPresented: $showingRemoveConfirm) {
            Button("Remove Shader", role: .destructive) {
                performRemoveFromGhostty()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes NoFear's shader from your Ghostty config without affecting any other settings.")
        }
        .alert("Reset Style?", isPresented: $showingResetConfirm) {
            Button("Reset") {
                performResetStyle()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Resets the preview to this style's defaults and re-links Dark & Light settings. Ghostty won't change until you click Apply.")
        }
        .onAppear {
            if let adopted = ghosttyManager.consumeInitialDetectedConfig() {
                config = adopted
                previewTheme = PreviewTheme.load()
                syncColorPanels(for: previewTheme)
            }
            ghosttyManager.refreshGhosttyRunningState()
            bindMenuCommands()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            ghosttyManager.refreshGhosttyRunningState()
        }
        .onChange(of: config) { newValue in
            newValue.save()
            NoFearCommandState.shared.canReset = newValue.isCustomized
            if case .error = ghosttyManager.statusBanner {
                ghosttyManager.clearStatusBanner()
            }
            dismissPreviewToast()
        }
        .onChange(of: previewTheme) { newValue in
            newValue.save()
            syncColorPanels(for: newValue)
        }
        .onDisappear {
            previewToastTask?.cancel()
            previewToastTask = nil
        }
    }

    // MARK: 1. Ultra-Minimal Draggable Header Bar

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack(alignment: .leading) {
                WindowDragArea()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Text("NOFEAR")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(1.8)
                    .foregroundStyle(.primary)
                    .padding(.leading, 76)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            overflowMenu
                .padding(.trailing, 12)
        }
        .frame(height: 36)
    }

    private var overflowMenu: some View {
        Menu {
            Button {
                connectGhosttyFolder()
            } label: {
                Label(
                    ghosttyManager.isConnected ? "Change Ghostty Folder…" : "Connect Ghostty Folder…",
                    systemImage: "folder"
                )
            }

            Button(role: .destructive) {
                showingRemoveConfirm = true
            } label: {
                Label("Remove NoFear from Ghostty…", systemImage: "trash")
            }
            .disabled(!canRemoveFromGhostty)

            Divider()

            Button {
                NoFearCommandState.shared.checkForUpdatesAction?()
            } label: {
                Label("Check for Updates…", systemImage: "arrow.triangle.2.circlepath")
            }

            Button {
                NSWorkspace.shared.open(Self.productPageURL)
            } label: {
                Label("NoFear Website", systemImage: "globe")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More options")
    }

    // MARK: 2. Pure Clean Hero Preview

    private var heroPreviewCard: some View {
        ZStack {
            MetalEyeView(
                config: config,
                previewTheme: previewTheme,
                showTerminalText: showTerminalText
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .topLeading) {
            PreviewTerminalTextPill(
                showTerminalText: $showTerminalText,
                previewTheme: previewTheme
            )
            .padding(10)
        }
        .overlay(alignment: .topTrailing) {
            PreviewOverlayControls(
                previewTheme: $previewTheme,
                separateThemes: config.separateThemes,
                darkIsCustomized: config.dark.isCustomized(for: config.style),
                lightIsCustomized: config.light.isCustomized(for: config.style)
            ) {
                withAnimation(.easeInOut(duration: 0.14)) {
                    config.setSeparateThemes(!config.separateThemes, activeTheme: previewTheme)
                }
                syncColorPanels(for: previewTheme)
            }
            .padding(10)
        }
        .overlay(alignment: .bottom) {
            if let previewToastText {
                PreviewReloadToast(
                    text: previewToastText,
                    wasRemoved: previewToastWasRemoved,
                    previewTheme: previewTheme
                )
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(minHeight: 170, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(previewTheme == .dark ? Color(rgbHex: 0x171B21) : Color(rgbHex: 0xF5F7FA))
                .shadow(
                    color: Color.black.opacity(theme.isDark ? 0.36 : 0.10),
                    radius: theme.isDark ? 10 : 8,
                    x: 0,
                    y: 2.5
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    theme.isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.085),
                    lineWidth: 1
                )
        )
    }

    // MARK: 3. Visual 7-Thumbnail Eye Style Selector

    private var styleThumbnailStrip: some View {
        HStack(spacing: 5) {
            ForEach(EyeStyle.allCases) { style in
                StyleThumbnailTile(
                    style: style,
                    thumbnail: styleThumbnails[style],
                    isSelected: config.style == style
                ) {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        selectStyle(style)
                    }
                }
            }
        }
    }

    // MARK: 4. Zero-Waste 3-Row Studio Control Card

    private var customizationCard: some View {
        VStack(spacing: 0) {
            // Rows 1–2: Snug 36pt Circular Swatches (8 Irises; 5 Brows aligned under Iris 0–4 + Intensity)
            VStack(spacing: 5) {
                // Row 1 — Iris (8 realistic glossy irises packed snugly across the card width)
                HStack(spacing: SwatchGridMetrics.labelGap) {
                    Text("Iris")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: SwatchGridMetrics.labelWidth, alignment: .leading)

                    IrisSwatchRowLayout {
                        ForEach(Self.curatedIrisPresets) { preset in
                            let isNative = preset.color.hex == nativeIrisHex(for: config.style)
                            IrisSwatchCircle(
                                color: preset.color,
                                name: preset.name,
                                isNativeDefault: isNative,
                                isSelected: isIrisPresetSelected(preset)
                            ) {
                                config.updateAdjustments(for: previewTheme) { adj in
                                    if preset.color.hex == nativeIrisHex(for: config.style)
                                        || adj.customIrisColor?.hex == preset.color.hex {
                                        adj.customIrisColor = nil
                                    } else {
                                        adj.customIrisColor = preset.color
                                    }
                                }
                                StudioColorPanelController.shared.syncIfActive(
                                    target: .iris,
                                    color: config.effectiveIrisColor(for: previewTheme)
                                )
                            }
                        }

                        IrisColorWheelButton(
                            customColor: isCustomIrisWheelActive ? activeAdjustments.customIrisColor : nil,
                            isSelected: isCustomIrisWheelActive,
                            tooltip: "Custom iris color"
                        ) {
                            StudioColorPanelController.shared.open(
                                target: .iris,
                                initialColor: activeEffectiveIrisColor
                            ) { picked in
                                config.updateAdjustments(for: previewTheme) { adj in
                                    if picked.hex == nativeIrisHex(for: config.style) {
                                        adj.customIrisColor = nil
                                    } else {
                                        adj.customIrisColor = picked
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                // Cowsay ASCII only — Minimalist typographic pupil selector directly below Iris
                if config.style == .cowsayEyesAscii {
                    asciiPupilRow
                        .padding(.vertical, 2)
                        .transition(.opacity)
                }

                // Row 2 — Brows (5 circles aligned pixel-for-pixel under Iris 0–4) + Intensity slider
                HStack(spacing: SwatchGridMetrics.labelGap) {
                    Text("Brows")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: SwatchGridMetrics.labelWidth, alignment: .leading)

                    BrowIntensityRowLayout {
                        if config.style == .cowsayEyesAscii {
                            let irisCol = activeEffectiveIrisColor
                            ColorSwatchCircle(
                                color: irisCol.swiftUIColor,
                                name: "Match Iris",
                                isNativeDefault: true,
                                isSelected: activeAdjustments.customBrowColor == nil,
                                gradientBase: irisCol,
                                symbolName: "link"
                            ) {
                                config.updateAdjustments(for: previewTheme) { $0.customBrowColor = nil }
                                StudioColorPanelController.shared.syncIfActive(
                                    target: .brows,
                                    color: config.effectiveIrisColor(for: previewTheme)
                                )
                            }
                        }

                        ForEach(displayedBrowPresets) { preset in
                            let isNative = config.style != .cowsayEyesAscii
                                && preset.color.hex == nativeBrowHex(for: config.style)
                            ColorSwatchCircle(
                                color: preset.color.swiftUIColor,
                                name: preset.name,
                                isNativeDefault: isNative,
                                isSelected: isBrowPresetSelected(preset)
                            ) {
                                config.updateAdjustments(for: previewTheme) { adj in
                                    if isNative || adj.customBrowColor?.hex == preset.color.hex {
                                        adj.customBrowColor = nil
                                    } else {
                                        adj.customBrowColor = preset.color
                                    }
                                }
                                StudioColorPanelController.shared.syncIfActive(
                                    target: .brows,
                                    color: config.effectiveBrowColor(for: previewTheme)
                                )
                            }
                        }

                        CircularColorWheelButton(
                            customColor: isCustomBrowWheelActive ? activeAdjustments.customBrowColor?.swiftUIColor : nil,
                            isSelected: isCustomBrowWheelActive,
                            tooltip: "Custom brow color"
                        ) {
                            StudioColorPanelController.shared.open(
                                target: .brows,
                                initialColor: activeEffectiveBrowColor
                            ) { picked in
                                config.updateAdjustments(for: previewTheme) { adj in
                                    if picked.hex == nativeBrowHex(for: config.style) {
                                        adj.customBrowColor = nil
                                    } else {
                                        adj.customBrowColor = picked
                                    }
                                }
                            }
                        }

                        Rectangle()
                            .fill(theme.hairline)
                            .frame(width: SwatchGridMetrics.hairlineWidth, height: 28)
                            .accessibilityHidden(true)

                        studioSliderColumn(
                            title: "Intensity",
                            value: browIntensityBinding,
                            range: EyeConfiguration.browIntensityRange,
                            isModified: abs(activeAdjustments.browIntensity - 1.0) > EyeConfiguration.defaultTolerance
                        ) {
                            config.updateAdjustments(for: previewTheme) { $0.browIntensity = 1.0 }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 7)

            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            // Row 3 — Size + Opacity + Blink aligned on one crisp horizontal row
            HStack(alignment: .center, spacing: 12) {
                studioSliderColumn(
                    title: "Size",
                    value: eyeScaleBinding,
                    range: EyeConfiguration.eyeScaleRange,
                    isModified: abs(activeAdjustments.eyeScale - 1.0) > EyeConfiguration.defaultTolerance
                ) {
                    config.updateAdjustments(for: previewTheme) { $0.eyeScale = 1.0 }
                }

                studioSliderColumn(
                    title: "Opacity",
                    value: eyeOpacityBinding,
                    range: EyeConfiguration.eyeOpacityRange,
                    isModified: abs(activeAdjustments.eyeOpacity - 1.0) > EyeConfiguration.defaultTolerance
                ) {
                    config.updateAdjustments(for: previewTheme) { $0.eyeOpacity = 1.0 }
                }

                blinkControlColumn
            }
            .padding(.top, 7)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(theme.cardFill)
                .shadow(color: theme.cardShadow, radius: theme.isDark ? 6 : 3, x: 0, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(theme.cardBorder, lineWidth: 1)
        )
    }

    private func studioSliderColumn(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        isModified: Bool,
        onDoubleTapReset: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isModified ? Color.primary : Color.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text(percentText(value.wrappedValue))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isModified ? Color.primary : theme.textTertiary)
                    .lineLimit(1)
            }
            .frame(height: 16)
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: onDoubleTapReset)

            StudioSlider(
                value: value,
                range: range,
                isModified: isModified,
                onDoubleTapReset: onDoubleTapReset
            )
        }
        .frame(maxWidth: .infinity)
    }

    private var blinkControlColumn: some View {
        let isModified = activeAdjustments.blinkMode != .normal
        return VStack(alignment: .leading, spacing: 1) {
            Text("Blink")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isModified ? Color.primary : Color.secondary)
                .lineLimit(1)
                .frame(height: 16)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    config.updateAdjustments(for: previewTheme) { $0.blinkMode = .normal }
                }

            BlinkModeSegmentedControl(selection: blinkModeBinding)
                .frame(height: 26)
        }
        .frame(width: 146, alignment: .leading)
    }

    private var asciiPupilRow: some View {
        let isModified = activeAdjustments.asciiPupil != .block
        return HStack(spacing: SwatchGridMetrics.labelGap) {
            Text("Pupil")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isModified ? Color.primary : Color.secondary)
                .lineLimit(1)
                .frame(width: SwatchGridMetrics.labelWidth, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    config.updateAdjustments(for: previewTheme) { $0.asciiPupil = .block }
                }

            AsciiPupilSegmentedControl(selection: asciiPupilBinding)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: 5. Pure Action-Only Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            if let errorMessage = activeErrorMessage {
                Text(errorMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.statusRed)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(errorMessage)
            } else if let applied = revertableAppliedConfig {
                FooterSecondaryButton(
                    title: "Revert changes",
                    tooltip: "Revert to your currently applied Ghostty setup"
                ) {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        config = applied
                    }
                    syncColorPanels(for: previewTheme)
                }
            } else if config.isCustomized {
                FooterSecondaryButton(
                    title: "Reset Style",
                    tooltip: "Reset preview adjustments to defaults (apply to update Ghostty)"
                ) {
                    triggerResetStyle()
                }
            }

            Spacer(minLength: 8)

            footerPrimaryAction
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .background(theme.footerFill)
    }

    @ViewBuilder
    private var footerPrimaryAction: some View {
        if !ghosttyManager.isConnected {
            PrimaryActionButton(
                title: "Connect Ghostty…",
                shortcutHint: nil,
                trailingSymbol: nil,
                style: .crimson
            ) {
                connectGhosttyFolder()
            }
        } else if hasUnappliedChanges {
            PrimaryActionButton(
                title: "Apply",
                shortcutHint: "⌘S",
                trailingSymbol: nil,
                style: .crimson
            ) {
                applyCurrentConfig()
            }
        } else if isGhosttyAvailable {
            PrimaryActionButton(
                title: "View in Ghostty",
                shortcutHint: nil,
                trailingSymbol: "arrow.up.right",
                style: .openGhostty
            ) {
                dismissPreviewToast()
                ghosttyManager.openGhostty()
            }
            .help("Press ⌘⇧, in Ghostty to reload, or open a new terminal")
        } else {
            AppliedStaticBadge()
        }
    }

    // MARK: Actions

    private func bindMenuCommands() {
        let state = NoFearCommandState.shared
        state.canReset = config.isCustomized
        state.applyAction = {
            applyCurrentConfig()
        }
        state.resetAction = {
            triggerResetStyle()
        }
        state.connectFolderAction = {
            connectGhosttyFolder()
        }
        state.removeFromGhosttyAction = {
            if canRemoveFromGhostty {
                showingRemoveConfirm = true
            }
        }
        state.previousStyleAction = {
            cycleStyle(by: -1)
        }
        state.nextStyleAction = {
            cycleStyle(by: 1)
        }
    }

    private func syncColorPanels(for theme: PreviewTheme) {
        StudioColorPanelController.shared.syncIfActive(
            target: .iris,
            color: config.effectiveIrisColor(for: theme)
        )
        StudioColorPanelController.shared.syncIfActive(
            target: .brows,
            color: config.effectiveBrowColor(for: theme)
        )
    }

    private func selectStyle(_ newStyle: EyeStyle) {
        guard newStyle != config.style else { return }
        config.style = newStyle

        let irisHex = nativeIrisHex(for: newStyle)
        let browHex = nativeBrowHex(for: newStyle)
        if config.dark.customIrisColor?.hex == irisHex {
            config.dark.customIrisColor = nil
        }
        if config.light.customIrisColor?.hex == irisHex {
            config.light.customIrisColor = nil
        }
        if config.dark.customBrowColor?.hex == browHex {
            config.dark.customBrowColor = nil
        }
        if config.light.customBrowColor?.hex == browHex {
            config.light.customBrowColor = nil
        }

        syncColorPanels(for: previewTheme)
    }

    private func cycleStyle(by delta: Int) {
        guard !showingRemoveConfirm, !showingResetConfirm else { return }
        if let keyWindow = NSApp.keyWindow, keyWindow is NSColorPanel {
            return
        }
        let styles = EyeStyle.allCases
        guard let currentIndex = styles.firstIndex(of: config.style) else { return }
        let nextIndex = (currentIndex + delta + styles.count) % styles.count
        withAnimation(.easeInOut(duration: 0.14)) {
            selectStyle(styles[nextIndex])
        }
    }

    private func connectGhosttyFolder() {
        if let detectedStyle = ghosttyManager.connectFolder() {
            selectStyle(detectedStyle)
        }
    }

    private func applyCurrentConfig() {
        guard ghosttyManager.isConnected else { return }
        do {
            try ghosttyManager.apply(config)
            showSmartReloadToastIfNeeded(wasRemoved: false)
        } catch {
            // `GhosttyConfigManager` publishes the localized error into `statusBanner`.
        }
    }

    private func performRemoveFromGhostty() {
        guard ghosttyManager.isConnected else { return }
        do {
            try ghosttyManager.setEnabled(false, currentConfig: config)
            showSmartReloadToastIfNeeded(wasRemoved: true)
        } catch {
            // `GhosttyConfigManager` publishes the localized error into `statusBanner`.
        }
    }

    @MainActor
    private func showSmartReloadToastIfNeeded(wasRemoved: Bool) {
        ghosttyManager.refreshGhosttyRunningState()
        guard ghosttyManager.isGhosttyRunning else { return }

        previewToastTask?.cancel()
        previewToastWasRemoved = wasRemoved
        let message = wasRemoved
            ? "Removed · ⌘⇧, in Ghostty to reload"
            : "Applied · ⌘⇧, in Ghostty to reload"

        withAnimation(.easeOut(duration: 0.18)) {
            previewToastText = message
        }

        previewToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.22)) {
                previewToastText = nil
            }
            previewToastTask = nil
        }
    }

    @MainActor
    private func dismissPreviewToast() {
        previewToastTask?.cancel()
        previewToastTask = nil
        guard previewToastText != nil else { return }
        withAnimation(.easeOut(duration: 0.14)) {
            previewToastText = nil
        }
    }

    private func percentText(_ value: Double) -> String {
        "\(Int((value * 100.0).rounded()))%"
    }
}

// MARK: - Window Chrome Configurator

private struct WindowChromeConfigurator: NSViewRepresentable {
    let backgroundColor: NSColor

    final class AnchorView: NSView {
        var desiredBackgroundColor: NSColor = .windowBackgroundColor

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configure(window: window)
        }

        func configure(window: NSWindow?) {
            guard let window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = false
            window.backgroundColor = desiredBackgroundColor
            window.isOpaque = true
            window.tabbingMode = .disallowed
            window.titlebarSeparatorStyle = .none
        }
    }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.desiredBackgroundColor = backgroundColor
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        nsView.desiredBackgroundColor = backgroundColor
        nsView.configure(window: nsView.window)
    }
}

private struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragView {
        DragView()
    }

    func updateNSView(_ nsView: DragView, context: Context) {}
}

// MARK: - Swatch Shared Metrics & Aligned Row Layouts

private enum SwatchMetrics {
    static let diameter: CGFloat = 36
    static let ringGap: CGFloat = 1.5
    static let ringWidth: CGFloat = 2
    static var outerSize: CGFloat { diameter + (ringGap + ringWidth) * 2 }
}

private enum SwatchGridMetrics {
    static let labelWidth: CGFloat = 44
    static let labelGap: CGFloat = 8
    static let columnCount: Int = 8
    static let browCount: Int = 5
    static let hairlineLeadingGap: CGFloat = 5.5
    static let hairlineWidth: CGFloat = 1
    static let hairlineTrailingGap: CGFloat = 7.5

    static func columnGap(forAreaWidth width: CGFloat) -> CGFloat {
        let totalSwatches = CGFloat(columnCount) * SwatchMetrics.outerSize
        return max(2, (width - totalSwatches) / CGFloat(columnCount - 1))
    }

    static func columnOriginX(index: Int, areaWidth: CGFloat) -> CGFloat {
        CGFloat(index) * (SwatchMetrics.outerSize + columnGap(forAreaWidth: areaWidth))
    }
}

private struct IrisSwatchRowLayout: Layout {
    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let minWidth = CGFloat(SwatchGridMetrics.columnCount) * SwatchMetrics.outerSize
            + CGFloat(SwatchGridMetrics.columnCount - 1) * 2
        let width = max(proposal.width ?? minWidth, minWidth)
        return CGSize(width: width, height: SwatchMetrics.outerSize)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let itemProposal = ProposedViewSize(
            width: SwatchMetrics.outerSize,
            height: SwatchMetrics.outerSize
        )
        for (index, subview) in subviews.enumerated() {
            let x = bounds.minX + SwatchGridMetrics.columnOriginX(
                index: index,
                areaWidth: bounds.width
            )
            subview.place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: itemProposal
            )
        }
    }
}

private struct BrowIntensityRowLayout: Layout {
    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let minWidth = CGFloat(SwatchGridMetrics.columnCount) * SwatchMetrics.outerSize
            + CGFloat(SwatchGridMetrics.columnCount - 1) * 2
        let width = max(proposal.width ?? minWidth, minWidth)
        let lastBrowRightEdge = SwatchGridMetrics.columnOriginX(
            index: SwatchGridMetrics.browCount - 1,
            areaWidth: width
        ) + SwatchMetrics.outerSize
        let intensityX = lastBrowRightEdge
            + SwatchGridMetrics.hairlineLeadingGap
            + SwatchGridMetrics.hairlineWidth
            + SwatchGridMetrics.hairlineTrailingGap
        let intensityWidth = max(60, width - intensityX)
        let trailingHeight = subviews.last?.sizeThatFits(
            ProposedViewSize(width: intensityWidth, height: nil)
        ).height ?? SwatchMetrics.outerSize
        return CGSize(width: width, height: max(SwatchMetrics.outerSize, trailingHeight))
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let swatchCount = min(SwatchGridMetrics.browCount, subviews.count)
        let itemProposal = ProposedViewSize(
            width: SwatchMetrics.outerSize,
            height: SwatchMetrics.outerSize
        )

        for index in 0..<swatchCount {
            let x = bounds.minX + SwatchGridMetrics.columnOriginX(
                index: index,
                areaWidth: bounds.width
            )
            subviews[index].place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: itemProposal
            )
        }

        let lastBrowRightEdge = SwatchGridMetrics.columnOriginX(
            index: max(0, swatchCount - 1),
            areaWidth: bounds.width
        ) + SwatchMetrics.outerSize

        if subviews.count >= swatchCount + 2 {
            let hairlineX = bounds.minX + lastBrowRightEdge + SwatchGridMetrics.hairlineLeadingGap
            subviews[swatchCount].place(
                at: CGPoint(x: hairlineX, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(
                    width: SwatchGridMetrics.hairlineWidth,
                    height: 28
                )
            )

            let intensityX = hairlineX + SwatchGridMetrics.hairlineWidth + SwatchGridMetrics.hairlineTrailingGap
            let intensityWidth = max(60, bounds.maxX - intensityX)
            subviews[swatchCount + 1].place(
                at: CGPoint(x: intensityX, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(
                    width: intensityWidth,
                    height: bounds.height
                )
            )
        } else if subviews.count == swatchCount + 1 {
            let intensityX = bounds.minX + lastBrowRightEdge + 14
            let intensityWidth = max(60, bounds.maxX - intensityX)
            subviews[swatchCount].place(
                at: CGPoint(x: intensityX, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(
                    width: intensityWidth,
                    height: bounds.height
                )
            )
        }
    }
}

// MARK: - Handcrafted Studio Controls (Increase-Contrast Safe)

private struct StudioSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let isModified: Bool
    var onDoubleTapReset: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    @State private var isDragging = false

    private var theme: NoFearTheme { NoFearTheme(colorScheme: colorScheme) }

    private var normalizedValue: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0.0), 1.0)
    }

    var body: some View {
        GeometryReader { geo in
            let thumbDiameter: CGFloat = 22
            let trackHeight: CGFloat = 7
            let usableWidth = max(geo.size.width - thumbDiameter, 1)
            let thumbCenterX = (thumbDiameter * 0.5) + CGFloat(normalizedValue) * usableWidth
            let fillWidth = max(trackHeight, thumbCenterX)

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(theme.sliderTrack)
                    .frame(height: trackHeight)

                Capsule(style: .continuous)
                    .fill(isModified ? theme.crimson : theme.sliderDefaultFill)
                    .frame(width: fillWidth, height: trackHeight)

                Circle()
                    .fill(Color.white)
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                Color.black.opacity(theme.isDark ? 0.28 : 0.14),
                                lineWidth: 0.75
                            )
                    )
                    .shadow(
                        color: Color.black.opacity(theme.isDark ? 0.48 : 0.22),
                        radius: isDragging ? 4 : 2.5,
                        x: 0,
                        y: 1.5
                    )
                    .scaleEffect(isDragging ? 1.07 : (isHovering ? 1.04 : 1.0))
                    .position(x: thumbCenterX, y: geo.size.height * 0.5)
                    .animation(.easeOut(duration: 0.12), value: isHovering)
                    .animation(.easeOut(duration: 0.10), value: isDragging)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { drag in
                        isDragging = true
                        let rawX = drag.location.x - (thumbDiameter * 0.5)
                        let fraction = min(max(Double(rawX / usableWidth), 0.0), 1.0)
                        let next = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
                        value = (next * 100.0).rounded() / 100.0
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    onDoubleTapReset?()
                }
            )
            .onHover { isHovering = $0 }
        }
        .frame(height: 26)
        .accessibilityElement()
        .accessibilityValue("\(Int((value * 100.0).rounded()))%")
        .accessibilityAdjustableAction { direction in
            let step = 0.05
            switch direction {
            case .increment:
                value = min(range.upperBound, value + step)
            case .decrement:
                value = max(range.lowerBound, value - step)
            @unknown default:
                break
            }
        }
    }
}

private struct BlinkModeSegmentedControl: View {
    @Binding var selection: BlinkMode

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredMode: BlinkMode?

    private var theme: NoFearTheme { NoFearTheme(colorScheme: colorScheme) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(BlinkMode.allCases) { mode in
                let isSelected = (selection == mode)
                let isHovered = (hoveredMode == mode)
                Button {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        selection = mode
                    }
                } label: {
                    Text(mode.displayName)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Color.primary : (isHovered ? Color.primary.opacity(0.85) : Color.secondary))
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(segmentFill(isSelected: isSelected, isHovered: isHovered))
                                .shadow(
                                    color: isSelected ? theme.cardShadow : .clear,
                                    radius: isSelected ? 1.5 : 0,
                                    x: 0,
                                    y: 0.75
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .strokeBorder(
                                    isSelected
                                        ? theme.crimson.opacity(theme.isDark ? 0.85 : 0.72)
                                        : Color.clear,
                                    lineWidth: 1
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredMode = hovering ? mode : (hoveredMode == mode ? nil : hoveredMode)
                }
                .help(mode.tooltip)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .fill(theme.isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .strokeBorder(theme.hairline, lineWidth: 0.75)
        )
    }

    private func segmentFill(isSelected: Bool, isHovered: Bool) -> Color {
        if isSelected {
            return theme.controlFill
        }
        if isHovered {
            return theme.isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
        }
        return Color.clear
    }
}

private struct CircularColorWheelButton: View {
    let customColor: Color?
    let isSelected: Bool
    let tooltip: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var isDark: Bool { colorScheme == .dark }

    private static let spectrumGradient = AngularGradient(
        gradient: Gradient(colors: [
            Color(rgbHex: 0xEF4444),
            Color(rgbHex: 0xF59E0B),
            Color(rgbHex: 0xEAB308),
            Color(rgbHex: 0x22C55E),
            Color(rgbHex: 0x06B6D4),
            Color(rgbHex: 0x3B82F6),
            Color(rgbHex: 0x8B5CF6),
            Color(rgbHex: 0xEC4899),
            Color(rgbHex: 0xEF4444)
        ]),
        center: .center
    )

    var body: some View {
        Button(action: action) {
            ZStack {
                if let customColor, isSelected {
                    Circle()
                        .fill(Self.spectrumGradient)
                        .frame(width: SwatchMetrics.diameter, height: SwatchMetrics.diameter)

                    Circle()
                        .fill(customColor)
                        .frame(width: SwatchMetrics.diameter * 0.75, height: SwatchMetrics.diameter * 0.75)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(0.80), lineWidth: 1)
                        )
                } else {
                    Circle()
                        .fill(Self.spectrumGradient)
                        .frame(width: SwatchMetrics.diameter, height: SwatchMetrics.diameter)
                        .overlay(
                            RadialGradient(
                                colors: [Color.white.opacity(0.68), Color.white.opacity(0.0)],
                                center: .center,
                                startRadius: 0,
                                endRadius: SwatchMetrics.diameter * 0.42
                            )
                            .clipShape(Circle())
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(isDark ? 0.24 : 0.15), lineWidth: 0.85)
                        )
                }
            }
            .frame(width: SwatchMetrics.outerSize, height: SwatchMetrics.outerSize)
            .overlay(
                Circle()
                    .strokeBorder(
                        isSelected
                            ? Color.primary
                            : (isHovering ? Color.secondary.opacity(0.75) : Color.clear),
                        lineWidth: SwatchMetrics.ringWidth
                    )
            )
            .contentShape(Circle())
            .scaleEffect(isHovering ? 1.05 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(tooltip)
    }
}

// MARK: - Preview Floating Micro-Control Pill

private struct DiagonalSlashShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.17, y: rect.minY + rect.height * 0.17))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.83, y: rect.minY + rect.height * 0.83))
        return path
    }
}

/// Pure even-odd vector cutout mask (no blendMode artifacts in any renderer) that carves a crisp
/// diagonal channel through the SF Symbol `link` glyph behind the slash.
private struct SlashCutoutMaskShape: Shape {
    var gapWidth: CGFloat = 3.2

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect.insetBy(dx: -2, dy: -2))

        let start = CGPoint(x: rect.minX + rect.width * 0.10, y: rect.minY + rect.height * 0.10)
        let end = CGPoint(x: rect.minX + rect.width * 0.90, y: rect.minY + rect.height * 0.90)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let len = max(hypot(dx, dy), 0.001)
        let nx = (-dy / len) * (gapWidth * 0.5)
        let ny = (dx / len) * (gapWidth * 0.5)

        var cutout = Path()
        cutout.move(to: CGPoint(x: start.x + nx, y: start.y + ny))
        cutout.addLine(to: CGPoint(x: end.x + nx, y: end.y + ny))
        cutout.addLine(to: CGPoint(x: end.x - nx, y: end.y - ny))
        cutout.addLine(to: CGPoint(x: start.x - nx, y: start.y - ny))
        cutout.closeSubpath()

        path.addPath(cutout)
        return path
    }
}

private struct BrokenLinkIcon: View {
    var body: some View {
        ZStack {
            Image(systemName: "link")
                .font(.system(size: 11, weight: .medium))
                .mask {
                    SlashCutoutMaskShape(gapWidth: 3.1)
                        .fill(style: FillStyle(eoFill: true))
                }

            DiagonalSlashShape()
                .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
        }
        .frame(width: 14, height: 14)
    }
}

private struct PreviewPillPalette {
    let isDarkCanvas: Bool

    init(previewTheme: PreviewTheme) {
        self.isDarkCanvas = (previewTheme == .dark)
    }

    var pillBackground: Color {
        isDarkCanvas ? Color(rgbHex: 0x0C0F14, opacity: 0.62) : Color.white.opacity(0.84)
    }

    var pillBorder: Color {
        isDarkCanvas ? Color.white.opacity(0.11) : Color.black.opacity(0.09)
    }

    var pillShadow: Color {
        Color.black.opacity(isDarkCanvas ? 0.24 : 0.06)
    }

    var activeSlotFill: Color {
        isDarkCanvas ? Color.white.opacity(0.18) : Color(rgbHex: 0x1D222B)
    }

    var inactiveHoverFill: Color {
        isDarkCanvas ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
    }

    var inactiveIconColor: Color {
        isDarkCanvas ? Color.white.opacity(0.56) : Color(rgbHex: 0x525A66)
    }

    var dividerColor: Color {
        isDarkCanvas ? Color.white.opacity(0.14) : Color.black.opacity(0.11)
    }
}

private struct PreviewMicroPill<Content: View>: View {
    let palette: PreviewPillPalette
    var horizontalPadding: CGFloat = 3
    var verticalPadding: CGFloat = 3
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(
                Capsule(style: .circular)
                    .fill(palette.pillBackground)
                    .shadow(
                        color: palette.pillShadow,
                        radius: 4,
                        x: 0,
                        y: 1
                    )
            )
            .overlay(
                Capsule(style: .circular)
                    .strokeBorder(palette.pillBorder, lineWidth: 0.75)
            )
    }
}

private struct PreviewReloadToast: View {
    let text: String
    let wasRemoved: Bool
    let previewTheme: PreviewTheme

    private var palette: PreviewPillPalette {
        PreviewPillPalette(previewTheme: previewTheme)
    }

    private var dotColor: Color {
        wasRemoved ? palette.inactiveIconColor : Color(rgbHex: 0x3FB950)
    }

    private var textColor: Color {
        palette.isDarkCanvas ? Color.white.opacity(0.90) : Color(rgbHex: 0x1D222B)
    }

    var body: some View {
        PreviewMicroPill(palette: palette, horizontalPadding: 10, verticalPadding: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)

                Text(text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }
}

private struct PreviewTerminalTextPill: View {
    @Binding var showTerminalText: Bool
    let previewTheme: PreviewTheme

    @State private var isHoveringTerminal = false

    private var palette: PreviewPillPalette {
        PreviewPillPalette(previewTheme: previewTheme)
    }

    var body: some View {
        PreviewMicroPill(palette: palette) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    showTerminalText.toggle()
                }
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(showTerminalText ? Color.white : palette.inactiveIconColor)
                    .frame(width: 26, height: 22)
                    .background(
                        Capsule(style: .circular)
                            .fill(
                                showTerminalText
                                    ? palette.activeSlotFill
                                    : (isHoveringTerminal ? palette.inactiveHoverFill : Color.clear)
                            )
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { isHoveringTerminal = $0 }
            .help("Toggle sample terminal text")
            .accessibilityLabel("Sample terminal text")
            .accessibilityValue(showTerminalText ? "Shown" : "Hidden")
        }
    }
}

private struct PreviewOverlayControls: View {
    @Binding var previewTheme: PreviewTheme
    let separateThemes: Bool
    let darkIsCustomized: Bool
    let lightIsCustomized: Bool
    let onToggleSeparateThemes: () -> Void

    @State private var isHoveringDark = false
    @State private var isHoveringLight = false
    @State private var isHoveringLink = false

    private var palette: PreviewPillPalette {
        PreviewPillPalette(previewTheme: previewTheme)
    }

    private var isDarkCanvas: Bool { palette.isDarkCanvas }

    private var splitActiveFill: Color {
        if isDarkCanvas {
            return Color(rgbHex: 0xD62E2E, opacity: isHoveringLink ? 0.42 : 0.32)
        } else {
            return Color(rgbHex: 0xC92525, opacity: isHoveringLink ? 0.20 : 0.13)
        }
    }

    private var splitActiveBorder: Color {
        isDarkCanvas
            ? Color(rgbHex: 0xF26868, opacity: 0.56)
            : Color(rgbHex: 0xC92525, opacity: 0.36)
    }

    private var splitActiveIconColor: Color {
        isDarkCanvas ? Color(rgbHex: 0xFFE2E2) : Color(rgbHex: 0xB81E1E)
    }

    private func indicatorDotColor(isSelected: Bool) -> Color {
        if isDarkCanvas || isSelected {
            return Color(rgbHex: 0xFF5A5A)
        } else {
            return Color(rgbHex: 0xC92525)
        }
    }

    var body: some View {
        PreviewMicroPill(palette: palette) {
            HStack(spacing: 2) {
                themeIconButton(
                    target: .dark,
                    symbol: "moon.fill",
                    hasCustomDot: separateThemes && darkIsCustomized,
                    isHovering: $isHoveringDark
                )

                themeIconButton(
                    target: .light,
                    symbol: "sun.max.fill",
                    hasCustomDot: separateThemes && lightIsCustomized,
                    isHovering: $isHoveringLight
                )

                Rectangle()
                    .fill(palette.dividerColor)
                    .frame(width: 1, height: 11)
                    .padding(.horizontal, 2)

                Button(action: onToggleSeparateThemes) {
                    Group {
                        if separateThemes {
                            BrokenLinkIcon()
                                .foregroundStyle(splitActiveIconColor)
                        } else {
                            Image(systemName: "link")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(
                                    isHoveringLink
                                        ? (isDarkCanvas ? Color.white.opacity(0.84) : Color(rgbHex: 0x1D222B))
                                        : palette.inactiveIconColor
                                )
                        }
                    }
                    .frame(width: 26, height: 22)
                    .background(
                        Capsule(style: .circular)
                            .fill(
                                separateThemes
                                    ? splitActiveFill
                                    : (isHoveringLink ? palette.inactiveHoverFill : Color.clear)
                            )
                    )
                    .overlay(
                        Capsule(style: .circular)
                            .strokeBorder(separateThemes ? splitActiveBorder : Color.clear, lineWidth: 0.75)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { isHoveringLink = $0 }
                .help(
                    separateThemes
                        ? "Editing Dark & Light separately — click to re-link"
                        : "Dark & Light linked — click to edit separately"
                )
                .accessibilityLabel("Separate Dark and Light presets")
                .accessibilityValue(separateThemes ? "Separate" : "Linked")
            }
        }
    }

    private func themeIconButton(
        target: PreviewTheme,
        symbol: String,
        hasCustomDot: Bool,
        isHovering: Binding<Bool>
    ) -> some View {
        let isSelected = previewTheme == target
        return Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                previewTheme = target
            }
        } label: {
            ZStack {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white : palette.inactiveIconColor)
                    .offset(y: hasCustomDot ? -2.0 : 0)

                if hasCustomDot {
                    Circle()
                        .fill(indicatorDotColor(isSelected: isSelected))
                        .frame(width: 3.5, height: 3.5)
                        .offset(y: 7.5)
                }
            }
            .frame(width: 24, height: 22)
            .background(
                Capsule(style: .circular)
                    .fill(
                        isSelected
                            ? palette.activeSlotFill
                            : (isHovering.wrappedValue ? palette.inactiveHoverFill : Color.clear)
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering.wrappedValue = $0 }
        .help(target == .dark ? "Preview on dark terminal" : "Preview on light terminal")
    }
}

// MARK: - Visual Eye Thumbnail Tile

private struct StyleThumbnailTile: View {
    let style: EyeStyle
    let thumbnail: NSImage?
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var theme: NoFearTheme { NoFearTheme(colorScheme: colorScheme) }

    /// Brushed-silver (`#E4E8F0`) for illustrated styles and dark terminal (`#161B22`) for CRT ASCII
    /// so all 8 eye silhouettes stay crisp regardless of Dark or Light mode.
    private var tileCanvasColor: Color {
        style == .cowsayEyesAscii ? Color(rgbHex: 0x161B22) : Color(rgbHex: 0xE4E8F0)
    }

    private var unselectedBorderColor: Color {
        if theme.isDark {
            return Color.white.opacity(isHovering ? 0.32 : 0.14)
        } else {
            return Color.black.opacity(isHovering ? 0.24 : 0.13)
        }
    }

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(tileCanvasColor)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .overlay {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isSelected ? theme.crimsonAccent : unselectedBorderColor,
                            lineWidth: isSelected ? 2 : 1
                        )
                )
                .shadow(
                    color: isSelected
                        ? theme.crimsonAccent.opacity(theme.isDark ? 0.46 : 0.30)
                        : Color.black.opacity(theme.isDark ? (isHovering ? 0.34 : 0.20) : (isHovering ? 0.12 : 0.06)),
                    radius: isSelected ? 4.5 : (isHovering ? 3 : 1.5),
                    x: 0,
                    y: isSelected ? 1.5 : 1
                )
                .shadow(
                    color: isSelected
                        ? Color.black.opacity(theme.isDark ? 0.30 : 0.08)
                        : Color.clear,
                    radius: 2,
                    x: 0,
                    y: 1
                )
                .scaleEffect(isHovering && !isSelected ? 1.03 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovering)
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .zIndex(isSelected ? 2 : (isHovering ? 1 : 0))
        .onHover { isHovering = $0 }
        .help(style.displayName)
        .accessibilityLabel(style.displayName)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Realistic Glossy NoFear Iris Artwork

struct RealisticIrisGraphic: View {
    enum Style: Equatable {
        case solid(RGBColor)
        case prismatic
    }

    let style: Style
    var diameter: CGFloat = SwatchMetrics.diameter
    var includeOuterEdgeStroke: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    private struct IrisPalette {
        let limbalDeep: Color
        let limbal: Color
        let dark: Color
        let darkMid: Color
        let mid: Color
        let brightMid: Color
        let glow: Color
        let fiberLight: Color
        let fiberDark: Color

        init(base: RGBColor) {
            let r = min(max(base.r, 0.0), 1.0)
            let g = min(max(base.g, 0.0), 1.0)
            let b = min(max(base.b, 0.0), 1.0)

            func clamp(_ v: Double, _ lo: Double = 0.0, _ hi: Double = 1.0) -> Double {
                min(max(v, lo), hi)
            }
            func mix(_ a: Double, _ b: Double, _ t: Double) -> Double {
                a + (b - a) * t
            }
            func srgb(_ cr: Double, _ cg: Double, _ cb: Double) -> Color {
                Color(.sRGB, red: clamp(cr), green: clamp(cg), blue: clamp(cb), opacity: 1.0)
            }

            let sr = max(r, 1e-4)
            let sg = max(g, 1e-4)
            let sb = max(b, 1e-4)

            // Matches NoFearShaders.metal perceptual 3-stop iris depth & favicon.svg color curve.
            let limbalDeepR = clamp(r * 0.11 + 0.010, 0.0, 0.22)
            let limbalDeepG = clamp(g * 0.11 + 0.010, 0.0, 0.22)
            let limbalDeepB = clamp(b * 0.11 + 0.014, 0.0, 0.24)

            let limbalR = clamp(r * 0.20 + 0.014, 0.0, 0.34)
            let limbalG = clamp(g * 0.20 + 0.014, 0.0, 0.34)
            let limbalB = clamp(b * 0.20 + 0.018, 0.0, 0.36)

            let darkR = clamp(mix(r * r * 0.42, r * 0.54, 0.55) + 0.018, 0.0, 0.68)
            let darkG = clamp(mix(g * g * 0.42, g * 0.54, 0.55) + 0.018, 0.0, 0.68)
            let darkB = clamp(mix(b * b * 0.42, b * 0.54, 0.55) + 0.020, 0.0, 0.70)

            let midR = clamp(r * 0.88 + 0.018, 0.0, 0.96)
            let midG = clamp(g * 0.88 + 0.018, 0.0, 0.96)
            let midB = clamp(b * 0.88 + 0.018, 0.0, 0.96)

            let glowR = clamp(pow(sr, 0.86) * 1.18 + r * 0.06 + 0.018, 0.0, 1.0)
            let glowG = clamp(pow(sg, 0.86) * 1.18 + g * 0.06 + 0.018, 0.0, 1.0)
            let glowB = clamp(pow(sb, 0.86) * 1.18 + b * 0.06 + 0.018, 0.0, 1.0)

            self.limbalDeep = srgb(limbalDeepR, limbalDeepG, limbalDeepB)
            self.limbal = srgb(limbalR, limbalG, limbalB)
            self.dark = srgb(darkR, darkG, darkB)
            self.darkMid = srgb(mix(darkR, midR, 0.44), mix(darkG, midG, 0.44), mix(darkB, midB, 0.44))
            self.mid = srgb(midR, midG, midB)
            self.brightMid = srgb(mix(midR, glowR, 0.56), mix(midG, glowG, 0.56), mix(midB, glowB, 0.56))
            self.glow = srgb(glowR, glowG, glowB)
            self.fiberLight = srgb(mix(glowR, 1.0, 0.24), mix(glowG, 1.0, 0.24), mix(glowB, 1.0, 0.24))
            self.fiberDark = srgb(limbalR, limbalG, limbalB)
        }
    }

    static var prismaticGradient: AngularGradient {
        AngularGradient(
            gradient: Gradient(colors: [
                Color(rgbHex: 0xDF2935),
                Color(rgbHex: 0xF58A1F),
                Color(rgbHex: 0xE5C119),
                Color(rgbHex: 0x22B85E),
                Color(rgbHex: 0x0FA7C7),
                Color(rgbHex: 0x2E6CE6),
                Color(rgbHex: 0x8A3FFC),
                Color(rgbHex: 0xE63E97),
                Color(rgbHex: 0xDF2935)
            ]),
            center: .center,
            angle: .degrees(-35)
        )
    }

    var body: some View {
        let r = diameter * 0.5
        let pupilDiameter = diameter * 0.39

        ZStack {
            // 1. Dimensional Iris Body + Radial Fibers
            switch style {
            case .solid(let color):
                solidIrisBody(palette: IrisPalette(base: color))

            case .prismatic:
                prismaticIrisBody
            }

            // 2. Peripupillary Recessed Depth Shadow (matches favicon.svg #p)
            Circle()
                .fill(
                    RadialGradient(
                        gradient: Gradient(stops: [
                            .init(color: Color.black.opacity(0.42), location: 0.35),
                            .init(color: Color.black.opacity(0.14), location: 0.50),
                            .init(color: Color.clear, location: 0.64)
                        ]),
                        center: .center,
                        startRadius: 0,
                        endRadius: r
                    )
                )

            // 3. Outer Dark Limbal Ring (matches favicon.svg #l + NoFearShaders.metal limbal)
            limbalOverlay(radius: r)

            // 4. Deep Jet-Black Centered Pupil (~39% diameter with soft edge blend)
            Circle()
                .fill(
                    RadialGradient(
                        gradient: Gradient(stops: [
                            .init(color: Color(rgbHex: 0x030305), location: 0.0),
                            .init(color: Color(rgbHex: 0x09070B), location: 0.84),
                            .init(color: Color(rgbHex: 0x09070B).opacity(0.75), location: 1.0)
                        ]),
                        center: UnitPoint(x: 0.46, y: 0.46),
                        startRadius: 0,
                        endRadius: pupilDiameter * 0.5
                    )
                )
                .frame(width: pupilDiameter, height: pupilDiameter)

            // 5. Ultra-Subtle Convex Corneal Dome Gloss Sheen (upper-left arc)
            Circle()
                .fill(
                    LinearGradient(
                        gradient: Gradient(stops: [
                            .init(color: Color.white.opacity(0.24), location: 0.0),
                            .init(color: Color.white.opacity(0.06), location: 0.26),
                            .init(color: Color.clear, location: 0.48)
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .padding(diameter * 0.045)

            // 6. Signature Glossy Specular Catchlights (upper-left primary + tiny lower-right glint)
            Ellipse()
                .fill(Color(rgbHex: 0xFDFBFB).opacity(0.96))
                .frame(width: diameter * 0.155, height: diameter * 0.205)
                .rotationEffect(.degrees(32))
                .offset(x: -diameter * 0.155, y: -diameter * 0.160)

            Circle()
                .fill(Color.white.opacity(0.54))
                .frame(width: diameter * 0.080, height: diameter * 0.080)
                .offset(x: diameter * 0.165, y: diameter * 0.165)
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay {
            if includeOuterEdgeStroke {
                Circle()
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.32),
                        lineWidth: isDark ? 0.75 : 0.85
                    )
            }
        }
        .allowsHitTesting(false)
    }

    private func solidIrisBody(palette: IrisPalette) -> some View {
        ZStack {
            // 3-stop dimensional iris body: deep upper arch -> vibrant mid -> luminous lower crescent
            Circle()
                .fill(
                    LinearGradient(
                        gradient: Gradient(stops: [
                            .init(color: palette.dark, location: 0.00),
                            .init(color: palette.darkMid, location: 0.24),
                            .init(color: palette.mid, location: 0.52),
                            .init(color: palette.brightMid, location: 0.78),
                            .init(color: palette.glow, location: 1.00)
                        ]),
                        startPoint: UnitPoint(x: 0.42, y: 0.0),
                        endPoint: UnitPoint(x: 0.58, y: 1.0)
                    )
                )

            // Luminous lower-inner caustic crescent glow (opposite upper-left catchlight)
            Circle()
                .fill(
                    RadialGradient(
                        gradient: Gradient(stops: [
                            .init(color: palette.glow.opacity(0.90), location: 0.00),
                            .init(color: palette.brightMid.opacity(0.54), location: 0.44),
                            .init(color: palette.mid.opacity(0.12), location: 0.78),
                            .init(color: Color.clear, location: 1.00)
                        ]),
                        center: UnitPoint(x: 0.55, y: 0.78),
                        startRadius: 0,
                        endRadius: diameter * 0.48
                    )
                )

            irisFibersCanvas(lightColor: palette.fiberLight, darkColor: palette.fiberDark)
        }
    }

    private var prismaticIrisBody: some View {
        ZStack {
            Circle()
                .fill(Self.prismaticGradient)

            // 3D upper shadow + lower internal luminance so the prismatic iris shares the exact eye depth.
            Circle()
                .fill(
                    LinearGradient(
                        gradient: Gradient(stops: [
                            .init(color: Color.black.opacity(0.44), location: 0.00),
                            .init(color: Color.black.opacity(0.16), location: 0.28),
                            .init(color: Color.clear, location: 0.58),
                            .init(color: Color.white.opacity(0.16), location: 1.00)
                        ]),
                        startPoint: UnitPoint(x: 0.42, y: 0.0),
                        endPoint: UnitPoint(x: 0.58, y: 1.0)
                    )
                )

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.24), Color.clear],
                        center: UnitPoint(x: 0.55, y: 0.78),
                        startRadius: 0,
                        endRadius: diameter * 0.44
                    )
                )

            irisFibersCanvas(lightColor: .white, darkColor: Color(rgbHex: 0x0A0B10))
        }
    }

    private func limbalOverlay(radius: CGFloat) -> some View {
        let outerLimbal: Color
        let midLimbal: Color
        switch style {
        case .solid(let color):
            let palette = IrisPalette(base: color)
            midLimbal = palette.limbal
            outerLimbal = palette.limbalDeep
        case .prismatic:
            midLimbal = Color(rgbHex: 0x14161D)
            outerLimbal = Color(rgbHex: 0x090A0E)
        }

        return Circle()
            .fill(
                RadialGradient(
                    gradient: Gradient(stops: [
                        .init(color: Color.clear, location: 0.00),
                        .init(color: Color.clear, location: 0.75),
                        .init(color: midLimbal.opacity(0.60), location: 0.87),
                        .init(color: outerLimbal.opacity(0.94), location: 0.95),
                        .init(color: outerLimbal, location: 1.00)
                    ]),
                    center: .center,
                    startRadius: 0,
                    endRadius: radius
                )
            )
    }

    private func irisFibersCanvas(lightColor: Color, darkColor: Color) -> some View {
        let d = diameter
        return Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = min(size.width, size.height) * 0.5
            let fiberCount = 28
            let baseStroke = max(0.55, d * 0.023)

            for i in 0..<fiberCount {
                let di = Double(i)
                let baseAngle = (di / Double(fiberCount)) * (.pi * 2.0)
                let jitter = 0.045 * sin(di * 2.3 + 0.7) + 0.020 * cos(di * 5.1)
                let angle = baseAngle + jitter
                let cosA = cos(angle)
                let sinA = sin(angle)

                // Canvas +y points down, so sinA > 0 tracks the luminous lower iris arc.
                let lowerLit = min(max((sinA + 0.35) / 1.35, 0.0), 1.0)
                let isBright = (i % 2 == 0)

                let innerFactor: CGFloat = isBright ? 0.37 : 0.40
                let outerFactor: CGFloat = (isBright ? 0.87 : 0.84) + CGFloat(0.03 * sin(di * 3.7))

                let start = CGPoint(
                    x: center.x + CGFloat(cosA) * radius * innerFactor,
                    y: center.y + CGFloat(sinA) * radius * innerFactor
                )
                let end = CGPoint(
                    x: center.x + CGFloat(cosA) * radius * outerFactor,
                    y: center.y + CGFloat(sinA) * radius * outerFactor
                )

                var path = Path()
                path.move(to: start)
                path.addLine(to: end)

                if isBright {
                    let opacity = 0.11 + 0.10 * lowerLit
                    context.stroke(
                        path,
                        with: .color(lightColor.opacity(opacity)),
                        style: StrokeStyle(lineWidth: baseStroke * 1.05, lineCap: .round)
                    )
                } else {
                    let opacity = 0.13 + 0.06 * (1.0 - lowerLit)
                    context.stroke(
                        path,
                        with: .color(darkColor.opacity(opacity)),
                        style: StrokeStyle(lineWidth: baseStroke * 0.88, lineCap: .round)
                    )
                }
            }
        }
    }
}

private struct IrisSwatchCircle: View {
    let color: RGBColor
    let name: String
    let isNativeDefault: Bool
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    private var tooltipText: String {
        isNativeDefault ? "\(name) (Default)" : name
    }

    var body: some View {
        Button(action: action) {
            RealisticIrisGraphic(style: .solid(color))
                .frame(width: SwatchMetrics.outerSize, height: SwatchMetrics.outerSize)
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSelected
                                ? Color.primary
                                : (isHovering ? Color.secondary.opacity(0.75) : Color.clear),
                            lineWidth: SwatchMetrics.ringWidth
                        )
                )
                .contentShape(Circle())
                .scaleEffect(isHovering ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(tooltipText)
        .accessibilityLabel(isNativeDefault ? "\(name) iris (Default)" : "\(name) iris")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct IrisColorWheelButton: View {
    let customColor: RGBColor?
    let isSelected: Bool
    let tooltip: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        Button(action: action) {
            ZStack {
                if let customColor, isSelected {
                    Circle()
                        .fill(RealisticIrisGraphic.prismaticGradient)
                        .frame(width: SwatchMetrics.diameter, height: SwatchMetrics.diameter)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(isDark ? 0.24 : 0.16), lineWidth: 0.75)
                        )

                    RealisticIrisGraphic(
                        style: .solid(customColor),
                        diameter: SwatchMetrics.diameter - 4.0,
                        includeOuterEdgeStroke: false
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.50), lineWidth: 0.55)
                    )
                } else {
                    RealisticIrisGraphic(style: .prismatic)
                }
            }
            .frame(width: SwatchMetrics.outerSize, height: SwatchMetrics.outerSize)
            .overlay(
                Circle()
                    .strokeBorder(
                        isSelected
                            ? Color.primary
                            : (isHovering ? Color.secondary.opacity(0.75) : Color.clear),
                        lineWidth: SwatchMetrics.ringWidth
                    )
            )
            .contentShape(Circle())
            .scaleEffect(isHovering ? 1.05 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(tooltip)
        .accessibilityLabel(tooltip)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Supporting Subcomponents

private struct ColorSwatchCircle: View {
    let color: Color
    let name: String
    let isNativeDefault: Bool
    let isSelected: Bool
    var gradientBase: RGBColor? = nil
    var symbolName: String? = nil
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var isDark: Bool { colorScheme == .dark }

    private var tooltipText: String {
        isNativeDefault ? "\(name) (Default)" : name
    }

    @ViewBuilder
    private var swatchFill: some View {
        if let base = gradientBase {
            let hi = Color(
                .sRGB,
                red: min(1.0, base.r + (1.0 - base.r) * 0.30),
                green: min(1.0, base.g + (1.0 - base.g) * 0.30),
                blue: min(1.0, base.b + (1.0 - base.b) * 0.30),
                opacity: 1.0
            )
            let mid = Color(.sRGB, red: base.r * 0.88, green: base.g * 0.88, blue: base.b * 0.88, opacity: 1.0)
            let deep = Color(.sRGB, red: base.r * 0.30, green: base.g * 0.30, blue: base.b * 0.30, opacity: 1.0)
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: hi, location: 0.0),
                                .init(color: mid, location: 0.52),
                                .init(color: deep, location: 1.0)
                            ],
                            center: UnitPoint(x: 0.35, y: 0.28),
                            startRadius: 1,
                            endRadius: SwatchMetrics.diameter * 0.68
                        )
                    )
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.26), Color.white.opacity(0.0)],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.52)
                        )
                    )
            }
        } else {
            Circle().fill(color)
        }
    }

    private var badgeForeground: Color {
        guard let base = gradientBase else {
            return isSelected ? Color.primary : Color.secondary
        }
        let luma = 0.2126 * base.r + 0.7152 * base.g + 0.0722 * base.b
        return luma > 0.66 ? Color(red: 0.08, green: 0.10, blue: 0.13) : Color.white
    }

    var body: some View {
        Button(action: action) {
            swatchFill
                .frame(width: SwatchMetrics.diameter, height: SwatchMetrics.diameter)
                .overlay {
                    if let symbolName {
                        Image(systemName: symbolName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(badgeForeground)
                            .shadow(
                                color: gradientBase != nil ? Color.black.opacity(0.42) : .clear,
                                radius: 1.2, x: 0, y: 0.5
                            )
                    }
                }
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(isDark ? 0.24 : 0.15), lineWidth: 0.85)
                )
                .frame(width: SwatchMetrics.outerSize, height: SwatchMetrics.outerSize)
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSelected
                                ? Color.primary
                                : (isHovering ? Color.secondary.opacity(0.75) : Color.clear),
                            lineWidth: SwatchMetrics.ringWidth
                        )
                )
                .contentShape(Circle())
                .scaleEffect(isHovering ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(tooltipText)
        .accessibilityLabel(isNativeDefault ? "\(name) brows (Default)" : "\(name) brows")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct PrimaryActionButton: View {
    enum VisualStyle {
        case crimson
        case openGhostty
    }

    let title: String
    let shortcutHint: String?
    let trailingSymbol: String?
    let style: VisualStyle
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var theme: NoFearTheme { NoFearTheme(colorScheme: colorScheme) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(foregroundColor)
                    .lineLimit(1)

                if let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(
                            style == .crimson
                                ? Color.white.opacity(0.90)
                                : (isHovering ? Color.primary : Color.secondary)
                        )
                }

                if let shortcutHint {
                    Text(shortcutHint)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(Color.black.opacity(0.20))
                        )
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(backgroundColor)
                    .shadow(color: shadowColor, radius: style == .crimson ? 4 : 2, x: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.75)
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    private var foregroundColor: Color {
        switch style {
        case .crimson:
            return .white
        case .openGhostty:
            return .primary
        }
    }

    private var backgroundColor: Color {
        switch style {
        case .crimson:
            return isHovering ? theme.crimsonHover : theme.crimson
        case .openGhostty:
            return isHovering ? theme.controlHoverFill : theme.controlFill
        }
    }

    private var borderColor: Color {
        switch style {
        case .crimson:
            return Color.white.opacity(0.16)
        case .openGhostty:
            return isHovering ? theme.controlHoverBorder : theme.controlBorder
        }
    }

    private var shadowColor: Color {
        switch style {
        case .crimson:
            return theme.isDark ? Color.black.opacity(0.25) : theme.crimson.opacity(0.22)
        case .openGhostty:
            return theme.cardShadow
        }
    }
}

private struct AppliedStaticBadge: View {
    @Environment(\.colorScheme) private var colorScheme

    private var theme: NoFearTheme { NoFearTheme(colorScheme: colorScheme) }

    var body: some View {
        HStack(spacing: 5) {
            Text("Applied")
                .font(.system(size: 13, weight: .semibold))
            Image(systemName: "checkmark")
                .font(.system(size: 10.5, weight: .bold))
        }
        .foregroundStyle(theme.statusGreen)
        .padding(.horizontal, 13)
        .frame(height: 34)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(theme.statusGreen.opacity(theme.isDark ? 0.14 : 0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(theme.statusGreen.opacity(theme.isDark ? 0.34 : 0.25), lineWidth: 0.75)
        )
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct FooterSecondaryButton: View {
    let title: String
    let tooltip: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var theme: NoFearTheme { NoFearTheme(colorScheme: colorScheme) }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isHovering ? Color.primary : Color.primary.opacity(0.86))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isHovering ? theme.controlHoverFill : theme.controlFill)
                        .shadow(color: theme.cardShadow, radius: 2, x: 0, y: 1)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isHovering ? theme.controlHoverBorder : theme.controlBorder,
                            lineWidth: 0.75
                        )
                )
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(tooltip)
    }
}

// MARK: - Minimalist ASCII Pupil Segmented Control

private struct AsciiPupilSegmentedControl: View {
    @Binding var selection: AsciiPupilStyle

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredOption: AsciiPupilStyle?

    private var theme: NoFearTheme { NoFearTheme(colorScheme: colorScheme) }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(AsciiPupilStyle.allCases) { option in
                let isSelected = (selection == option)
                let isHovered = (hoveredOption == option)
                Button {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 5) {
                        pupilGlyphPreview(for: option, isSelected: isSelected)
                        Text(option.displayName)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.primary : (isHovered ? Color.primary.opacity(0.85) : Color.secondary))
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(segmentFill(isSelected: isSelected, isHovered: isHovered))
                            .shadow(
                                color: isSelected ? theme.cardShadow : .clear,
                                radius: isSelected ? 2 : 0,
                                x: 0,
                                y: 1
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(
                                isSelected
                                    ? theme.crimson.opacity(theme.isDark ? 0.85 : 0.72)
                                    : Color.clear,
                                lineWidth: 1
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredOption = hovering ? option : (hoveredOption == option ? nil : hoveredOption)
                }
                .help(option.tooltip)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(theme.hairline, lineWidth: 0.75)
        )
    }

    private func segmentFill(isSelected: Bool, isHovered: Bool) -> Color {
        if isSelected {
            return theme.controlFill
        }
        if isHovered {
            return theme.isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
        }
        return Color.clear
    }

    @ViewBuilder
    private func pupilGlyphPreview(for option: AsciiPupilStyle, isSelected: Bool) -> some View {
        switch option {
        case .none:
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.1, dash: [2, 1.5]))
                .frame(width: 7, height: 9.5)
                .opacity(isSelected ? 0.85 : 0.55)
        case .star:
            Text("*")
                .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                .offset(y: 1.5)
                .frame(width: 8, height: 10)
        case .dot:
            Circle()
                .frame(width: 4, height: 4)
                .frame(width: 8, height: 10)
        case .block:
            RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                .frame(width: 5.5, height: 10)
        }
    }
}
