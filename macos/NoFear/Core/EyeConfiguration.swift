// NoFear — © 2026 Three Rocks Studios. All rights reserved.

import AppKit
import Foundation
import SwiftUI
import simd

// MARK: - BrowKind

enum BrowKind: String, Codable, Hashable, Sendable {
    /// Soft shaded cartoon brows (classic cowsay variants).
    case shaded
    /// Bold obsidian brush-ink brows, socket outlines, and creases.
    case obsidian
    /// Sculpted 3D procedural ASCII art eyes in CRT phosphor green.
    case ascii
}

// MARK: - EyeStyle

enum EyeStyle: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case cowsayEyesRed = "cowsay-eyes-red"
    case cowsayEyes = "cowsay-eyes"
    case cowsayEyesNofear = "cowsay-eyes-nofear"
    case nofearTwin = "nofear-twin"
    case nofearPerspective = "nofear-perspective"
    case nofearPerspectiveRight = "nofear-perspective-right"
    case nofearCocked = "nofear-cocked"
    case cowsayEyesAscii = "cowsay-eyes-ascii"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cowsayEyesRed:
            return "Cowsay Red"
        case .cowsayEyes:
            return "Cowsay Teal"
        case .cowsayEyesNofear:
            return "Cowsay Ink"
        case .nofearTwin:
            return "NoFear Twin"
        case .nofearPerspective:
            return "Perspective L"
        case .nofearPerspectiveRight:
            return "Perspective R"
        case .nofearCocked:
            return "NoFear Cocked"
        case .cowsayEyesAscii:
            return "Cowsay ASCII"
        }
    }

    var shortName: String {
        switch self {
        case .cowsayEyesRed:
            return "Red"
        case .cowsayEyes:
            return "Teal"
        case .cowsayEyesNofear:
            return "Ink"
        case .nofearTwin:
            return "Twin"
        case .nofearPerspective:
            return "Persp L"
        case .nofearPerspectiveRight:
            return "Persp R"
        case .nofearCocked:
            return "Cocked"
        case .cowsayEyesAscii:
            return "ASCII"
        }
    }

    var subtitle: String {
        switch self {
        case .cowsayEyesRed:
            return "Classic 3/4 scowl with deep ruby-crimson irises"
        case .cowsayEyes:
            return "Original cowsay scowl with cool teal irises"
        case .cowsayEyesNofear:
            return "Cowsay proportions with obsidian brush-ink brows"
        case .nofearTwin:
            return "Symmetric twin scowl in classic NO FEAR ink"
        case .nofearPerspective:
            return "Dramatic 3/4 perspective angled left"
        case .nofearPerspectiveRight:
            return "Dramatic 3/4 perspective angled right"
        case .nofearCocked:
            return "Asymmetric raised-brow skeptic glare"
        case .cowsayEyesAscii:
            return "Sculpted 3D CRT phosphor ASCII eyes with live iris & pupil"
        }
    }

    var defaultIrisHex: String {
        switch self {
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

    var defaultBrowHex: String {
        switch browKind {
        case .shaded:
            return "#6E737D"
        case .obsidian:
            return "#121216"
        case .ascii:
            return "#00D438"
        }
    }

    var defaultIrisColor: RGBColor {
        RGBColor(hex: defaultIrisHex)
    }

    var defaultBrowColor: RGBColor {
        RGBColor(hex: defaultBrowHex)
    }

    var shaderIndex: Int {
        switch self {
        case .cowsayEyesRed:
            return 0
        case .cowsayEyes:
            return 1
        case .cowsayEyesNofear:
            return 2
        case .nofearTwin:
            return 3
        case .nofearPerspective:
            return 4
        case .nofearPerspectiveRight:
            return 5
        case .nofearCocked:
            return 6
        case .cowsayEyesAscii:
            return 7
        }
    }

    var browKind: BrowKind {
        switch self {
        case .cowsayEyesRed, .cowsayEyes:
            return .shaded
        case .cowsayEyesNofear,
             .nofearTwin,
             .nofearPerspective,
             .nofearPerspectiveRight,
             .nofearCocked:
            return .obsidian
        case .cowsayEyesAscii:
            return .ascii
        }
    }

    var glslFilename: String {
        "\(rawValue).glsl"
    }
}

// MARK: - RGBColor

struct RGBColor: Equatable, Codable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = min(max(r, 0.0), 1.0)
        self.g = min(max(g, 0.0), 1.0)
        self.b = min(max(b, 0.0), 1.0)
    }

    /// Initializes an RGBColor from a hex string (`#RRGGBB`, `RRGGBB`, or `#RGB`).
    /// Falls back to `#C92525` if the string cannot be parsed.
    init(hex: String) {
        if let parsed = Self.parse(hex: hex) {
            self = parsed
        } else {
            self.r = 201.0 / 255.0
            self.g = 37.0 / 255.0
            self.b = 37.0 / 255.0
        }
    }

    /// Parses a hex string into an `RGBColor`, returning `nil` if malformed.
    static func parse(hex: String) -> RGBColor? {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))

        let normalized: String
        if trimmed.count == 3 {
            normalized = trimmed.map { "\($0)\($0)" }.joined()
        } else if trimmed.count == 6 {
            normalized = trimmed
        } else {
            return nil
        }

        guard let value = UInt32(normalized, radix: 16) else {
            return nil
        }

        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return RGBColor(r: r, g: g, b: b)
    }

    /// Converts a SwiftUI `Color` via sRGB `NSColor` (macOS 13 compatible).
    init(color: Color) {
        let nsColor = NSColor(color)
        if let srgb = nsColor.usingColorSpace(.sRGB) {
            self.r = min(max(Double(srgb.redComponent), 0.0), 1.0)
            self.g = min(max(Double(srgb.greenComponent), 0.0), 1.0)
            self.b = min(max(Double(srgb.blueComponent), 0.0), 1.0)
        } else if let deviceRGB = nsColor.usingColorSpace(.deviceRGB) {
            self.r = min(max(Double(deviceRGB.redComponent), 0.0), 1.0)
            self.g = min(max(Double(deviceRGB.greenComponent), 0.0), 1.0)
            self.b = min(max(Double(deviceRGB.blueComponent), 0.0), 1.0)
        } else {
            self.r = 201.0 / 255.0
            self.g = 37.0 / 255.0
            self.b = 37.0 / 255.0
        }
    }

    var hex: String {
        let ri = Int((min(max(r, 0.0), 1.0) * 255.0).rounded())
        let gi = Int((min(max(g, 0.0), 1.0) * 255.0).rounded())
        let bi = Int((min(max(b, 0.0), 1.0) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    var simd3: SIMD3<Float> {
        SIMD3<Float>(Float(r), Float(g), Float(b))
    }
}

// MARK: - ColorPreset

struct ColorPreset: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let color: RGBColor

    init(name: String, hex: String) {
        self.id = "\(name.lowercased())-\(hex.uppercased())"
        self.name = name
        self.color = RGBColor(hex: hex)
    }
}

// MARK: - PreviewTheme

enum PreviewTheme: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case dark
    case light

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        }
    }

    private static let defaultsKey = "com.threerockstudios.nofear.previewTheme"

    static func load(from defaults: UserDefaults = .standard) -> PreviewTheme {
        guard let raw = defaults.string(forKey: defaultsKey),
              let theme = PreviewTheme(rawValue: raw) else {
            return .dark
        }
        return theme
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

// MARK: - AsciiPupilStyle

/// Minimalist typographic pupil options for the `cowsay-eyes-ascii` style.
enum AsciiPupilStyle: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case none = "none"
    case star = "star"
    case dot = "dot"
    case block = "block"

    var id: String { rawValue }

    /// Shader integer matching `int asciiPupil` (GLSL) and `NoFearPreviewUniforms.asciiPupilStyle` (Metal).
    var shaderValue: Int32 {
        switch self {
        case .none:  return 0
        case .star:  return 1
        case .dot:   return 2
        case .block: return 3
        }
    }

    var displayName: String {
        switch self {
        case .none:  return "None"
        case .star:  return "Star"
        case .dot:   return "Dot"
        case .block: return "Block"
        }
    }

    var tooltip: String {
        switch self {
        case .none:  return "No pupil — pure original eyes.cow empty cutout"
        case .star:  return "Minimalist '*' catchlight pupil"
        case .dot:   return "Subtle upper-left '·' pinpoint pupil"
        case .block: return "Ghostty terminal block cursor '█' (default)"
        }
    }
}

