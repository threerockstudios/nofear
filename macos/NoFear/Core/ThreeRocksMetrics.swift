import Foundation

/// Zero-PII, client-side deduplicated analytics client for Three Rocks Studios apps.
///
/// Sends at most one tiny anonymous JSON request per UTC day to your own Cloudflare Worker.
/// Never reads or transmits IDFA, IDFV, UUIDs, Keychain data, or IP addresses.
public enum ThreeRocksMetrics {
    public enum Environment: String, Sendable {
        case prod
        case beta
        case debug
    }

    public struct Configuration: Sendable {
        public let appId: String
        public let appKey: String
        public let endpoint: URL
        public let platform: String
        public let appVersion: String
        public let osMajor: String
        public let environment: Environment
        public let allowDebug: Bool
        public let isExistingUser: Bool
        public let knownInstallDate: Date?

        public init(
            appId: String,
            appKey: String,
            endpoint: URL = URL(string: "https://edge.threerockstudios.com/v1/sync")!,
            platform: String? = nil,
            appVersion: String? = nil,
            osMajor: String? = nil,
            environment: Environment? = nil,
            allowDebug: Bool = false,
            isExistingUser: Bool = false,
            knownInstallDate: Date? = nil
        ) {
            self.appId = appId
            self.appKey = appKey
            self.endpoint = endpoint
            self.platform = platform ?? Self.defaultPlatform()
            self.appVersion = appVersion
                ?? (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
                ?? "0"
            self.osMajor = osMajor ?? String(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
            self.environment = environment ?? Self.detectEnvironment()
            self.allowDebug = allowDebug
            self.isExistingUser = isExistingUser
            self.knownInstallDate = knownInstallDate
        }

        private static func defaultPlatform() -> String {
            #if os(watchOS)
            return "watchos"
            #elseif os(macOS)
            return "macos"
            #else
            return "ios"
            #endif
        }

        private static func detectEnvironment() -> Environment {
            #if DEBUG
            return .debug
            #elseif targetEnvironment(simulator)
            return .debug
            #else
            if Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") != nil {
                return .beta
            }
            if Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" {
                return .beta
            }
            return .prod
            #endif
        }
    }

    private static let shared = ThreeRocksMetricsStorage()

    /// Configure once during app startup (e.g. inside `App.init()` or a widget extension).
    public static func configure(
        appId: String,
        appKey: String,
        endpoint: URL = URL(string: "https://edge.threerockstudios.com/v1/sync")!,
        platform: String? = nil,
        environment: Environment? = nil,
        allowDebug: Bool = false,
        isExistingUser: Bool = false,
        knownInstallDate: Date? = nil,
        defaults: UserDefaults = .standard
    ) {
        let config = Configuration(
            appId: appId,
            appKey: appKey,
            endpoint: endpoint,
            platform: platform,
            environment: environment,
            allowDebug: allowDebug,
            isExistingUser: isExistingUser,
            knownInstallDate: knownInstallDate
        )
        nonisolated(unsafe) let store = defaults
        Task.detached(priority: .utility) {
            await shared.setClient(ThreeRocksMetricsClient(configuration: config, defaults: store))
        }
    }

    /// Copies existing local dedup state from `source` (e.g. `.standard`) into `destination`
    /// (e.g. an App Group suite shared with a widget) without overwriting newer keys already present.
    public static func migrate(appId: String, from source: UserDefaults, to destination: UserDefaults) {
        guard source !== destination else { return }
        let prefix = "trs.m.\(appId)."
        let suffixes = [
            "install_reported",
            "install_day",
            "last_dau_day",
            "last_wau_week",
            "last_mau_month",
            "retention_sent",
        ]
        for suffix in suffixes {
            let key = prefix + suffix
            if destination.object(forKey: key) == nil, let value = source.object(forKey: key) {
                destination.set(value, forKey: key)
            }
        }
    }

    /// Call whenever the app delivers real user value (foreground open, background voice alert, or active widget).
    /// No-ops in <0.1 ms with zero network calls if today's signal was already acknowledged.
    public static func trackActive() {
        Task.detached(priority: .utility) {
            _ = await shared.trackActive()
        }
    }

    /// Async variant for background execution or widget timelines where the caller awaits completion
    /// (e.g. inside `beginBackgroundTask` so iOS does not suspend the process mid-request).
    @discardableResult
    public static func trackActiveAsync() async -> Bool {
        await shared.trackActive()
    }
}

private actor ThreeRocksMetricsStorage {
    private var client: ThreeRocksMetricsClient?
    private var pendingTrack = false

    func setClient(_ client: ThreeRocksMetricsClient) async {
        self.client = client
        if pendingTrack {
            pendingTrack = false
            _ = await client.trackActive()
        }
    }

    @discardableResult
    func trackActive() async -> Bool {
        guard let client else {
            pendingTrack = true
            return false
        }
        return await client.trackActive()
    }
}

