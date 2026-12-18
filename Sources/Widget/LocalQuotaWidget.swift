import SwiftUI
import WidgetKit

struct QuotaTimelineEntry: TimelineEntry {
    let date: Date
    let readings: [Provider: QuotaReading]
    let balances: [BalanceProvider: BalanceReading]
    let settings: PanelSettings
    let isPlaceholder: Bool

    var latestUpdateDate: Date? {
        let qDates = settings.activeProviders.compactMap { readings[$0]?.date }
        let bDates = balances.values.compactMap(\.date)
        return (qDates + bDates).max()
    }

    var connectedCount: Int {
        settings.activeProviders.filter { readings[$0]?.status == .ok }.count
    }

    static func sample(at date: Date = .now) -> QuotaTimelineEntry {
        let iso = ISO8601DateFormatter().string(from: date)
        let soon = ISO8601DateFormatter().string(from: date.addingTimeInterval(3 * 3600))
        let week = ISO8601DateFormatter().string(from: date.addingTimeInterval(5 * 86_400))
        return QuotaTimelineEntry(
            date: date,
            readings: [
                .antigravity: QuotaReading(
                    provider: .antigravity, observedAt: iso, status: .ok,
                    windows: [
                        QuotaWindow(label: "Gemini · 5 小时", remaining: 80, resetAt: soon, resetText: nil),
                        QuotaWindow(label: "Gemini · 每周", remaining: 89, resetAt: week, resetText: nil),
                        QuotaWindow(label: "Claude 与 GPT · 5 小时", remaining: 100, resetAt: soon, resetText: nil),
                        QuotaWindow(label: "Claude 与 GPT · 每周", remaining: 100, resetAt: week, resetText: nil)
                    ],
                    detail: nil
                ),
                .gemini: QuotaReading(
                    provider: .gemini, observedAt: iso, status: .ok,
                    windows: [
                        QuotaWindow(label: "5 小时", remaining: 72, resetAt: soon, resetText: nil),
                        QuotaWindow(label: "每周", remaining: 94, resetAt: week, resetText: nil)
                    ],
                    detail: nil
                ),
                .codex: QuotaReading(
                    provider: .codex, observedAt: iso, status: .ok,
                    windows: [
                        QuotaWindow(label: "每周", remaining: 48, resetAt: week, resetText: nil)
                    ],
                    detail: nil
                ),
                .minimax: QuotaReading(
                    provider: .minimax, observedAt: iso, status: .ok,
                    windows: [
                        QuotaWindow(label: "5 小时", remaining: 86, resetAt: soon, resetText: nil),
                        QuotaWindow(label: "每周", remaining: 100, resetAt: week, resetText: nil, unlimited: true)
                    ],
                    detail: nil,
                    credits: 18493
                )
            ],
            balances: [
                .deepseek: BalanceReading(
                    provider: .deepseek, observedAt: iso, status: .ok,
                    currency: "CNY", amount: 48.50, grantedAmount: 10.0, toppedUpAmount: 38.50, detail: nil
                ),
                .openai: BalanceReading(
                    provider: .openai, observedAt: iso, status: .ok,
                    currency: "USD", amount: 24.60, grantedAmount: nil, toppedUpAmount: nil, detail: nil
                )
            ],
            settings: .default,
            isPlaceholder: true
        )
    }
}

