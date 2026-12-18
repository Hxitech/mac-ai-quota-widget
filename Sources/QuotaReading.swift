import Darwin
import Foundation

enum BrowserIdentity {
    static let host = "com.localquotapanel.bridge"
    static let origin = "chrome-extension://nifijehoflbmnihllokikkenbppileod/"
}

enum QuotaNotifications {
    static let refreshRequested = Notification.Name("local.quota.panel.refreshRequested")
    static let readingsDidUpdate = Notification.Name("local.quota.panel.readingsDidUpdate")
}

enum Provider: String, CaseIterable, Codable, Identifiable, Hashable {
    case antigravity, gemini, codex, minimax

    var id: String { rawValue }

    var name: String {
        switch self {
        case .antigravity: "Antigravity"
        case .gemini: "Gemini 网页"
        case .codex: "Codex"
        case .minimax: "MiniMax"
        }
    }

    var shortName: String {
        switch self {
        case .antigravity: "Antigravity"
        case .gemini: "Gemini"
        case .codex: "Codex"
        case .minimax: "MiniMax"
        }
    }

    var subtitle: String {
        switch self {
        case .antigravity: "编程额度"
        case .gemini: "网页对话"
        case .codex: "ChatGPT"
        case .minimax: "开放平台"
        }
    }

    var symbol: String {
        switch self {
        case .antigravity: "sparkles"
        case .gemini: "sparkle"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .minimax: "waveform"
        }
    }

    var webURL: URL? {
        switch self {
        case .gemini: URL(string: "https://gemini.google.com/usage")
        case .minimax: URL(string: "https://platform.minimax.cn/console/usage")
        default: nil
        }
    }

    var deepLinkURL: URL {
        URL(string: "localquotapanel://open/\(rawValue)")!
    }

    var isLocalCLI: Bool {
        webURL == nil
    }
}

enum BalanceProvider: String, CaseIterable, Codable, Identifiable, Hashable {
    case deepseek, openai

    var id: String { rawValue }

    var name: String {
        switch self {
        case .deepseek: "DeepSeek"
        case .openai: "OpenAI"
        }
    }

    var billingURL: URL {
        switch self {
        case .deepseek: URL(string: "https://platform.deepseek.com/usage")!
        case .openai: URL(string: "https://platform.openai.com/settings/organization/billing/overview")!
        }
    }

    var deepLinkURL: URL {
        URL(string: "localquotapanel://balance/\(rawValue)")!
    }

    var isWebSynced: Bool {
        self == .openai
    }
}

enum ReadingStatus: String, Codable {
    case ok, loginRequired, unavailable, error
}

struct QuotaWindow: Codable, Equatable {
    let label: String
    let remaining: Double
    let resetAt: String?
    let resetText: String?
    let unlimited: Bool?

    init(label: String, remaining: Double, resetAt: String? = nil, resetText: String? = nil, unlimited: Bool? = nil) {
        self.label = label
        self.remaining = remaining
        self.resetAt = resetAt
        self.resetText = resetText
        self.unlimited = unlimited
    }

    var isUnlimited: Bool { unlimited == true }

    var resetDate: Date? { resetAt.flatMap(QuotaReading.date) }

    var isValid: Bool {
        !label.isEmpty && label.count <= 30 && remaining.isFinite && (0...100).contains(remaining)
    }

    var clampedFraction: Double {
        min(max(remaining / 100.0, 0), 1)
    }

    var roundedPercent: Int {
        Int(remaining.rounded())
    }

    var valueBadgeText: String {
        isUnlimited ? "无限制" : "\(roundedPercent)%"
    }

    var compactValueText: String {
        isUnlimited ? "∞" : "\(roundedPercent)%"
    }

    var compactLabel: String {
        if label.contains("5 小时") { return "5h" }
        if label.contains("每周") { return "周" }
        if label.contains("每月") { return "月" }
        if label.contains("每日") { return "日" }
        return label.replacingOccurrences(of: "Claude 与 GPT", with: "Claude/GPT")
    }

