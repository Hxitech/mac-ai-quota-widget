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

        func quotaFrame(_ provider: String, _ label: String, _ remaining: Int, _ reset: String) throws -> Data {
            try frame([
                "provider": provider, "observedAt": timestamp, "status": "ok", "detail": "ignored",
                "windows": [["label": label, "remaining": remaining, "resetText": reset]]
            ])
        }

        func balanceFrame(_ provider: String, _ currency: String, _ amount: Double) throws -> Data {
            try frame([
                "kind": "balance", "provider": provider, "observedAt": timestamp, "status": "ok",
                "currency": currency, "amount": amount
            ])
        }

        let frames = try quotaFrame("gemini", "5 小时", 0, "Dec 18")
            + quotaFrame("codex", "每周", 100, "12:00 重置")
            + quotaFrame("minimax", "每周", 100, "1 小时后")
            + quotaFrame("gemini", "5 小时", 101, "18:00")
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
        precondition(actual?.detail == nil && store.read(.codex) == nil)
        precondition(store.read(.minimax)?.windows.first?.remaining == 100)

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
        precondition(replies.isEmpty && acknowledgements == [true, false, true, false, true, false, false])
        print("Native Messaging: quota + OpenAI balance boundaries, acknowledgements, and private snapshots verified")
    }
}