// MARK: - BlinkMode

/// Blink cadence options across all 8 NoFear eye styles.
enum BlinkMode: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case off = "off"
    case rare = "rare"
    case normal = "normal"

    var id: String { rawValue }

    /// Matches `NoFearPreviewUniforms.blinkEnabled` in `NoFearShaders.metal` (`0 = off`, `1 = normal`, `2 = rare`).
    var shaderValue: Int32 {
        switch self {
        case .off:    return 0
        case .normal: return 1
        case .rare:   return 2
        }
    }

    var displayName: String {
        switch self {
        case .off:    return "Off"
        case .rare:   return "Rare"
        case .normal: return "Normal"
        }
    }

    var tooltip: String {
        switch self {
        case .off:    return "Never blink — eyes stay steadily open"
        case .rare:   return "Calm occasional blink (~13 s, no double-blinks)"
        case .normal: return "Natural blink rhythm (~4 s, default)"
        }
    }
}

// MARK: - EyeThemeAdjustments

struct EyeThemeAdjustments: Equatable, Codable, Hashable, Sendable {
    var customIrisColor: RGBColor? = nil
    var customBrowColor: RGBColor? = nil
    var browIntensity: Double = 1.0
    var eyeScale: Double = 1.0
    var eyeOpacity: Double = 1.0
    var blinkMode: BlinkMode = .normal
    var asciiPupil: AsciiPupilStyle = .block