    var shortDisplayLabel: String {
        label
            .replacingOccurrences(of: "Claude 与 GPT · ", with: "")
            .replacingOccurrences(of: "Gemini · ", with: "")
            .replacingOccurrences(of: "5 小时", with: "5小时")
    }

    /// Resolves either the explicit ISO `resetAt` timestamp or a relative Chinese duration against `observedAt`.
    func effectiveResetDate(observedAt: Date?) -> Date? {
        if let resetDate { return resetDate }
        guard let resetText, let observedAt,
              resetText.contains("后") || resetText.contains("後") else { return nil }
        let pattern = #"(\d+)\s*(天|小时|小時|时|時|分钟|分鐘|分|秒)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(resetText.startIndex..<resetText.endIndex, in: resetText)
        let matches = regex.matches(in: resetText, range: range)
        guard !matches.isEmpty else { return nil }
        var totalSeconds: TimeInterval = 0
        for match in matches {
            guard let numRange = Range(match.range(at: 1), in: resetText),
                  let unitRange = Range(match.range(at: 2), in: resetText),
                  let value = Double(resetText[numRange]) else { continue }
            switch resetText[unitRange] {
            case "天": totalSeconds += value * 86_400
            case "小时", "小時", "时", "時": totalSeconds += value * 3_600
            case "分钟", "分鐘", "分": totalSeconds += value * 60
            case "秒": totalSeconds += value
            default: break
            }
        }
        return totalSeconds > 0 ? observedAt.addingTimeInterval(totalSeconds) : nil
    }

    func compactReset(now: Date, observedAt: Date? = nil) -> String? {
        if let reset = effectiveResetDate(observedAt: observedAt) {
            if reset <= now { return "待更新" }
            let diff = reset.timeIntervalSince(now)
            if diff < 86_400 {
                return Self.clockString(reset)
            }
            return Self.shortDateString(reset)
        }
        guard let resetText, !resetText.isEmpty else { return nil }
        return Self.compactResetText(resetText)
    }

