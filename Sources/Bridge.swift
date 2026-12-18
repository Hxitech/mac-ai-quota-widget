import Darwin
import Foundation

#if !PANEL_TESTS
@main
#endif
struct BrowserBridge {
    private static let maxMessageSize = 16_384
    private static let windowLabels: Set<String> = ["5 小时", "每周", "每月", "每日"]
    private static let resetPattern = #"^[0-9０-９A-Za-z 年月日周今天明后星期一二三四五六七八九十小时时钟分秒重置刷新后:：./+\-，,]{1,70}$"#
    private static let timeWords: Set<String> = [
        "am", "pm", "today", "tomorrow", "reset", "resets", "at", "on", "in", "h", "hr", "hrs", "hour", "hours",
        "m", "min", "mins", "minute", "minutes", "d", "day", "days", "s", "sec", "seconds",
        "mon", "monday", "tue", "tuesday", "wed", "wednesday", "thu", "thursday", "fri", "friday",
        "sat", "saturday", "sun", "sunday", "jan", "january", "feb", "february", "mar", "march", "apr", "april",
        "may", "jun", "june", "jul", "july", "aug", "august", "sep", "sept", "september", "oct", "october",
        "nov", "november", "dec", "december"
    ]

    struct Reply: Encodable {
        let ok: Bool
        let error: String?
    }

    private struct MessageHeader: Decodable {
        let kind: String?
    }

    static func main() {
        guard CommandLine.arguments.dropFirst().first == BrowserIdentity.origin else { exit(1) }
        umask(0o077)
        serve(input: .standardInput, output: .standardOutput, store: .default, notifyHost: true)
    }

    static func serve(input: FileHandle, output: FileHandle, store: ReadingsStore, notifyHost: Bool = false) {
        while let header = read(input, count: 4) {
            let length = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            guard length > 0, length <= maxMessageSize, let message = read(input, count: length) else { return }
            let reply: Reply
            do {
                let envelope = try? JSONDecoder().decode(MessageHeader.self, from: message)
                if envelope?.kind == "balance" {
                    let balance = try validatedBalance(message)
                    try store.saveBalance(balance)
                } else {
                    let reading = try validated(message)
                    try store.save(reading)
                }
                if notifyHost {
                    DistributedNotificationCenter.default().postNotificationName(
                        QuotaNotifications.readingsDidUpdate,
                        object: nil,
                        userInfo: nil,
                        deliverImmediately: true
                    )
                }
                reply = Reply(ok: true, error: nil)
            } catch {
                reply = Reply(ok: false, error: "用量数据格式有误，或本机存储不可写。")
            }
            do {
                let body = try JSONEncoder().encode(reply)
                var length = UInt32(body.count)
                var frame = withUnsafeBytes(of: &length) { Data($0) }
                frame.append(body)
                try output.write(contentsOf: frame)
            } catch {
                return
            }
        }
    }

    private static func read(_ input: FileHandle, count: Int) -> Data? {
        var data = Data()
        while data.count < count {
            guard let next = try? input.read(upToCount: count - data.count), !next.isEmpty else { return nil }
            data.append(next)
        }
        return data
    }

    static func validated(_ message: Data) throws -> QuotaReading {
        let reading = try JSONDecoder().decode(QuotaReading.self, from: message)
        guard reading.isValid, reading.provider.webURL != nil, reading.windows.count <= 4,
              reading.windows.allSatisfy({ windowLabels.contains($0.label) }),
              Set(reading.windows.map(\.label)).count == reading.windows.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let windows = reading.windows.map { window in
            QuotaWindow(label: window.label, remaining: window.remaining,
                        resetAt: window.resetDate.map { ISO8601DateFormatter().string(from: $0) },
                        resetText: window.resetText.flatMap(cleanResetText),
                        unlimited: window.unlimited == true ? true : nil)
        }
        let allowCredits = reading.provider == .minimax && reading.status == .ok
        let normalizedCredits = allowCredits ? reading.credits.map { (($0 * 100).rounded()) / 100 } : nil
        let normalizedGranted = allowCredits ? reading.grantedCredits.map { (($0 * 100).rounded()) / 100 } : nil
        return QuotaReading(provider: reading.provider,
                            observedAt: ISO8601DateFormatter().string(from: reading.date ?? Date()),
                            status: reading.status, windows: windows, detail: nil,
                            credits: normalizedCredits, grantedCredits: normalizedGranted)
    }

    static func validatedBalance(_ message: Data) throws -> BalanceReading {
        let reading = try JSONDecoder().decode(BalanceReading.self, from: message)
        guard reading.isValid, reading.provider.isWebSynced else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let normalizedAmount = reading.amount.map { (($0 * 100).rounded()) / 100 }
        return BalanceReading(
            provider: reading.provider,
            observedAt: ISO8601DateFormatter().string(from: reading.date ?? Date()),
            status: reading.status,
            currency: reading.status == .ok ? reading.currency : nil,
            amount: reading.status == .ok ? normalizedAmount : nil,
            grantedAmount: nil,
            toppedUpAmount: nil,
            detail: nil
        )
    }

    private static func cleanResetText(_ text: String) -> String? {
        guard text.range(of: resetPattern, options: .regularExpression) != nil,
              text.contains(where: \.isNumber) else { return nil }
        let words = text.lowercased().split { !$0.isASCII || !$0.isLetter }
        return words.allSatisfy { timeWords.contains(String($0)) } ? text : nil
    }
}