    /// Convenience bridge for callers expecting the legacy Bool toggle.
    var blinkEnabled: Bool {
        get { blinkMode != .off }
        set { blinkMode = newValue ? .normal : .off }
    }

    static let stock = EyeThemeAdjustments()

    init(
        customIrisColor: RGBColor? = nil,
        customBrowColor: RGBColor? = nil,
        browIntensity: Double = 1.0,
        eyeScale: Double = 1.0,
        eyeOpacity: Double = 1.0,
        blinkMode: BlinkMode = .normal,
        asciiPupil: AsciiPupilStyle = .block
    ) {
        self.customIrisColor = customIrisColor
        self.customBrowColor = customBrowColor
        self.browIntensity = browIntensity
        self.eyeScale = eyeScale
        self.eyeOpacity = eyeOpacity
        self.blinkMode = blinkMode
        self.asciiPupil = asciiPupil
    }

    init(
        customIrisColor: RGBColor? = nil,
        customBrowColor: RGBColor? = nil,
        browIntensity: Double = 1.0,
        eyeScale: Double = 1.0,
        eyeOpacity: Double = 1.0,
        blinkEnabled: Bool,
        asciiPupil: AsciiPupilStyle = .block
    ) {
        self.init(
            customIrisColor: customIrisColor,
            customBrowColor: customBrowColor,
            browIntensity: browIntensity,
            eyeScale: eyeScale,
            eyeOpacity: eyeOpacity,
            blinkMode: blinkEnabled ? .normal : .off,
            asciiPupil: asciiPupil
        )
    }

    private enum CodingKeys: String, CodingKey {
        case customIrisColor
        case customBrowColor
        case browIntensity
        case eyeScale
        case eyeOpacity
        case blinkMode
        case blinkEnabled // legacy v1.0–v1.1 Bool key
        case asciiPupil
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.customIrisColor = try container.decodeIfPresent(RGBColor.self, forKey: .customIrisColor)
        self.customBrowColor = try container.decodeIfPresent(RGBColor.self, forKey: .customBrowColor)
        self.browIntensity = try container.decodeIfPresent(Double.self, forKey: .browIntensity) ?? 1.0
        self.eyeScale = try container.decodeIfPresent(Double.self, forKey: .eyeScale) ?? 1.0
        self.eyeOpacity = try container.decodeIfPresent(Double.self, forKey: .eyeOpacity) ?? 1.0
        if let decodedMode = try container.decodeIfPresent(BlinkMode.self, forKey: .blinkMode) {
            self.blinkMode = decodedMode
        } else if let legacyEnabled = try container.decodeIfPresent(Bool.self, forKey: .blinkEnabled) {
            self.blinkMode = legacyEnabled ? .normal : .off
        } else {
            self.blinkMode = .normal
        }
        self.asciiPupil = try container.decodeIfPresent(AsciiPupilStyle.self, forKey: .asciiPupil) ?? .block
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(customIrisColor, forKey: .customIrisColor)
        try container.encodeIfPresent(customBrowColor, forKey: .customBrowColor)
        try container.encode(browIntensity, forKey: .browIntensity)
        try container.encode(eyeScale, forKey: .eyeScale)
        try container.encode(eyeOpacity, forKey: .eyeOpacity)
        try container.encode(blinkMode, forKey: .blinkMode)
        try container.encode(asciiPupil, forKey: .asciiPupil)
    }

    /// `true` iff any customization relevant to `style` differs from the stock shader defaults.
    func isCustomized(for style: EyeStyle) -> Bool {
        customIrisColor != nil
            || customBrowColor != nil
            || abs(browIntensity - 1.0) > EyeConfiguration.defaultTolerance
            || abs(eyeScale - 1.0) > EyeConfiguration.defaultTolerance
            || abs(eyeOpacity - 1.0) > EyeConfiguration.defaultTolerance
            || blinkMode != .normal
            || (style.browKind == .ascii && asciiPupil != .block)
    }

