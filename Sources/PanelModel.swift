import AppKit
import Security
import ServiceManagement
import SwiftUI
import UserNotifications
import WidgetKit

enum APIKeyStore {
    private static let service = "local.quota.panel.apikeys"

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            return nil
        }
        return value
    }

    static func save(_ secret: String, account: String) throws {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            throw KeychainError.invalidKey
        }
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        if updateStatus != errSecItemNotFound {
            throw KeychainError.osStatus(updateStatus)
        }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError.osStatus(addStatus)
        }
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    enum KeychainError: LocalizedError {
        case invalidKey
        case osStatus(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidKey: "请输入有效的 API Key。"
            case .osStatus(let code): "钥匙串写入失败（状态码 \(code)）。"
            }
        }
    }
}

enum DeepSeekBalanceClient {
    private struct APIResponse: Decodable {
        let is_available: Bool?
        let balance_infos: [BalanceInfo]?
    }

    private struct BalanceInfo: Decodable {
        let currency: String
        let total_balance: String
        let granted_balance: String?
        let topped_up_balance: String?
    }

    static func fetch(apiKey: String) async -> BalanceReading {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        guard let url = URL(string: "https://api.deepseek.com/user/balance") else {
            return BalanceReading(provider: .deepseek, observedAt: nowISO, status: .error,
                                  currency: nil, amount: nil, grantedAmount: nil, toppedUpAmount: nil,
                                  detail: "请求地址无效。")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return BalanceReading(provider: .deepseek, observedAt: nowISO, status: .error,
                                      currency: nil, amount: nil, grantedAmount: nil, toppedUpAmount: nil,
                                      detail: "未收到有效 HTTP 响应。")
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return BalanceReading(provider: .deepseek, observedAt: nowISO, status: .loginRequired,
                                      currency: nil, amount: nil, grantedAmount: nil, toppedUpAmount: nil,
                                      detail: "DeepSeek API Key 无效或已失效。")
            }
            guard (200..<300).contains(http.statusCode) else {
                return BalanceReading(provider: .deepseek, observedAt: nowISO, status: .error,
                                      currency: nil, amount: nil, grantedAmount: nil, toppedUpAmount: nil,
                                      detail: "DeepSeek 接口返回 HTTP \(http.statusCode)。")
            }
            let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
            let infos = (decoded.balance_infos ?? []).compactMap { info -> (String, Double, Double?, Double?)? in
                let curr = info.currency.uppercased()
                guard BalanceReading.allowedCurrencies.contains(curr),
                      let total = Double(info.total_balance) else { return nil }
                return (curr, total, info.granted_balance.flatMap(Double.init), info.topped_up_balance.flatMap(Double.init))
            }
            // Prefer non-zero balance (CNY first if multiple), fallback to CNY or first entry.
            let chosen = infos.first(where: { $0.0 == "CNY" && $0.1 > 0 })
                ?? infos.first(where: { $0.1 > 0 })
                ?? infos.first(where: { $0.0 == "CNY" })
                ?? infos.first
            guard let chosen else {
                return BalanceReading(provider: .deepseek, observedAt: nowISO, status: .unavailable,
                                      currency: nil, amount: nil, grantedAmount: nil, toppedUpAmount: nil,
                                      detail: "DeepSeek 未返回余额明细。")
            }
            return BalanceReading(
                provider: .deepseek,
                observedAt: nowISO,
                status: .ok,
                currency: chosen.0,
                amount: chosen.1,
                grantedAmount: chosen.2,
                toppedUpAmount: chosen.3,
                detail: nil
            )
        } catch {
            return BalanceReading(provider: .deepseek, observedAt: nowISO, status: .error,
                                  currency: nil, amount: nil, grantedAmount: nil, toppedUpAmount: nil,
                                  detail: "无法连接 DeepSeek 余额接口。")
        }
    }
}

enum PanelTab: Hashable {
    case dashboard, trends, setup
}

enum MenuBarSeverity {
    case idle, normal, warning, critical

    var nsColor: NSColor {
        switch self {
        case .idle: .secondaryLabelColor
        case .normal: .systemGreen
        case .warning: .systemOrange
        case .critical: .systemRed
        }
    }
}