    func detailedCompactReset(now: Date, observedAt: Date? = nil) -> String? {
        if let reset = effectiveResetDate(observedAt: observedAt) {
            if reset <= now { return "待更新" }
            if reset.timeIntervalSince(now) < 86_400 {
                return Self.clockString(reset)
            }
            return "\(Self.shortDateString(reset)) \(Self.clockString(reset))"
        }
        guard let resetText, !resetText.isEmpty else { return nil }
        let trimmed = resetText.trimmingCharacters(in: .whitespaces)
        if let regex = try? NSRegularExpression(pattern: #"^(\d{1,2})月(\d{1,2})日\s*(\d{1,2}:\d{2})"#),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
           let mRange = Range(match.range(at: 1), in: trimmed),
           let dRange = Range(match.range(at: 2), in: trimmed),
           let tRange = Range(match.range(at: 3), in: trimmed) {
            return "\(trimmed[mRange])/\(trimmed[dRange]) \(trimmed[tRange])"
        }
        return Self.compactResetText(resetText)
    }

    func fullReset(now: Date, observedAt: Date? = nil) -> String? {
        if let reset = effectiveResetDate(observedAt: observedAt) {
            if reset <= now { return "等待更新" }
            if reset.timeIntervalSince(now) < 86_400 {
                return Self.clockString(reset) + " 重置"
            }
            return Self.shortDateString(reset) + " " + Self.clockString(reset) + " 重置"
        }
        guard let resetText, !resetText.isEmpty else { return nil }
        let cleaned = Self.compactResetText(resetText)
        return cleaned.hasSuffix("重置") ? cleaned : "\(cleaned) 重置"
    }

    private static func clockString(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    private static func shortDateString(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 1)/\(comps.day ?? 1)"
    }

    private static func compactResetText(_ raw: String) -> String {
        let trimmed = raw
            .replacingOccurrences(of: "约 ", with: "")
            .replacingOccurrences(of: "后重置", with: "后")
            .replacingOccurrences(of: " 重置", with: "")
            .replacingOccurrences(of: "重置", with: "")
            .trimmingCharacters(in: .whitespaces)

        if let regex = try? NSRegularExpression(pattern: #"^(\d{1,2})月(\d{1,2})日"#),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
           let mRange = Range(match.range(at: 1), in: trimmed),
           let dRange = Range(match.range(at: 2), in: trimmed) {
            return "\(trimmed[mRange])/\(trimmed[dRange])"
        }

        if let regex = try? NSRegularExpression(pattern: #"^(\d{1,2}):(\d{2})$"#),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
           let hRange = Range(match.range(at: 1), in: trimmed),
           let mRange = Range(match.range(at: 2), in: trimmed),
           let h = Int(trimmed[hRange]) {
            return String(format: "%02d:%@", h, String(trimmed[mRange]))
        }

        return trimmed
            .replacingOccurrences(of: "小时", with: "h")
            .replacingOccurrences(of: "分钟", with: "m")
            .replacingOccurrences(of: " ", with: "")
    }
}

struct QuotaReading: Codable, Equatable {
    let provider: Provider
    let observedAt: String
    let status: ReadingStatus
    let windows: [QuotaWindow]
    let detail: String?
    let credits: Double?
    let grantedCredits: Double?

    init(
        provider: Provider,
        observedAt: String,
        status: ReadingStatus,
        windows: [QuotaWindow],
        detail: String? = nil,
        credits: Double? = nil,
        grantedCredits: Double? = nil
    ) {
        self.provider = provider
        self.observedAt = observedAt
        self.status = status
        self.windows = windows
        self.detail = detail
        self.credits = credits
        self.grantedCredits = grantedCredits
    }

    var date: Date? { Self.date(observedAt) }

    static func date(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    var isValid: Bool {
        guard let date, date <= Date().addingTimeInterval(300), windows.count <= 10 else { return false }
        guard status == .ok ? !windows.isEmpty : windows.isEmpty else { return false }
        if let credits, (!credits.isFinite || !(0...1_000_000_000).contains(credits)) { return false }
        if let grantedCredits, (!grantedCredits.isFinite || !(0...1_000_000_000).contains(grantedCredits)) { return false }
        return windows.allSatisfy(\.isValid)
    }

    var formattedCredits: String? {
        guard status == .ok, let credits else { return nil }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.usesGroupingSeparator = true
        let isWhole = abs(credits.rounded() - credits) < 0.005
        formatter.minimumFractionDigits = isWhole ? 0 : 2
        formatter.maximumFractionDigits = isWhole ? 0 : 2
        let number = formatter.string(from: NSNumber(value: credits)) ?? String(format: isWhole ? "%.0f" : "%.2f", credits)
        return "\(number) 积分"
    }

    var primaryWindow: QuotaWindow? {
        guard status == .ok else { return nil }
        if provider == .antigravity {
            return windows.first(where: { $0.label.contains("Gemini") && $0.label.contains("5 小时") })
                ?? windows.first(where: { $0.label.contains("Gemini") })
                ?? windows.first
        }
        return windows.first(where: { $0.label.contains("5 小时") })
            ?? windows.first(where: { $0.label.contains("每日") })
            ?? windows.first(where: { $0.label.contains("每周") })
            ?? windows.first
    }

    var secondaryWindow: QuotaWindow? {
        guard status == .ok, let primary = primaryWindow else { return nil }
        if provider == .antigravity {
            return windows.first(where: { $0.label.contains("Gemini") && $0.label != primary.label })
        }
        return windows.first(where: { $0.label != primary.label && $0.label.contains("每周") })
            ?? windows.first(where: { $0.label != primary.label })
    }

    var antigravityThirdPartyPrimary: QuotaWindow? {
        guard provider == .antigravity, status == .ok else { return nil }
        return windows.first(where: { $0.label.contains("Claude") && $0.label.contains("5 小时") })
            ?? windows.first(where: { $0.label.contains("Claude") })
    }

    var antigravityThirdPartySecondary: QuotaWindow? {
        guard provider == .antigravity, status == .ok, let primary = antigravityThirdPartyPrimary else { return nil }
        return windows.first(where: { $0.label.contains("Claude") && $0.label != primary.label })
    }

    func isStale(now: Date) -> Bool {
        guard let date else { return true }
        return now.timeIntervalSince(date) > 1200
    }
}

struct BalanceReading: Codable, Equatable {
    let provider: BalanceProvider
    let observedAt: String
    let status: ReadingStatus
    let currency: String?
    let amount: Double?
    let grantedAmount: Double?
    let toppedUpAmount: Double?
    let detail: String?

    var date: Date? { QuotaReading.date(observedAt) }

    static let allowedCurrencies: Set<String> = ["CNY", "USD"]

    var isValid: Bool {
        guard let date, date <= Date().addingTimeInterval(300) else { return false }
        if status == .ok {
            guard let currency, Self.allowedCurrencies.contains(currency),
                  let amount, amount.isFinite, (-100_000...10_000_000).contains(amount) else {
                return false
            }
            if let g = grantedAmount, (!g.isFinite || g < 0 || g > 10_000_000) { return false }
            if let t = toppedUpAmount, (!t.isFinite || t < -100_000 || t > 10_000_000) { return false }
            return true
        }
        return amount == nil && grantedAmount == nil && toppedUpAmount == nil
    }

    var currencySymbol: String {
        switch currency {
        case "CNY": "¥"
        case "USD": "$"
        default: ""
        }
    }

    var formattedAmount: String? {
        guard status == .ok, let amount else { return nil }
        let sign = amount < 0 ? "-" : ""
        let absVal = abs(amount)
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.usesGroupingSeparator = true
        let digits = absVal >= 10_000 ? 0 : 2
        formatter.minimumFractionDigits = digits
        formatter.maximumFractionDigits = digits
        let body = formatter.string(from: NSNumber(value: absVal)) ?? String(format: "%.2f", absVal)
        return "\(sign)\(currencySymbol)\(body)"
    }

    /// Low-balance thresholds: CNY < 10 warn / < 2 critical; USD < 5 warn / < 1 critical.
    var isCritical: Bool {
        guard status == .ok, let amount else { return false }
        let threshold: Double = currency == "CNY" ? 2.0 : 1.0
        return amount < threshold
    }

    var isLow: Bool {
        guard status == .ok, let amount else { return false }
        let threshold: Double = currency == "CNY" ? 10.0 : 5.0
        return amount < threshold
    }

    func isStale(now: Date) -> Bool {
        guard let date else { return true }
        return now.timeIntervalSince(date) > 1800
    }
}

struct ReadingsStore {
    let directory: URL

    /// Resolves the real user home directory even when called from inside a sandboxed WidgetKit extension.
    static var realUserHomeDirectory: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static let `default` = Self(
        directory: realUserHomeDirectory
            .appendingPathComponent("Library/Application Support/Local Quota Panel/Readings", isDirectory: true)
    )

    private func file(_ provider: Provider) -> URL {
        directory.appendingPathComponent(provider.rawValue).appendingPathExtension("json")
    }

    private func balanceFile(_ provider: BalanceProvider) -> URL {
        directory.appendingPathComponent("balance-\(provider.rawValue)").appendingPathExtension("json")
    }

    func read(_ provider: Provider) -> QuotaReading? {
        let location = file(provider)
        guard let attributes = try? location.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              attributes.isRegularFile == true, let length = attributes.fileSize, length <= 16_384,
              let data = try? Data(contentsOf: location),
              let reading = try? JSONDecoder().decode(QuotaReading.self, from: data),
              reading.provider == provider, reading.isValid else { return nil }
        return reading
    }

    func readAll() -> [Provider: QuotaReading] {
        var result: [Provider: QuotaReading] = [:]
        for provider in Provider.allCases {
            if let reading = read(provider) {
                result[provider] = reading
            }
        }
        return result
    }

    func save(_ reading: QuotaReading) throws {
        guard reading.isValid else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(reading).write(to: file(reading.provider), options: .atomic)
    }

    func readBalance(_ provider: BalanceProvider) -> BalanceReading? {
        let location = balanceFile(provider)
        guard let attributes = try? location.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              attributes.isRegularFile == true, let length = attributes.fileSize, length <= 16_384,
              let data = try? Data(contentsOf: location),
              let reading = try? JSONDecoder().decode(BalanceReading.self, from: data),
              reading.provider == provider, reading.isValid else { return nil }
        return reading
    }

    func readAllBalances() -> [BalanceProvider: BalanceReading] {
        var result: [BalanceProvider: BalanceReading] = [:]
        for provider in BalanceProvider.allCases {
            if let reading = readBalance(provider) {
                result[provider] = reading
            }
        }
        return result
    }

    func saveBalance(_ reading: BalanceReading) throws {
        guard reading.isValid else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(reading).write(to: balanceFile(reading.provider), options: .atomic)
    }

    func removeBalance(_ provider: BalanceProvider) {
        try? FileManager.default.removeItem(at: balanceFile(provider))
    }
}

enum QuotaFormatting {
    static func relativeAge(_ date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "刚更新" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)分钟前" }
        if minutes < 1_440 { return "\(minutes / 60)小时前" }
        return "\(minutes / 1_440)天前"
    }

    static func compactAge(_ date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "刚刚" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m前" }
        if minutes < 1_440 { return "\(minutes / 60)h前" }
        return "\(minutes / 1_440)d前"
    }
}

struct PanelSettings: Codable, Equatable {
    var enabledProviders: Set<Provider>
    var showMenuBarBadge: Bool
    var notificationsEnabled: Bool
    var lowQuotaThreshold: Int
    var notifyOnReset: Bool

    static let `default` = Self(
        enabledProviders: Set(Provider.allCases),
        showMenuBarBadge: true,
        notificationsEnabled: true,
        lowQuotaThreshold: 15,
        notifyOnReset: true
    )

    init(
        enabledProviders: Set<Provider> = Set(Provider.allCases),
        showMenuBarBadge: Bool = true,
        notificationsEnabled: Bool = true,
        lowQuotaThreshold: Int = 15,
        notifyOnReset: Bool = true
    ) {
        self.enabledProviders = enabledProviders.isEmpty ? Set(Provider.allCases) : enabledProviders
        self.showMenuBarBadge = showMenuBarBadge
        self.notificationsEnabled = notificationsEnabled
        self.lowQuotaThreshold = min(max(lowQuotaThreshold, 5), 50)
        self.notifyOnReset = notifyOnReset
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedProviders = try container.decodeIfPresent(Set<Provider>.self, forKey: .enabledProviders) ?? Set(Provider.allCases)
        self.init(
            enabledProviders: decodedProviders,
            showMenuBarBadge: try container.decodeIfPresent(Bool.self, forKey: .showMenuBarBadge) ?? true,
            notificationsEnabled: try container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true,
            lowQuotaThreshold: try container.decodeIfPresent(Int.self, forKey: .lowQuotaThreshold) ?? 15,
            notifyOnReset: try container.decodeIfPresent(Bool.self, forKey: .notifyOnReset) ?? true
        )
    }

    var activeProviders: [Provider] {
        Provider.allCases.filter { enabledProviders.contains($0) }
    }

    func isEnabled(_ provider: Provider) -> Bool {
        enabledProviders.contains(provider)
    }
}

struct PanelSettingsStore {
    let fileURL: URL

    static let `default` = Self(
        fileURL: ReadingsStore.realUserHomeDirectory
            .appendingPathComponent("Library/Application Support/Local Quota Panel/settings.json")
    )

    func load() -> PanelSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(PanelSettings.self, from: data) else {
            return .default
        }
        return decoded
    }

    func save(_ settings: PanelSettings) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(settings)
        try data.write(to: fileURL, options: .atomic)
        chmod(fileURL.path, 0o600)
    }
}

struct HistoryPoint: Codable, Equatable {
    let timestamp: TimeInterval
    let provider: Provider
    let window: String
    let remaining: Double
}

struct QuotaHistoryStore {
    let fileURL: URL
    static let retentionSeconds: TimeInterval = 7 * 86_400
    static let throttleSeconds: TimeInterval = 900