struct QuotaTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuotaTimelineEntry {
        .sample()
    }

    func getSnapshot(in context: Context, completion: @escaping (QuotaTimelineEntry) -> Void) {
        let real = ReadingsStore.default.readAll()
        let balances = ReadingsStore.default.readAllBalances()
        let settings = PanelSettingsStore.default.load()
        if context.isPreview && real.isEmpty && balances.isEmpty {
            completion(.sample())
        } else {
            completion(QuotaTimelineEntry(date: .now, readings: real, balances: balances, settings: settings, isPlaceholder: false))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaTimelineEntry>) -> Void) {
        let now = Date()
        let real = ReadingsStore.default.readAll()
        let balances = ReadingsStore.default.readAllBalances()
        let settings = PanelSettingsStore.default.load()
        let entry = QuotaTimelineEntry(date: now, readings: real, balances: balances, settings: settings, isPlaceholder: false)
        let next = Calendar.current.date(byAdding: .minute, value: 5, to: now) ?? now.addingTimeInterval(300)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

/// Crisp micro-badge for reset time (e.g. "🕒 02:19" or "🕒 12/18").
private struct ResetBadge: View {
    let text: String
    var fontSize: CGFloat = 8.5

    var body: some View {
        HStack(spacing: 1.5) {
            Image(systemName: "clock")
                .font(.system(size: max(6.0, fontSize - 1.8), weight: .semibold))
            Text(text)
                .font(.system(size: fontSize, weight: .medium, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }
}

/// Compact bottom API balance bar shared by Medium and Large desktop widgets.
private struct WidgetBalanceBar: View {
    let balances: [BalanceProvider: BalanceReading]
    let now: Date
    let compact: Bool

    var body: some View {
        HStack(spacing: 0) {
            balanceSegment(.deepseek)
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(width: 1, height: compact ? 11 : 18)
                .padding(.horizontal, compact ? 6 : 10)
            balanceSegment(.openai)
        }
        .padding(.horizontal, compact ? 9 : 11)
        .padding(.vertical, compact ? 4.5 : 7)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: compact ? 9 : 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: compact ? 9 : 13, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.7)
        }
    }

    private func balanceSegment(_ provider: BalanceProvider) -> some View {
        let reading = balances[provider]
        let valueText = displayValue(for: provider, reading: reading)
        let isOK = reading?.status == .ok && reading?.formattedAmount != nil

        return Link(destination: provider.deepLinkURL) {
            HStack(spacing: 4) {
                Circle()
                    .fill(QuotaTheme.balanceAccent(for: provider).opacity(isOK ? 1.0 : 0.45))
                    .frame(width: compact ? 5.5 : 6.5, height: compact ? 5.5 : 6.5)
                    .widgetAccentable()

                Text(provider.name)
                    .font(.system(size: compact ? 9 : 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                if compact {
                    Text(valueText)
                        .font(.system(size: 9.5, weight: isOK ? .bold : .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isOK ? QuotaTheme.balanceValueColor(for: reading) : Color.secondary.opacity(0.65))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                } else {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(valueText)
                            .font(.system(size: 11, weight: isOK ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isOK ? QuotaTheme.balanceValueColor(for: reading) : Color.secondary.opacity(0.65))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if let sub = largeSublabel(provider: provider, reading: reading) {
                            Text(sub)
                                .font(.system(size: 8, design: .rounded))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func displayValue(for provider: BalanceProvider, reading: BalanceReading?) -> String {
        if let formatted = reading?.formattedAmount { return formatted }
        if let status = reading?.status {
            switch status {
            case .loginRequired: return provider == .deepseek ? "Key失效" : "需登录"
            case .error: return "读取失败"
            case .unavailable: return "暂无余额"
            case .ok: break
            }
        }
        return provider == .deepseek ? "配置Key" : "待同步"
    }

    private func largeSublabel(provider: BalanceProvider, reading: BalanceReading?) -> String? {
        guard let reading, reading.status == .ok else { return nil }
        if provider == .deepseek, let granted = reading.grantedAmount, granted > 0 {
            return "含赠 \(reading.currencySymbol)\(String(format: "%.0f", granted))"
        }
        if let date = reading.date {
            return QuotaFormatting.compactAge(date, now: now)
        }
        return nil
    }
}

// MARK: - Main Multi-Size Circular Gauge Dashboard Widget

struct QuotaDashboardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: QuotaTimelineEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallGrid
            case .systemMedium:
                mediumRingRow
            case .systemLarge:
                largeBentoGrid
            default:
                mediumRingRow
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Color.clear
                if renderingMode == .fullColor {
                    LinearGradient(
                        colors: [Color.primary.opacity(0.03), Color.primary.opacity(0.01)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
        }
    }

    // MARK: Small (2x2 Core Rings with Explicit Window Reset)

    private var smallGrid: some View {
        let core = entry.settings.activeProviders
        let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
        return VStack(spacing: 4) {
            HStack {
                Text("AI 额度")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                if let updated = entry.latestUpdateDate {
                    Text(QuotaFormatting.compactAge(updated, now: entry.date))
                        .font(.system(size: 9, design: .rounded))
                        .foregroundStyle(.tertiary)
                }
            }
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(core) { provider in
                    let reading = entry.readings[provider]
                    let primary = reading?.primaryWindow
                    let reset = primary?.compactReset(now: entry.date, observedAt: reading?.date)
                    VStack(spacing: 1.5) {
                        ConcentricQuotaRing(
                            primary: primary,
                            secondary: reading?.secondaryWindow,
                            provider: provider,
                            size: 38,
                            outerLineWidth: 4.2,
                            innerLineWidth: 1.8,
                            isStale: reading?.isStale(now: entry.date) ?? false
                        )
                        .widgetAccentable()
                        Text(provider.shortName)
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(smallResetLine(primary: primary, reset: reset, status: reading?.status))
                            .font(.system(size: 7.5, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
        }
        .widgetURL(URL(string: "localquotapanel://open"))
    }

    private func smallResetLine(primary: QuotaWindow?, reset: String?, status: ReadingStatus?) -> String {
        guard let primary else { return status == .loginRequired ? "需登录" : "待同步" }
        guard let reset else { return "\(primary.compactLabel) 满额" }
        return "\(primary.compactLabel) \(reset)"
    }

    // MARK: Medium (4 Rings on Top + Compact API Balance Bar at Bottom)

    private var mediumRingRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("AI 额度")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                Spacer()
                if let updated = entry.latestUpdateDate {
                    Text(QuotaFormatting.compactAge(updated, now: entry.date))
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Link(destination: URL(string: "localquotapanel://refresh")!) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(3.5)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
            }

            HStack(spacing: 5) {
                ForEach(entry.settings.activeProviders) { provider in
                    mediumRingColumn(provider)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            WidgetBalanceBar(balances: entry.balances, now: entry.date, compact: true)
        }
    }

    private func mediumRingColumn(_ provider: Provider) -> some View {
        let reading = entry.readings[provider]
        let primary = reading?.primaryWindow
        let secondary = reading?.secondaryWindow
        let primaryReset = primary?.compactReset(now: entry.date, observedAt: reading?.date)
        let secondaryReset = secondary?.compactReset(now: entry.date, observedAt: reading?.date)

        return Link(destination: provider.deepLinkURL) {
            VStack(spacing: 2.5) {
                ConcentricQuotaRing(
                    primary: primary,
                    secondary: secondary,
                    provider: provider,
                    size: 42,
                    outerLineWidth: 4.5,
                    innerLineWidth: 1.9,
                    isStale: reading?.isStale(now: entry.date) ?? false
                )
                .widgetAccentable()

                VStack(spacing: 1) {
                    Text(provider.shortName)
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if let primary {
                        HStack(spacing: 2) {
                            Text(primary.compactLabel)
                                .foregroundStyle(.tertiary)
                            Text(primaryReset ?? "未计时")
                                .foregroundStyle(primaryReset != nil ? Color.secondary : Color.secondary.opacity(0.55))
                        }
                        .font(.system(size: 8.0, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                        if let secondary {
                            HStack(spacing: 2) {
                                Text("\(secondary.compactLabel)\(secondary.compactValueText)")
                                    .foregroundStyle(.secondary)
                                if let secondaryReset {
                                    Text(secondaryReset)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .font(.system(size: 7.6, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        } else {
                            Text(primary.shortDisplayLabel)
                                .font(.system(size: 7.6, design: .rounded))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    } else {
                        Text(reading?.status == .loginRequired ? "需登录" : (provider.webURL != nil ? "待同步" : "离线"))
                            .font(.system(size: 8.0, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(" ")
                            .font(.system(size: 7.6))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Large (Antigravity Hero + Gemini/Codex + MiniMax + Bottom API Balance Bar)

    private var largeBentoGrid: some View {
        let gridColumns = [
            GridItem(.flexible(), spacing: 9),
            GridItem(.flexible(), spacing: 9)
        ]
        let rest = [Provider.gemini, .codex, .minimax].filter { entry.settings.isEnabled($0) }

        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("AI 额度仪表盘")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Text("\(entry.connectedCount)/\(entry.settings.activeProviders.count)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                Spacer()
                if let updated = entry.latestUpdateDate {
                    Text(QuotaFormatting.compactAge(updated, now: entry.date))
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Link(destination: URL(string: "localquotapanel://refresh")!) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(4)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
            }

            if entry.settings.isEnabled(.antigravity) {
                largeAntigravityCard
            }

            if rest.count == 3 {
                LazyVGrid(columns: gridColumns, spacing: 9) {
                    ForEach([Provider.gemini, .codex]) { provider in
                        largeProviderCard(provider)
                    }
                }

                largeProviderCard(.minimax)
                    .frame(maxHeight: .infinity)
            } else if rest.count == 2 {
                LazyVGrid(columns: gridColumns, spacing: 9) {
                    ForEach(rest) { provider in
                        largeProviderCard(provider)
                    }
                }
                .frame(maxHeight: .infinity)
            } else if rest.count == 1, let single = rest.first {
                largeProviderCard(single)
                    .frame(maxHeight: .infinity)
            }

            if !entry.settings.isEnabled(.antigravity) || rest.isEmpty {
                Spacer(minLength: 0)
            }

            WidgetBalanceBar(balances: entry.balances, now: entry.date, compact: false)
        }
    }

    private var largeAntigravityCard: some View {
        let reading = entry.readings[.antigravity]
        let isStale = reading?.isStale(now: entry.date) ?? false

        return Link(destination: Provider.antigravity.deepLinkURL) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: Provider.antigravity.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(QuotaTheme.accent(for: .antigravity))
                        .widgetAccentable()
                    Text("Antigravity")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    Text("编程额度")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                HStack(spacing: 8) {
                    heroHalf(
                        title: "Gemini",
                        primary: reading?.primaryWindow,
                        secondary: reading?.secondaryWindow,
                        observedAt: reading?.date,
                        thirdParty: false,
                        isStale: isStale
                    )
                    Rectangle()
                        .fill(Color.primary.opacity(0.09))
                        .frame(width: 1, height: 42)
                    heroHalf(
                        title: "Claude / GPT",
                        primary: reading?.antigravityThirdPartyPrimary,
                        secondary: reading?.antigravityThirdPartySecondary,
                        observedAt: reading?.date,
                        thirdParty: true,
                        isStale: isStale
                    )
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
            }
        }
    }

    private func heroHalf(
        title: String,
        primary: QuotaWindow?,
        secondary: QuotaWindow?,
        observedAt: Date?,
        thirdParty: Bool,
        isStale: Bool
    ) -> some View {
        HStack(spacing: 7) {
            ConcentricQuotaRing(
                primary: primary,
                secondary: secondary,
                provider: .antigravity,
                useThirdPartyPalette: thirdParty,
                size: 42,
                outerLineWidth: 4.5,
                innerLineWidth: 1.9,
                isStale: isStale
            )
            .widgetAccentable()

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let primary {
                    windowLine(primary, observedAt: observedAt, emphasize: true)
                    if let secondary {
                        windowLine(secondary, observedAt: observedAt, emphasize: false)
                    }
                } else {
                    Text("等待读取")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func largeProviderCard(_ provider: Provider) -> some View {
        let reading = entry.readings[provider]
        let primary = reading?.primaryWindow
        let secondary = reading?.secondaryWindow

        return Link(destination: provider.deepLinkURL) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: provider.symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(QuotaTheme.accent(for: provider))
                        .widgetAccentable()
                    Text(provider.name)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if provider == .minimax, let creditsText = reading?.formattedCredits {
                        Text(creditsText)
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(Color.orange.opacity(0.13), in: Capsule())
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if provider.webURL != nil && primary == nil {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }

                HStack(spacing: 8) {
                    ConcentricQuotaRing(
                        primary: primary,
                        secondary: secondary,
                        provider: provider,
                        size: 42,
                        outerLineWidth: 4.5,
                        innerLineWidth: 1.9,
                        isStale: reading?.isStale(now: entry.date) ?? false
                    )
                    .widgetAccentable()

                    VStack(alignment: .leading, spacing: 2.5) {
                        if let primary {
                            if let secondary {
                                windowLine(primary, observedAt: reading?.date, emphasize: true, detailed: provider == .minimax)
                                windowLine(secondary, observedAt: reading?.date, emphasize: false, detailed: provider == .minimax)
                            } else {
                                QuotaMetricPill(
                                    label: primary.shortDisplayLabel,
                                    value: primary.valueBadgeText,
                                    tint: .primary
                                )
                                if let reset = primary.detailedCompactReset(now: entry.date, observedAt: reading?.date) {
                                    ResetBadge(text: "\(reset) 重置", fontSize: 8.3)
                                } else {
                                    Text("满额未计时")
                                        .font(.system(size: 8.3, design: .rounded))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        } else {
                            Text(emptyLabel(provider: provider, reading: reading))
                                .font(.system(size: 9.5, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
            }
        }
    }

    private func windowLine(_ window: QuotaWindow, observedAt: Date?, emphasize: Bool, detailed: Bool = false) -> some View {
        let reset = detailed
            ? window.detailedCompactReset(now: entry.date, observedAt: observedAt)
            : window.compactReset(now: entry.date, observedAt: observedAt)
        return HStack(spacing: 3) {
            Text(window.compactLabel)
                .foregroundStyle(.secondary)
            Text(window.valueBadgeText)
                .fontWeight(emphasize ? .semibold : .medium)
                .foregroundStyle(emphasize ? .primary : .secondary)
            if let reset {
                ResetBadge(text: reset, fontSize: 8.0)
            }
        }
        .font(.system(size: 8.6, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }

    private func emptyLabel(provider: Provider, reading: QuotaReading?) -> String {
        if let reading {
            switch reading.status {
            case .loginRequired: return "请登录网页"
            case .error: return "读取失败"
            case .unavailable: return "暂无数据"
            case .ok: return ""
            }
        }
        return provider.webURL != nil ? "点此打开同步" : "等待更新"
    }
}

struct QuotaDashboardWidget: Widget {
    let kind = "LocalQuotaDashboardWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuotaTimelineProvider()) { entry in
            QuotaDashboardWidgetView(entry: entry)
        }
        .configurationDisplayName("AI 额度仪表盘")
        .description("环形仪表盘实时查看 Antigravity、Gemini 网页、Codex、MiniMax 限额及 DeepSeek、OpenAI API 剩余余额。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Dedicated Gemini Dual-Quota Small Widget (Antigravity + Gemini Web)

struct GeminiDualWidgetView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: QuotaTimelineEntry

    var body: some View {
        let coding = entry.readings[.antigravity]
        let web = entry.readings[.gemini]

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(QuotaTheme.accent(for: .gemini))
                    .widgetAccentable()
                Text("Gemini 双额度")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                Spacer()
            }

            HStack(spacing: 8) {
                dualColumn(title: "编程", provider: .antigravity, reading: coding)
                dualColumn(title: "网页", provider: .gemini, reading: web)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .containerBackground(for: .widget) {
            Color.clear
        }
        .widgetURL(Provider.gemini.deepLinkURL)
    }

    private func dualColumn(title: String, provider: Provider, reading: QuotaReading?) -> some View {
        let primary = reading?.primaryWindow
        let secondary = reading?.secondaryWindow
        let primaryReset = primary?.compactReset(now: entry.date, observedAt: reading?.date)
        let secondaryReset = secondary?.compactReset(now: entry.date, observedAt: reading?.date)

        return VStack(spacing: 3) {
            ConcentricQuotaRing(
                primary: primary,
                secondary: secondary,
                provider: provider,
                size: 50,
                outerLineWidth: 5.2,
                innerLineWidth: 2.2,
                isStale: reading?.isStale(now: entry.date) ?? false
            )
            .widgetAccentable()

            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))

            if let primary {
                HStack(spacing: 2) {
                    Text(primary.compactLabel)
                        .foregroundStyle(.tertiary)
                    Text(primaryReset ?? "未计时")
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 8.3, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)

                if let secondary {
                    HStack(spacing: 2) {
                        Text("\(secondary.compactLabel)\(secondary.roundedPercent)%")
                            .foregroundStyle(.secondary)
                        if let secondaryReset {
                            Text(secondaryReset)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                }
            } else {
                Text(provider.webURL != nil ? "待同步" : "离线")
                    .font(.system(size: 8.5, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct GeminiDualWidget: Widget {
    let kind = "LocalQuotaGeminiDualWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuotaTimelineProvider()) { entry in
            GeminiDualWidgetView(entry: entry)
        }
        .configurationDisplayName("Gemini 双额度")
        .description("并排展示 Antigravity 编程额度与 Gemini 网页版额度的 5 小时与每周重置时间。")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct LocalQuotaWidgetBundle: WidgetBundle {
    var body: some Widget {
        QuotaDashboardWidget()
        GeminiDualWidget()
    }
}
