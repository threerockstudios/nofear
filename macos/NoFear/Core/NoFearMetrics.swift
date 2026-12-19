// NoFear — © 2026 Three Rocks Studios. All rights reserved.

import Foundation

/// Zero-PII daily usage & install counter integration for Three Rocks Studios Radar.
///
/// Sends at most one anonymous JSON request per UTC day to `https://edge.threerockstudios.com/v1/sync`
/// containing only app ID (`nofear`), platform (`macos`), environment (`prod`/`beta`/`debug`),
/// app version, macOS major version, and boolean daily/weekly/monthly/install/retention flags.
/// Never reads or transmits user/device IDs, Ghostty configuration contents, or IP addresses.
enum NoFearMetrics {
    static let appId = "nofear"
    static let endpoint = URL(string: "https://edge.threerockstudios.com/v1/sync")!

    /// Official notarized releases inject `TRSRadarIngestKey` via build setting `RADAR_INGEST_KEY`.
    /// Local / open-source builds leave it unset and stay completely offline (zero requests).
    private static var appKey: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "TRSRadarIngestKey") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
        return trimmed
    }

    private static let baselineExistingUserKey = "com.threerockstudios.nofear.metricsBaselineExistingUser"

    /// Legacy UserDefaults keys written by NoFear v1.0.0–v1.2.2 on every prior launch.
    private static let priorInstallMarkerKeys: [String] = [
        "com.threerockstudios.nofear.didMigrateSandboxPrefs",
        "com.threerockstudios.nofear.eyeConfiguration",
        "com.threerockstudios.nofear.appliedConfig",
        "com.threerockstudios.nofear.ghosttyFolderPath",
        "com.threerockstudios.nofear.ghosttyFolderBookmark",
        "com.threerockstudios.nofear.previewTheme",
        "SUHasLaunchedBefore",
        "SULastCheckTime",
    ]

    /// Must be called from `NoFearApp.init()` BEFORE `GhosttyConfigManager` or Sparkle
    /// writes any launch keys to `UserDefaults.standard`.
    static func configure(defaults: UserDefaults = .standard) {
        guard let appKey else { return }
        let isExistingUser = resolveExistingUserBaseline(in: defaults)
        #if DEBUG
        let allowDebug = defaults.bool(forKey: "metricasDebug")
        #else
        let allowDebug = false
        #endif

        ThreeRocksMetrics.configure(
            appId: appId,
            appKey: appKey,
            endpoint: endpoint,
            platform: "macos",
            allowDebug: allowDebug,
            isExistingUser: isExistingUser,
            defaults: defaults
        )
    }

    static func trackActive() {
        ThreeRocksMetrics.trackActive()
    }

    /// Computes and permanently caches whether this Mac already had a pre-Radar installation
    /// of NoFear (v1.0.0–v1.2.2) so upgrades count DAU/WAU/MAU without inflating new installs,
    /// while offline brand-new v1.2.3+ installs still report `install: true` on their next online open.
    static func resolveExistingUserBaseline(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: baselineExistingUserKey) != nil {
            return defaults.bool(forKey: baselineExistingUserKey)
        }
        let hadPriorInstall = priorInstallMarkerKeys.contains { key in
            defaults.object(forKey: key) != nil
        }
        defaults.set(hadPriorInstall, forKey: baselineExistingUserKey)
        return hadPriorInstall
    }
}