struct MenuBarSummary {
    let lowestPercent: Int?
    let severity: MenuBarSeverity
    let tooltip: String
}

@MainActor
final class PanelModel: ObservableObject {
    @Published private(set) var readings: [Provider: QuotaReading] = [:]
    @Published private(set) var balances: [BalanceProvider: BalanceReading] = [:]
    @Published private(set) var refreshing = false
    @Published private(set) var now = Date()
    @Published var activeTab: PanelTab = .dashboard
    @Published var chromeRegistered = false
    @Published var connectionMessage: String?
    @Published var launchAtLogin = false
    @Published var deepSeekKeyConfigured = false
    @Published var deepSeekKeyInput = ""
    @Published var deepSeekStatusMessage: String?
    @Published var settings: PanelSettings = PanelSettingsStore.default.load()
    @Published private(set) var pausedCLIProviders: Set<Provider> = []
    @Published private(set) var historyVersion = 0
    @Published private(set) var notificationPermissionNote: String?

    var showingSetup: Bool {
        get { activeTab == .setup }
        set { activeTab = newValue ? .setup : .dashboard }
    }

    private let localProviders: [Provider] = [.antigravity, .codex]
    private var cliFailureCount: [Provider: Int] = [:]
    private var alertState: QuotaAlertState = AlertStateStore.default.load()
    private var displayTimer: Timer?
    private var refreshTimer: Timer?
    private var distributedObservers: [NSObjectProtocol] = []
    private var wakeObserver: NSObjectProtocol?

    var connectedCount: Int {
        settings.activeProviders.filter { readings[$0]?.status == .ok }.count
    }

    var latestUpdateDate: Date? {
        let quotaDates = settings.activeProviders.compactMap { readings[$0]?.date }
        let balanceDates = balances.values.compactMap(\.date)
        return (quotaDates + balanceDates).max()
    }

    var isInstalledInApplications: Bool {
        Bundle.main.bundleURL.path.hasPrefix("/Applications/")
    }

    var menuBarSummary: MenuBarSummary {
        var percentages: [Int] = []
        var lines: [String] = []
        for provider in settings.activeProviders {
            guard let reading = readings[provider] else { continue }
            if reading.status == .ok {
                let finite = reading.windows.filter { !$0.isUnlimited }
                percentages.append(contentsOf: finite.map(\.roundedPercent))
                let summary = reading.windows.prefix(2).map { "\($0.compactLabel) \($0.valueBadgeText)" }.joined(separator: " / ")
                lines.append("\(provider.shortName): \(summary)")
            } else if pausedCLIProviders.contains(provider) || reading.status == .loginRequired {
                lines.append("\(provider.shortName): 需登录")
            }
        }
        for provider in BalanceProvider.allCases {
            if let formatted = balances[provider]?.formattedAmount {
                lines.append("\(provider.name): \(formatted)")
            }
        }
        let lowest = percentages.min()
        let severity: MenuBarSeverity
        if let lowest {
            if lowest < 10 {
                severity = .critical
            } else if lowest < 20 {
                severity = .warning
            } else {
                severity = .normal
            }
        } else {
            severity = .idle
        }
        let tooltip = lines.isEmpty ? "本机额度面板" : "本机额度面板\n" + lines.joined(separator: "\n")
        return MenuBarSummary(lowestPercent: lowest, severity: severity, tooltip: tooltip)
    }