    /// `true` iff any customization differs from the stock shader defaults.
    var isCustomized: Bool {
        isCustomized(for: .cowsayEyesAscii)
    }

    /// Strips style-specific fields that have no visual effect on `style` so equivalence checks stay exact.
    func normalized(for style: EyeStyle) -> EyeThemeAdjustments {
        guard style.browKind != .ascii else { return self }
        var copy = self
        copy.asciiPupil = .block
        return copy
    }

    /// Effective iris color (custom override if set, otherwise active style's stock iris color).
    func effectiveIrisColor(for style: EyeStyle) -> RGBColor {
        customIrisColor ?? style.defaultIrisColor
    }

    /// Effective brow/ink color (custom override if set, otherwise active style's stock brow color).
    func effectiveBrowColor(for style: EyeStyle) -> RGBColor {
        customBrowColor ?? style.defaultBrowColor
    }

    /// Returns a copy with all numeric sliders clamped into their valid ranges.
    func clamped() -> EyeThemeAdjustments {
        var copy = self
        copy.browIntensity = min(max(browIntensity, EyeConfiguration.browIntensityRange.lowerBound), EyeConfiguration.browIntensityRange.upperBound)
        copy.eyeScale = min(max(eyeScale, EyeConfiguration.eyeScaleRange.lowerBound), EyeConfiguration.eyeScaleRange.upperBound)
        copy.eyeOpacity = min(max(eyeOpacity, EyeConfiguration.eyeOpacityRange.lowerBound), EyeConfiguration.eyeOpacityRange.upperBound)
        return copy
    }
}

// MARK: - EyeConfiguration

struct EyeConfiguration: Equatable, Codable, Hashable, Sendable {
    var style: EyeStyle = .cowsayEyesRed
    var separateThemes: Bool = false
    var dark: EyeThemeAdjustments = .stock
    var light: EyeThemeAdjustments = .stock

    static let browIntensityRange: ClosedRange<Double> = 0.4...1.6
    static let eyeScaleRange: ClosedRange<Double> = 0.65...1.45
    static let eyeOpacityRange: ClosedRange<Double> = 0.25...1.50
    static let defaultTolerance: Double = 0.005

    init(
        style: EyeStyle = .cowsayEyesRed,
        separateThemes: Bool = false,
        dark: EyeThemeAdjustments = .stock,
        light: EyeThemeAdjustments? = nil
    ) {
        self.style = style
        self.separateThemes = separateThemes
        self.dark = dark
        self.light = separateThemes ? (light ?? dark) : dark
    }

    private enum CodingKeys: String, CodingKey {
        case style
        case separateThemes
        case dark
        case light
        // Legacy v1 flat persistence keys (decoded cleanly into both dark & light)
        case customIrisColor
        case customBrowColor
        case browIntensity
        case eyeScale
        case eyeOpacity
        case blinkEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.style = try container.decodeIfPresent(EyeStyle.self, forKey: .style) ?? .cowsayEyesRed

        if container.contains(.dark) || container.contains(.light) || container.contains(.separateThemes) {
            let sep = try container.decodeIfPresent(Bool.self, forKey: .separateThemes) ?? false
            let decodedDark = try container.decodeIfPresent(EyeThemeAdjustments.self, forKey: .dark) ?? .stock
            let decodedLight = try container.decodeIfPresent(EyeThemeAdjustments.self, forKey: .light) ?? decodedDark
            self.separateThemes = sep
            self.dark = decodedDark
            self.light = sep ? decodedLight : decodedDark
        } else {
            let legacy = EyeThemeAdjustments(
                customIrisColor: try container.decodeIfPresent(RGBColor.self, forKey: .customIrisColor),
                customBrowColor: try container.decodeIfPresent(RGBColor.self, forKey: .customBrowColor),
                browIntensity: try container.decodeIfPresent(Double.self, forKey: .browIntensity) ?? 1.0,
                eyeScale: try container.decodeIfPresent(Double.self, forKey: .eyeScale) ?? 1.0,
                eyeOpacity: try container.decodeIfPresent(Double.self, forKey: .eyeOpacity) ?? 1.0,
                blinkEnabled: try container.decodeIfPresent(Bool.self, forKey: .blinkEnabled) ?? true
            )
            self.separateThemes = false
            self.dark = legacy
            self.light = legacy
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(style, forKey: .style)
        try container.encode(separateThemes, forKey: .separateThemes)
        try container.encode(dark, forKey: .dark)
        try container.encode(light, forKey: .light)
    }