    static let `default` = Self(
        fileURL: ReadingsStore.realUserHomeDirectory
            .appendingPathComponent("Library/Application Support/Local Quota Panel/history.jsonl")
    )

    func loadAll(since: Date? = nil, now: Date = Date()) -> [HistoryPoint] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        let cutoff = since?.timeIntervalSince1970 ?? (now.timeIntervalSince1970 - Self.retentionSeconds)
        let upperBound = now.timeIntervalSince1970 + 300
        let decoder = JSONDecoder()
        return text
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> HistoryPoint? in
                guard let data = line.data(using: .utf8),
                      let point = try? decoder.decode(HistoryPoint.self, from: data),
                      point.remaining.isFinite, (0...100).contains(point.remaining),
                      point.timestamp >= cutoff, point.timestamp <= upperBound else { return nil }
                return point
            }
            .sorted { $0.timestamp < $1.timestamp }
    }

    func series(for provider: Provider, since: Date, now: Date = Date()) -> [(window: String, points: [HistoryPoint])] {
        let filtered = loadAll(since: since, now: now).filter { $0.provider == provider }
        var order: [String] = []
        var grouped: [String: [HistoryPoint]] = [:]
        for point in filtered {
            if grouped[point.window] == nil {
                order.append(point.window)
            }
            grouped[point.window, default: []].append(point)
        }
        return order.compactMap { key in
            guard let pts = grouped[key], !pts.isEmpty else { return nil }
            return (window: key, points: pts)
        }
    }

    @discardableResult
    func record(_ reading: QuotaReading, now: Date = Date()) -> Bool {
        guard reading.status == .ok else { return false }
        let candidateWindows = reading.windows.filter { !$0.isUnlimited }
        guard !candidateWindows.isEmpty else { return false }

        let cutoff = now.timeIntervalSince1970 - Self.retentionSeconds
        var points = loadAll(since: Date(timeIntervalSince1970: cutoff), now: now)
        let sampleTime = (reading.date ?? now).timeIntervalSince1970
        guard sampleTime >= cutoff, sampleTime <= now.timeIntervalSince1970 + 300 else { return false }

        var added = false
        for window in candidateWindows {
            let previous = points.last(where: { $0.provider == reading.provider && $0.window == window.label })
            let shouldAppend: Bool
            if let previous {
                let delta = abs(window.remaining - previous.remaining)
                let elapsed = sampleTime - previous.timestamp
                shouldAppend = delta >= 0.5 || elapsed >= Self.throttleSeconds
            } else {
                shouldAppend = true
            }
            if shouldAppend {
                points.append(HistoryPoint(
                    timestamp: sampleTime,
                    provider: reading.provider,
                    window: window.label,
                    remaining: (window.remaining * 100).rounded() / 100
                ))
                added = true
            }
        }
        guard added else { return false }

        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        let encoder = JSONEncoder()
        let lines = sorted.compactMap { point -> String? in
            guard let data = try? encoder.encode(point) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        let body = lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try body.write(to: fileURL, atomically: true, encoding: .utf8)
            chmod(fileURL.path, 0o600)
            return true
        } catch {
            return false
        }
    }
}

