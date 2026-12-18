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
        return windows.allSatisfy(\.isValid)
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