    /// Active adjustments for the given terminal theme (`dark` when themes are linked).
    func adjustments(for theme: PreviewTheme) -> EyeThemeAdjustments {
        separateThemes ? (theme == .dark ? dark : light) : dark
    }

    /// Mutates only the active theme when `separateThemes == true`, or keeps both identical when linked.
    mutating func updateAdjustments(for theme: PreviewTheme, _ mutate: (inout EyeThemeAdjustments) -> Void) {
        if separateThemes {
            switch theme {
            case .dark:
                mutate(&dark)
            case .light:
                mutate(&light)
            }
        } else {
            mutate(&dark)
            light = dark
        }
    }

    /// Toggles linked vs separate Dark/Light editing without any sudden visual jump on `activeTheme`.
    mutating func setSeparateThemes(_ enabled: Bool, activeTheme: PreviewTheme) {
        guard enabled != separateThemes else { return }
        let source = adjustments(for: activeTheme)
        separateThemes = enabled
        dark = source
        light = source
    }

    /// `true` iff any customization differs from the stock shader defaults in either active theme.
    var isCustomized: Bool {
        dark.isCustomized(for: style) || (separateThemes && light.isCustomized(for: style))
    }

    /// `true` iff Dark and Light terminal modes are split and carry distinct adjustments.
    var hasDistinctThemeOverrides: Bool {
        separateThemes && dark.normalized(for: style) != light.normalized(for: style)
    }

    /// `true` iff `self` and `other` render identically in both Dark and Light terminal modes.
    func isVisuallyEquivalent(to other: EyeConfiguration) -> Bool {
        style == other.style
            && adjustments(for: .dark).normalized(for: style) == other.adjustments(for: .dark).normalized(for: other.style)
            && adjustments(for: .light).normalized(for: style) == other.adjustments(for: .light).normalized(for: other.style)
    }

    /// Effective iris color for the specified terminal theme.
    func effectiveIrisColor(for theme: PreviewTheme) -> RGBColor {
        adjustments(for: theme).effectiveIrisColor(for: style)
    }

    /// Effective brow/ink color for the specified terminal theme.
    func effectiveBrowColor(for theme: PreviewTheme) -> RGBColor {
        adjustments(for: theme).effectiveBrowColor(for: style)
    }

    /// Keeps `style` and resets all customization fields back to stock defaults (re-linking themes).
    mutating func resetCustomizations() {
        dark = .stock
        light = .stock
        separateThemes = false
    }

    /// Returns a copy with all customizations cleared, preserving only `style`.
    func stockOnly() -> EyeConfiguration {
        var copy = self
        copy.resetCustomizations()
        return copy
    }

    /// Returns a copy with all numeric sliders clamped into their valid ranges.
    func clamped() -> EyeConfiguration {
        var copy = self
        copy.dark = dark.clamped()
        copy.light = separateThemes ? light.clamped() : copy.dark
        return copy
    }

    // MARK: Presets

    static let irisPresets: [ColorPreset] = [
        ColorPreset(name: "Ruby", hex: "#C92525"),
        ColorPreset(name: "Teal", hex: "#1F8A8C"),
        ColorPreset(name: "Amber", hex: "#E08A1E"),
        ColorPreset(name: "Emerald", hex: "#22A55B"),
        ColorPreset(name: "Yellow", hex: "#F7EA2C"),
        ColorPreset(name: "Violet", hex: "#8A3FFC"),
        ColorPreset(name: "Gold", hex: "#D4A72C"),
        ColorPreset(name: "Ice", hex: "#64C8F0")
    ]

    static let browPresets: [ColorPreset] = [
        ColorPreset(name: "Obsidian", hex: "#121216"),
        ColorPreset(name: "Charcoal", hex: "#2E323B"),
        ColorPreset(name: "Slate", hex: "#5A6475"),
        ColorPreset(name: "Crimson", hex: "#7A1616"),
        ColorPreset(name: "Bronze", hex: "#6B4423"),
        ColorPreset(name: "Bone", hex: "#D8D4CC")
    ]

    // MARK: Persistence

    private static let defaultsKey = "com.threerockstudios.nofear.eyeConfiguration"

    static func load(from defaults: UserDefaults = .standard) -> EyeConfiguration {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(EyeConfiguration.self, from: data) else {
            return EyeConfiguration()
        }
        return decoded.clamped()
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self.clamped()) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