struct WindowAlertRecord: Codable, Equatable {
    var lastRemaining: Double
    var lastResetAt: String?
    var lowAlertSentForCycle: Bool
}

struct QuotaAlertState: Codable, Equatable {
    var windows: [String: WindowAlertRecord] = [:]
    var balanceLowSent: [String: Bool] = [:]
}

struct QuotaAlertEvent: Equatable {
    let id: String
    let title: String
    let body: String
}

enum QuotaAlertEvaluator {
    static func evaluateQuota(
        reading: QuotaReading,
        settings: PanelSettings,
        state: inout QuotaAlertState,
        now: Date = Date()
    ) -> [QuotaAlertEvent] {
        guard reading.status == .ok, settings.isEnabled(reading.provider) else { return [] }
        let threshold = Double(settings.lowQuotaThreshold)
        var events: [QuotaAlertEvent] = []

        for window in reading.windows where !window.isUnlimited {
            let key = "\(reading.provider.rawValue)|\(window.label)"
            guard var record = state.windows[key] else {
                state.windows[key] = WindowAlertRecord(
                    lastRemaining: window.remaining,
                    lastResetAt: window.resetAt,
                    lowAlertSentForCycle: window.remaining <= threshold
                )
                continue
            }

            let resetChanged = window.resetAt != nil && record.lastResetAt != nil && window.resetAt != record.lastResetAt
            if resetChanged || window.remaining >= threshold + 10 {
                record.lowAlertSentForCycle = false
            }

            if settings.notificationsEnabled && settings.notifyOnReset &&
                record.lastRemaining < 80 && window.remaining >= 95 {
                events.append(QuotaAlertEvent(
                    id: "reset-\(reading.provider.rawValue)-\(window.label.hashValue)-\(Int(now.timeIntervalSince1970))",
                    title: "额度已重置：\(reading.provider.name)",
                    body: "\(window.shortDisplayLabel) 已恢复至 \(window.roundedPercent)%，可以继续使用了。"
                ))
                record.lowAlertSentForCycle = false
            } else if settings.notificationsEnabled && window.remaining <= threshold && !record.lowAlertSentForCycle {
                let resetHint = window.fullReset(now: now, observedAt: reading.date).map { "（\($0)）" } ?? ""
                events.append(QuotaAlertEvent(
                    id: "low-\(reading.provider.rawValue)-\(window.label.hashValue)-\(Int(now.timeIntervalSince1970))",
                    title: "额度预警：\(reading.provider.name)",
                    body: "\(window.shortDisplayLabel) 仅剩 \(window.roundedPercent)%\(resetHint)"
                ))
                record.lowAlertSentForCycle = true
            }

            record.lastRemaining = window.remaining
            if let resetAt = window.resetAt {
                record.lastResetAt = resetAt
            }
            state.windows[key] = record
        }
        return events
    }

