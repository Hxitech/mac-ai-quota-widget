import Darwin
import Foundation

@main
struct CheckBridge {
    static func main() throws {
        umask(0o077)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("quota-bridge-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ReadingsStore(directory: folder)
        let input = folder.appendingPathComponent("input")
        let output = folder.appendingPathComponent("output")
        let timestamp = ISO8601DateFormatter().string(from: Date())

        func frame(_ object: [String: Any]) throws -> Data {
            let body = try JSONSerialization.data(withJSONObject: object)
            var count = UInt32(body.count)
            return withUnsafeBytes(of: &count) { Data($0) } + body
        }

        func quotaFrame(
            _ provider: String,
            _ label: String,
            _ remaining: Int,
            _ reset: String,
            _ resetAt: String? = nil,
            unlimited: Bool? = nil,
            credits: Double? = nil
        ) throws -> Data {
            var window: [String: Any] = ["label": label, "remaining": remaining, "resetText": reset]
            if let resetAt { window["resetAt"] = resetAt }
            if let unlimited { window["unlimited"] = unlimited }
            var body: [String: Any] = [
                "provider": provider, "observedAt": timestamp, "status": "ok", "detail": "ignored",
                "windows": [window]
            ]
            if let credits { body["credits"] = credits }
            return try frame(body)
        }

        func balanceFrame(_ provider: String, _ currency: String, _ amount: Double) throws -> Data {
            try frame([
                "kind": "balance", "provider": provider, "observedAt": timestamp, "status": "ok",
                "currency": currency, "amount": amount
            ])
        }

        let weeklyResetAt = ISO8601DateFormatter().string(from: Date().addingTimeInterval(2 * 86_400 + 11 * 3_600))
        let frames = try quotaFrame("gemini", "5 小时", 0, "Dec 18", credits: 999)
            + quotaFrame("codex", "每周", 100, "12:00 重置")
            + quotaFrame("minimax", "每周", 100, "2 天 11 小时后", weeklyResetAt, unlimited: true, credits: 18493)
            + quotaFrame("gemini", "5 小时", 101, "18:00")
            + quotaFrame("minimax", "5 小时", 90, "1 小时后", credits: -10)
            + balanceFrame("openai", "USD", 24.60)
            + balanceFrame("deepseek", "CNY", 50.0)
            + balanceFrame("openai", "EUR", 10.0)

        try frames.write(to: input)
        try Data().write(to: output)
        let reader = try FileHandle(forReadingFrom: input)
        let writer = try FileHandle(forWritingTo: output)
        BrowserBridge.serve(input: reader, output: writer, store: store)
        try reader.close()
        try writer.close()

        let actual = store.read(.gemini)
        precondition(actual?.windows.first?.remaining == 0 && actual?.windows.first?.resetText == "Dec 18")
        precondition(actual?.credits == nil, "Non-MiniMax credits must be stripped")
        precondition(actual?.detail == nil && store.read(.codex) == nil)
        let minimax = store.read(.minimax)
        precondition(minimax?.windows.first?.remaining == 100)
        precondition(minimax?.windows.first?.isUnlimited == true)
        precondition(minimax?.windows.first?.valueBadgeText == "无限制")
        precondition(minimax?.credits == 18493 && minimax?.formattedCredits == "18,493 积分")
        let formattedWeekly = minimax?.windows.first?.detailedCompactReset(now: Date(), observedAt: minimax?.date) ?? ""
        precondition(formattedWeekly.contains("/") && formattedWeekly.contains(":") && !formattedWeekly.contains("后"))

        let openai = store.readBalance(.openai)
        precondition(openai?.currency == "USD" && openai?.amount == 24.60)
        precondition(store.readBalance(.deepseek) == nil)

        let attributes = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("gemini.json").path)
        precondition((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        var acknowledgements: [Bool] = []
        var replies = try Data(contentsOf: output)
        while replies.count >= 4 {
            let length = Int(replies.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            precondition(replies.count >= 4 + length)
            let packet = Data(replies.dropFirst(4).prefix(length))
            let object = try JSONSerialization.jsonObject(with: packet) as? [String: Any]
            acknowledgements.append(object?["ok"] as? Bool ?? false)
            replies.removeFirst(4 + length)
        }
        precondition(replies.isEmpty && acknowledgements == [true, false, true, false, false, true, false, false])

        // Verify PanelSettingsStore round-trip
        let settingsStore = PanelSettingsStore(fileURL: folder.appendingPathComponent("settings.json"))
        let customSettings = PanelSettings(
            enabledProviders: [.antigravity, .minimax],
            showMenuBarBadge: false,
            notificationsEnabled: true,
            lowQuotaThreshold: 20,
            notifyOnReset: false
        )
        try settingsStore.save(customSettings)
        precondition(settingsStore.load() == customSettings)

        // Verify QuotaHistoryStore throttling, delta bypass, and 7-day pruning
        let historyStore = QuotaHistoryStore(fileURL: folder.appendingPathComponent("history.jsonl"))
        let now = Date()
        let oldDate = now.addingTimeInterval(-8 * 86_400)
        let oldISO = ISO8601DateFormatter().string(from: oldDate)
        let oldReading = QuotaReading(provider: .codex, observedAt: oldISO, status: .ok, windows: [QuotaWindow(label: "每周", remaining: 80)])
        precondition(historyStore.record(oldReading, now: oldDate) == true)

        let recent1 = now.addingTimeInterval(-1200)
        let recent2 = now.addingTimeInterval(-1100) // < 15 min, delta 0.2 -> throttled
        let recent3 = now.addingTimeInterval(-1000) // < 15 min, delta 5.0 -> recorded
        precondition(historyStore.record(
            QuotaReading(provider: .codex, observedAt: ISO8601DateFormatter().string(from: recent1), status: .ok, windows: [QuotaWindow(label: "每周", remaining: 70)]),
            now: now
        ) == true)
        precondition(historyStore.record(
            QuotaReading(provider: .codex, observedAt: ISO8601DateFormatter().string(from: recent2), status: .ok, windows: [QuotaWindow(label: "每周", remaining: 69.8)]),
            now: now
        ) == false)
        precondition(historyStore.record(
            QuotaReading(provider: .codex, observedAt: ISO8601DateFormatter().string(from: recent3), status: .ok, windows: [QuotaWindow(label: "每周", remaining: 65)]),
            now: now
        ) == true)
        let codexHistory = historyStore.series(for: .codex, since: now.addingTimeInterval(-7 * 86_400), now: now)
        precondition(codexHistory.count == 1 && codexHistory[0].points.map(\.remaining) == [70, 65])

        // Verify QuotaAlertEvaluator: seed -> low -> dedup -> reset
        var alertState = QuotaAlertState()
        let alertSettings = PanelSettings(enabledProviders: Set(Provider.allCases), showMenuBarBadge: true, notificationsEnabled: true, lowQuotaThreshold: 15, notifyOnReset: true)
        let t1 = ISO8601DateFormatter().string(from: now.addingTimeInterval(3600))
        let t2 = ISO8601DateFormatter().string(from: now.addingTimeInterval(7200))
        // Seed at 50% -> no notification
        precondition(QuotaAlertEvaluator.evaluateQuota(
            reading: QuotaReading(provider: .gemini, observedAt: timestamp, status: .ok, windows: [QuotaWindow(label: "5 小时", remaining: 50, resetAt: t1)]),
            settings: alertSettings, state: &alertState, now: now
        ).isEmpty)
        // Drop to 12% -> 1 low notification
        let lowEvents = QuotaAlertEvaluator.evaluateQuota(
            reading: QuotaReading(provider: .gemini, observedAt: timestamp, status: .ok, windows: [QuotaWindow(label: "5 小时", remaining: 12, resetAt: t1)]),
            settings: alertSettings, state: &alertState, now: now
        )
        precondition(lowEvents.count == 1 && lowEvents[0].title.contains("预警"))
        // Still low (10%) in same cycle -> deduplicated
        precondition(QuotaAlertEvaluator.evaluateQuota(
            reading: QuotaReading(provider: .gemini, observedAt: timestamp, status: .ok, windows: [QuotaWindow(label: "5 小时", remaining: 10, resetAt: t1)]),
            settings: alertSettings, state: &alertState, now: now
        ).isEmpty)
        // Reset back to 100% -> 1 reset notification
        let resetEvents = QuotaAlertEvaluator.evaluateQuota(
            reading: QuotaReading(provider: .gemini, observedAt: timestamp, status: .ok, windows: [QuotaWindow(label: "5 小时", remaining: 100, resetAt: t2)]),
            settings: alertSettings, state: &alertState, now: now
        )
        precondition(resetEvents.count == 1 && resetEvents[0].title.contains("已重置"))

        print("Native Messaging, MiniMax credits/unlimited, settings, history, and alert state machine verified")
    }
}