    func start() {
        settings = PanelSettingsStore.default.load()
        loadCachedReadings()
        seedHistoryAndAlertsFromCache()
        deepSeekKeyConfigured = APIKeyStore.load(account: "deepseek") != nil
        ensureChromeBridgeRegistered(silent: true)
        syncLoginItemState()
        registerObservers()
        if settings.notificationsEnabled {
            requestNotificationPermissionIfNeeded()
        }
        refresh(userInitiated: false)

        displayTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.loadWebReadings() }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(userInitiated: false) }
        }
    }

    private func registerObservers() {
        let dist = DistributedNotificationCenter.default()
        distributedObservers.append(
            dist.addObserver(forName: QuotaNotifications.readingsDidUpdate, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.loadWebReadings()
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
        )
        distributedObservers.append(
            dist.addObserver(forName: QuotaNotifications.refreshRequested, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh(userInitiated: true) }
            }
        )
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                self?.refresh(userInitiated: false)
            }
        }
    }

    private func loadCachedReadings() {
        now = Date()
        for (provider, reading) in ReadingsStore.default.readAll() {
            readings[provider] = reading
        }
        for (provider, balance) in ReadingsStore.default.readAllBalances() {
            balances[provider] = balance
        }
    }

    private func seedHistoryAndAlertsFromCache() {
        var didRecord = false
        for provider in settings.activeProviders {
            guard let reading = readings[provider], reading.status == .ok else { continue }
            if QuotaHistoryStore.default.record(reading, now: now) {
                didRecord = true
            }
            if alertState.windows.isEmpty {
                _ = QuotaAlertEvaluator.evaluateQuota(reading: reading, settings: settings, state: &alertState, now: now)
            }
        }
        for balance in balances.values where balance.status == .ok {
            if alertState.balanceLowSent[balance.provider.rawValue] == nil {
                _ = QuotaAlertEvaluator.evaluateBalance(reading: balance, settings: settings, state: &alertState, now: now)
            }
        }
        AlertStateStore.default.save(alertState)
        if didRecord { historyVersion += 1 }
    }

    func loadWebReadings() {
        now = Date()
        var changed = false
        for provider in [Provider.gemini, .minimax] {
            if let reading = ReadingsStore.default.read(provider),
               readings[provider] != reading {
                readings[provider] = reading
                recordAndEvaluateQuota(reading)
                changed = true
            }
        }
        if let openaiBalance = ReadingsStore.default.readBalance(.openai),
           balances[.openai] != openaiBalance {
            balances[.openai] = openaiBalance
            evaluateAndDeliverBalanceAlerts(openaiBalance)
            changed = true
        }
        if changed {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func refresh(userInitiated: Bool = true) {
        loadWebReadings()
        guard !refreshing else { return }
        guard let script = Bundle.main.url(forResource: "collect", withExtension: "py") else { return }
        if userInitiated {
            pausedCLIProviders.removeAll()
            cliFailureCount.removeAll()
        }
        let targets = localProviders.filter { provider in
            settings.isEnabled(provider) && (userInitiated || !pausedCLIProviders.contains(provider))
        }
        if targets.isEmpty && !settings.activeProviders.isEmpty {
            let dsKey = APIKeyStore.load(account: "deepseek")
            deepSeekKeyConfigured = dsKey != nil
            guard let dsKey else { return }
            refreshing = true
            Task {
                let balance = await DeepSeekBalanceClient.fetch(apiKey: dsKey)
                self.balances[.deepseek] = balance
                try? ReadingsStore.default.saveBalance(balance)
                self.evaluateAndDeliverBalanceAlerts(balance)
                self.refreshing = false
                self.now = Date()
                WidgetCenter.shared.reloadAllTimelines()
            }
            return
        }

        refreshing = true
        let dsKey = APIKeyStore.load(account: "deepseek")
        deepSeekKeyConfigured = dsKey != nil

        Task {
            await withTaskGroup(of: Void.self) { group in
                for provider in targets {
                    group.addTask {
                        let result = await Self.collect(provider, script: script)
                        await MainActor.run {
                            let reading = result ?? QuotaReading(
                                provider: provider,
                                observedAt: ISO8601DateFormatter().string(from: Date()),
                                status: .error,
                                windows: [],
                                detail: "客户端暂时无法返回有效额度。"
                            )
                            self.applyLocalCLIResult(reading, for: provider)
                        }
                    }
                }
                if let dsKey {
                    group.addTask {
                        let balance = await DeepSeekBalanceClient.fetch(apiKey: dsKey)
                        await MainActor.run {
                            self.balances[.deepseek] = balance
                            try? ReadingsStore.default.saveBalance(balance)
                            self.evaluateAndDeliverBalanceAlerts(balance)
                        }
                    }
                }
            }
            refreshing = false
            now = Date()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func applyLocalCLIResult(_ rawReading: QuotaReading, for provider: Provider) {
        var reading = rawReading
        let previousWasOK = readings[provider]?.status == .ok

        switch reading.status {
        case .ok:
            pausedCLIProviders.remove(provider)
            cliFailureCount[provider] = 0
            recordAndEvaluateQuota(reading)
        case .loginRequired:
            pausedCLIProviders.insert(provider)
            cliFailureCount[provider, default: 0] += 1
        case .error:
            let detail = reading.detail ?? ""
            let looksLikeAuthOrTimeout = detail.contains("超时") || detail.contains("登录")
            cliFailureCount[provider, default: 0] += 1
            if looksLikeAuthOrTimeout && (!previousWasOK || cliFailureCount[provider, default: 0] >= 2) {
                pausedCLIProviders.insert(provider)
                reading = QuotaReading(
                    provider: provider,
                    observedAt: reading.observedAt,
                    status: .loginRequired,
                    windows: [],
                    detail: "客户端未登录或授权超时，已暂停后台自动刷新（避免反复弹窗）；登录后点刷新即可恢复。"
                )
            }
        case .unavailable:
            cliFailureCount[provider, default: 0] += 1
            if cliFailureCount[provider, default: 0] >= 2 {
                pausedCLIProviders.insert(provider)
            }
        }

        readings[provider] = reading
        try? ReadingsStore.default.save(reading)
    }

    func historySeries(for provider: Provider) -> [(window: String, points: [HistoryPoint])] {
        let since = now.addingTimeInterval(-7 * 86_400)
        return QuotaHistoryStore.default.series(for: provider, since: since, now: now)
    }

    func setProviderEnabled(_ provider: Provider, _ enabled: Bool) {
        if !enabled && settings.enabledProviders.count <= 1 && settings.isEnabled(provider) {
            return
        }
        if enabled {
            settings.enabledProviders.insert(provider)
        } else {
            settings.enabledProviders.remove(provider)
        }
        persistSettings()
        if enabled && localProviders.contains(provider) {
            pausedCLIProviders.remove(provider)
            cliFailureCount[provider] = 0
            refresh(userInitiated: true)
        }
    }

    func setShowMenuBarBadge(_ enabled: Bool) {
        settings.showMenuBarBadge = enabled
        persistSettings()
    }

    func setNotificationsEnabled(_ enabled: Bool) {
        settings.notificationsEnabled = enabled
        persistSettings()
        if enabled {
            requestNotificationPermissionIfNeeded()
        }
    }

    func setNotifyOnReset(_ enabled: Bool) {
        settings.notifyOnReset = enabled
        persistSettings()
    }

    func setLowQuotaThreshold(_ threshold: Int) {
        settings.lowQuotaThreshold = min(max(threshold, 5), 50)
        persistSettings()
    }

    private func persistSettings() {
        try? PanelSettingsStore.default.save(settings)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func recordAndEvaluateQuota(_ reading: QuotaReading) {
        if QuotaHistoryStore.default.record(reading, now: now) {
            historyVersion += 1
        }
        let events = QuotaAlertEvaluator.evaluateQuota(reading: reading, settings: settings, state: &alertState, now: now)
        AlertStateStore.default.save(alertState)
        deliverAlerts(events)
    }

    private func evaluateAndDeliverBalanceAlerts(_ balance: BalanceReading) {
        let events = QuotaAlertEvaluator.evaluateBalance(reading: balance, settings: settings, state: &alertState, now: now)
        AlertStateStore.default.save(alertState)
        deliverAlerts(events)
    }

    private func requestNotificationPermissionIfNeeded() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            Task { @MainActor in
                self?.notificationPermissionNote = granted ? nil : "请在「系统设置 → 通知」中允许本机额度面板发送通知。"
            }
        }
    }

    private func deliverAlerts(_ events: [QuotaAlertEvent]) {
        guard !events.isEmpty, Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        for event in events {
            let content = UNMutableNotificationContent()
            content.title = event.title
            content.body = event.body
            content.sound = .default
            let request = UNNotificationRequest(identifier: event.id, content: content, trigger: nil)
            center.add(request)
        }
    }

    func saveDeepSeekKey(_ rawKey: String) {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            deepSeekStatusMessage = "请先粘贴 DeepSeek API Key。"
            return
        }
        do {
            try APIKeyStore.save(trimmed, account: "deepseek")
            deepSeekKeyConfigured = true
            deepSeekStatusMessage = "已保存到本机钥匙串，正在查询余额…"
            Task {
                let balance = await DeepSeekBalanceClient.fetch(apiKey: trimmed)
                balances[.deepseek] = balance
                try? ReadingsStore.default.saveBalance(balance)
                evaluateAndDeliverBalanceAlerts(balance)
                now = Date()
                WidgetCenter.shared.reloadAllTimelines()
                if let formatted = balance.formattedAmount {
                    deepSeekStatusMessage = "连接成功，当前余额 \(formatted)。"
                } else {
                    deepSeekStatusMessage = balance.detail ?? "未能读取 DeepSeek 余额。"
                }
            }
        } catch {
            deepSeekStatusMessage = error.localizedDescription
        }
    }

    func clearDeepSeekKey() {
        APIKeyStore.delete(account: "deepseek")
        ReadingsStore.default.removeBalance(.deepseek)
        balances.removeValue(forKey: .deepseek)
        deepSeekKeyConfigured = false
        deepSeekStatusMessage = "已从本机钥匙串移除 DeepSeek API Key。"
        WidgetCenter.shared.reloadAllTimelines()
    }

    func ensureChromeBridgeRegistered(silent: Bool = false) {
        do {
            try ChromeConnection.register()
            chromeRegistered = true
            if !silent {
                connectionMessage = "Chrome 本机桥接已更新。"
            }
        } catch {
            chromeRegistered = ChromeConnection.isRegistered
            if !silent {
                connectionMessage = error.localizedDescription
            }
        }
    }

    func revealExtensionFolder() {
        let folder = ChromeConnection.extensionFolder
        if FileManager.default.fileExists(atPath: folder.path) {
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } else {
            connectionMessage = "未找到「浏览器扩展」目录，请从项目交付目录加载。"
        }
    }

    func openProviderPage(_ provider: Provider) {
        if let url = provider.webURL {
            NSWorkspace.shared.open(url)
        }
    }

    func openBalancePage(_ provider: BalanceProvider) {
        if provider == .deepseek && !deepSeekKeyConfigured {
            showingSetup = true
            return
        }
        NSWorkspace.shared.open(provider.billingURL)
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            syncLoginItemState()
        } catch {
            connectionMessage = "登录项设置失败：\(error.localizedDescription)"
            syncLoginItemState()
        }
    }

    private func syncLoginItemState() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    nonisolated static func collect(_ provider: Provider, script: URL) async -> QuotaReading? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let output = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                process.arguments = [script.path, "--provider", provider.rawValue]
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                do {
                    try process.run()
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    let reading = try JSONDecoder().decode(QuotaReading.self, from: data)
                    continuation.resume(returning: reading.provider == provider && reading.isValid ? reading : nil)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

enum ChromeConnection {
    static var extensionFolder: URL {
        if let bundled = Bundle.main.url(forResource: "浏览器扩展", withExtension: nil),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        return Bundle.main.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("浏览器扩展", isDirectory: true)
    }

    private static var manifestURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts", isDirectory: true)
            .appendingPathComponent(BrowserIdentity.host)
            .appendingPathExtension("json")
    }

    static var isRegistered: Bool {
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let path = manifest["path"] as? String else { return false }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    static func register() throws {
        let fm = FileManager.default
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/LocalQuotaBridge")
        guard fm.isExecutableFile(atPath: helper.path) else { throw ConnectionError.helperMissing }
        let directory = manifestURL.deletingLastPathComponent()
        let origins = [BrowserIdentity.origin]
        if fm.fileExists(atPath: manifestURL.path) {
            let values = try manifestURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any],
                  manifest["name"] as? String == BrowserIdentity.host,
                  manifest["allowed_origins"] as? [String] == origins else { throw ConnectionError.conflict }
        }
        let payload: [String: Any] = [
            "name": BrowserIdentity.host,
            "description": "本机额度面板网页连接",
            "path": helper.path,
            "type": "stdio",
            "allowed_origins": origins
        ]
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let manifest = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        try manifest.write(to: manifestURL, options: .atomic)
    }

    enum ConnectionError: LocalizedError {
        case helperMissing, conflict

        var errorDescription: String? {
            switch self {
            case .helperMissing: "本机接收程序缺失，请重新构建应用。"
            case .conflict: "Chrome 中已有同名连接，原有注册文件已保留。"
            }
        }
    }
}