    static func evaluateBalance(
        reading: BalanceReading,
        settings: PanelSettings,
        state: inout QuotaAlertState,
        now: Date = Date()
    ) -> [QuotaAlertEvent] {
        guard reading.status == .ok, let formatted = reading.formattedAmount else { return [] }
        let key = reading.provider.rawValue
        let wasLow = state.balanceLowSent[key]
        let isLow = reading.isLow

        guard let wasLow else {
            state.balanceLowSent[key] = isLow
            return []
        }

        if !isLow {
            state.balanceLowSent[key] = false
            return []
        }

        if settings.notificationsEnabled && !wasLow {
            state.balanceLowSent[key] = true
            return [QuotaAlertEvent(
                id: "balance-\(key)-\(Int(now.timeIntervalSince1970))",
                title: "余额预警：\(reading.provider.name)",
                body: "当前 API 剩余余额为 \(formatted)，请注意及时充值。"
            )]
        }
        return []
    }
}

struct AlertStateStore {
    let fileURL: URL

    static let `default` = Self(
        fileURL: ReadingsStore.realUserHomeDirectory
            .appendingPathComponent("Library/Application Support/Local Quota Panel/alert-state.json")
    )

    func load() -> QuotaAlertState {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(QuotaAlertState.self, from: data) else {
            return QuotaAlertState()
        }
        return state
    }

    func save(_ state: QuotaAlertState) {
        let directory = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let data = try JSONEncoder().encode(state)
            try data.write(to: fileURL, options: .atomic)
            chmod(fileURL.path, 0o600)
        } catch {}
    }
}