/// Testable core actor performing local UTC deduplication and HTTP delivery.
public actor ThreeRocksMetricsClient {
    private static let milestones = [1, 3, 7, 14, 30]

    private let config: ThreeRocksMetrics.Configuration
    private let defaults: UserDefaults
    private let session: URLSession
    private let now: @Sendable () -> Date
    private let keyPrefix: String
    private var inFlight = false

    public init(
        configuration: ThreeRocksMetrics.Configuration,
        defaults: UserDefaults = .standard,
        session: URLSession? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.config = configuration
        self.defaults = defaults
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 6
            cfg.timeoutIntervalForResource = 10
            cfg.waitsForConnectivity = false
            cfg.httpShouldSetCookies = false
            self.session = URLSession(configuration: cfg)
        }
        self.now = now
        self.keyPrefix = "trs.m.\(configuration.appId)."
    }

    private func k(_ suffix: String) -> String { keyPrefix + suffix }

    /// Evaluates whether a signal is due today UTC and sends it.
    /// Returns `true` if a network request was sent and acknowledged with HTTP 2xx.
    @discardableResult
    public func trackActive() async -> Bool {
        if config.environment == .debug && !config.allowDebug {
            return false
        }
        if inFlight {
            return false
        }

        let currentDate = now()
        let today = UtcClock.formatDay(currentDate)
        let week = UtcClock.formatIsoWeek(currentDate)
        let month = UtcClock.formatMonth(currentDate)

        // Prevent fake install spikes when integrating into an already-shipped app.
        if defaults.string(forKey: k("install_day")) == nil {
            let priorByDate: Bool = {
                guard let knownDate = config.knownInstallDate else { return false }
                return !Calendar.current.isDate(knownDate, inSameDayAs: currentDate) && knownDate < currentDate
            }()
            if config.isExistingUser || priorByDate {
                let dayMark = config.knownInstallDate.map(UtcClock.formatDay) ?? today
                defaults.set(dayMark, forKey: k("install_day"))
                defaults.set(true, forKey: k("install_reported"))
                defaults.set(Self.milestones, forKey: k("retention_sent"))
            }
        }

        let installReported = defaults.bool(forKey: k("install_reported"))
        let needInstall = !installReported
        let needDau = defaults.string(forKey: k("last_dau_day")) != today
        let needWau = defaults.string(forKey: k("last_wau_week")) != week
        let needMau = defaults.string(forKey: k("last_mau_month")) != month

        var dueMilestones: [Int] = []
        var cohortDay: String? = nil

        if installReported, let storedInstallDay = defaults.string(forKey: k("install_day")),
           let elapsed = UtcClock.diffDays(from: storedInstallDay, to: today),
           elapsed > 0
        {
            let sent = Set(defaults.array(forKey: k("retention_sent")) as? [Int] ?? [])
            if Self.milestones.contains(elapsed) && !sent.contains(elapsed) {
                dueMilestones = [elapsed]
                cohortDay = storedInstallDay
            }
        }

        if !needInstall && !needDau && !needWau && !needMau && dueMilestones.isEmpty {
            return false
        }

        let payload = SyncRequestBody(
            app: config.appId,
            platform: config.platform,
            env: config.environment.rawValue,
            ver: config.appVersion,
            os: config.osMajor,
            install: needInstall,
            dau: needDau,
            wau: needWau,
            mau: needMau,
            ret: dueMilestones.isEmpty ? nil : dueMilestones,
            cohort: cohortDay
        )

        guard let bodyData = try? JSONEncoder().encode(payload) else {
            return false
        }

        var request = URLRequest(url: config.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.appKey, forHTTPHeaderField: "X-App-Key")
        request.httpBody = bodyData

        inFlight = true
        defer { inFlight = false }

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return false
            }
            let ack = try? JSONDecoder().decode(SyncResponseBody.self, from: data)
            let confirmedDay = ack?.day ?? today
            let confirmedWeek = ack?.week ?? week
            let confirmedMonth = ack?.month ?? month

            if needInstall {
                defaults.set(true, forKey: k("install_reported"))
                defaults.set(confirmedDay, forKey: k("install_day"))
            }
            if needDau {
                defaults.set(confirmedDay, forKey: k("last_dau_day"))
            }
            if needWau {
                defaults.set(confirmedWeek, forKey: k("last_wau_week"))
            }
            if needMau {
                defaults.set(confirmedMonth, forKey: k("last_mau_month"))
            }
            if !dueMilestones.isEmpty {
                var sent = Set(defaults.array(forKey: k("retention_sent")) as? [Int] ?? [])
                for m in dueMilestones { sent.insert(m) }
                defaults.set(Array(sent).sorted(), forKey: k("retention_sent"))
            }
            return true
        } catch {
            // Silent failure: never disturb the user; retry naturally on next foreground open.
            return false
        }
    }
}

private struct SyncRequestBody: Encodable {
    let app: String
    let platform: String
    let env: String
    let ver: String
    let os: String
    let install: Bool
    let dau: Bool
    let wau: Bool
    let mau: Bool
    let ret: [Int]?
    let cohort: String?
}

private struct SyncResponseBody: Decodable {
    let ok: Bool
    let day: String?
    let week: String?
    let month: String?
}

enum UtcClock {
    private static var isoCalendar: Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    static func formatDay(_ date: Date) -> String {
        let comps = isoCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    static func formatMonth(_ date: Date) -> String {
        let comps = isoCalendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
    }

    static func formatIsoWeek(_ date: Date) -> String {
        let comps = isoCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(
            format: "%04d-W%02d",
            comps.yearForWeekOfYear ?? 0,
            comps.weekOfYear ?? 0
        )
    }

    static func diffDays(from startDay: String, to endDay: String) -> Int? {
        guard let a = parseDay(startDay), let b = parseDay(endDay) else { return nil }
        return isoCalendar.dateComponents([.day], from: a, to: b).day
    }

    private static func parseDay(_ str: String) -> Date? {
        let parts = str.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2])
        else { return nil }
        var comps = DateComponents()
        comps.calendar = isoCalendar
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = y
        comps.month = m
        comps.day = d
        return comps.date
    }
}
