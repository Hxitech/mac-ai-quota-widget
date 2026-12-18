import AppKit
import SwiftUI

struct PopoverDashboardView: View {
    @ObservedObject var model: PanelModel
    let quitAction: () -> Void
    @State private var deepSeekKeyInput = ""

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.45)

            if model.showingSetup {
                setupView
            } else {
                dashboardView
            }
        }
        .frame(width: 380)
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tint)
                Text(model.showingSetup ? "连接与 API 配置" : "AI 额度")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
            }

            if !model.showingSetup {
                if model.refreshing {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                } else if let date = model.latestUpdateDate {
                    Text(QuotaFormatting.relativeAge(date, now: model.now))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if !model.showingSetup {
                Button {
                    model.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .disabled(model.refreshing)
                .help("立即刷新全部本地客户端与 DeepSeek 余额")
            }

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    model.showingSetup.toggle()
                }
            } label: {
                Image(systemName: model.showingSetup ? "xmark.circle.fill" : "slider.horizontal.3")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(model.showingSetup ? "返回仪表盘" : "连接与 API 配置")

            Button(action: quitAction) {
                Image(systemName: "power")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help("退出本机额度面板")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var dashboardView: some View {
        VStack(spacing: 10) {
            AntigravityHeroCard(reading: model.readings[.antigravity], now: model.now)

            LazyVGrid(columns: gridColumns, spacing: 10) {
                ForEach([Provider.gemini, .codex]) { provider in
                    ProviderGaugeCard(
                        provider: provider,
                        reading: model.readings[provider],
                        now: model.now,
                        onOpenWeb: provider.webURL != nil ? { model.openProviderPage(provider) } : nil
                    )
                }
            }

            ProviderGaugeCard(
                provider: .minimax,
                reading: model.readings[.minimax],
                now: model.now,
                onOpenWeb: { model.openProviderPage(.minimax) }
            )

            PopoverBalanceBar(
                balances: model.balances,
                deepSeekConfigured: model.deepSeekKeyConfigured,
                now: model.now,
                onTapDeepSeek: {
                    if model.deepSeekKeyConfigured {
                        model.openBalancePage(.deepseek)
                    } else {
                        withAnimation(.easeInOut(duration: 0.16)) { model.showingSetup = true }
                    }
                },
                onTapOpenAI: { model.openBalancePage(.openai) }
            )

            HStack(spacing: 6) {
                Circle()
                    .fill(model.chromeRegistered ? Color.green : Color.orange)
                    .frame(width: 6, height: 6)
                Text(model.chromeRegistered ? "每 5 分钟自动更新 · 桌面小组件实时同步" : "点击右上角设置以配置网页同步与 API Key")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.top, 1)
        }
        .padding(14)
    }

    private var setupView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                // Section 1: DeepSeek API Balance
                GroupBox {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Label("DeepSeek API 余额", systemImage: "key.fill")
                                .font(.system(size: 12.5, weight: .semibold))
                            Spacer()
                            Label(model.deepSeekKeyConfigured ? "已保存在钥匙串" : "未配置",
                                  systemImage: model.deepSeekKeyConfigured ? "checkmark.circle.fill" : "circle.dashed")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(model.deepSeekKeyConfigured ? .green : .secondary)
                        }

                        Text("使用官方 /user/balance 接口查询余额（不消耗 token），API Key 仅保存在本机 macOS 钥匙串。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            SecureField(model.deepSeekKeyConfigured ? "输入新 Key 以覆盖（sk-...）" : "粘贴 DeepSeek API Key（sk-...）",
                                        text: $deepSeekKeyInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))
                            Button("保存") {
                                model.saveDeepSeekKey(deepSeekKeyInput)
                                deepSeekKeyInput = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(deepSeekKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            if model.deepSeekKeyConfigured {
                                Button("清除") {
                                    model.clearDeepSeekKey()
                                    deepSeekKeyInput = ""
                                }
                                .controlSize(.small)
                            }
                        }

                        if let msg = model.deepSeekStatusMessage {
                            Text(msg)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }

                // Section 2: Chrome Extension for Gemini Web, MiniMax & OpenAI Billing
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("Chrome 网页同步", systemImage: "globe")
                                .font(.system(size: 12.5, weight: .semibold))
                            Spacer()
                            Label(model.chromeRegistered ? "桥接已注册" : "未注册",
                                  systemImage: model.chromeRegistered ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(model.chromeRegistered ? .green : .orange)
                        }
                        Text("支持自动同步 Gemini 网页版、MiniMax 与 OpenAI API Billing 余额。更新扩展后请在 chrome://extensions 点一次刷新图标。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Button("打开扩展目录") { model.revealExtensionFolder() }
                                .controlSize(.small)
                            Button("OpenAI Billing") { model.openBalancePage(.openai) }
                                .controlSize(.small)
                            Button("Gemini") { model.openProviderPage(.gemini) }
                                .controlSize(.small)
                            Button("MiniMax") { model.openProviderPage(.minimax) }
                                .controlSize(.small)
                        }

                        if let msg = model.connectionMessage {
                            Text(msg)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }

                // Section 3: System Preferences
                GroupBox {
                    HStack {
                        Toggle("开机自动在菜单栏运行（保持桌面小组件自动刷新）", isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.toggleLaunchAtLogin($0) }
                        ))
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(4)
                }

                HStack {
                    Button("重新注册 Chrome 桥接") {
                        model.ensureChromeBridgeRegistered(silent: false)
                    }
                    .controlSize(.small)
                    Spacer()
                    Button("完成") {
                        withAnimation(.easeInOut(duration: 0.16)) { model.showingSetup = false }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(14)
        }
        .frame(maxHeight: 430)
    }
}

private struct PopoverBalanceBar: View {
    let balances: [BalanceProvider: BalanceReading]
    let deepSeekConfigured: Bool
    let now: Date
    let onTapDeepSeek: () -> Void
    let onTapOpenAI: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            segment(.deepseek, action: onTapDeepSeek)
            Divider().frame(height: 22).opacity(0.45).padding(.horizontal, 10)
            segment(.openai, action: onTapOpenAI)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        }
    }

    private func segment(_ provider: BalanceProvider, action: @escaping () -> Void) -> some View {
        let reading = balances[provider]
        let isOK = reading?.status == .ok && reading?.formattedAmount != nil

        return Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(QuotaTheme.balanceAccent(for: provider).opacity(isOK ? 1.0 : 0.45))
                    .frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.name)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(subcaption(provider: provider, reading: reading))
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(valueLabel(provider: provider, reading: reading))
                    .font(.system(size: 12.5, weight: isOK ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isOK ? QuotaTheme.balanceValueColor(for: reading) : .secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .help(provider == .deepseek
              ? (deepSeekConfigured ? "打开 DeepSeek 控制台" : "点击配置 DeepSeek API Key")
              : "打开 OpenAI Billing 概览页同步余额")
    }

    private func valueLabel(provider: BalanceProvider, reading: BalanceReading?) -> String {
        if let formatted = reading?.formattedAmount { return formatted }
        if reading?.status == .loginRequired { return provider == .deepseek ? "Key失效" : "需登录" }
        if reading?.status == .error { return "失败" }
        return provider == .deepseek ? (deepSeekConfigured ? "读取中" : "去配置") : "待同步"
    }

    private func subcaption(provider: BalanceProvider, reading: BalanceReading?) -> String {
        if let reading, reading.status == .ok {
            if provider == .deepseek, let granted = reading.grantedAmount, granted > 0 {
                return "含赠 \(reading.currencySymbol)\(String(format: "%.0f", granted))"
            }
            if let date = reading.date {
                return QuotaFormatting.compactAge(date, now: now)
            }
        }
        return provider == .deepseek ? "API 余额" : "Billing 余额"
    }
}

private struct AntigravityHeroCard: View {
    let reading: QuotaReading?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: Provider.antigravity.symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(QuotaTheme.accent(for: .antigravity))
                Text("Antigravity")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                Text("编程额度")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                if let date = reading?.date, reading?.status == .ok {
                    Text(QuotaFormatting.compactAge(date, now: now))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                ringColumn(
                    title: "Gemini",
                    primary: reading?.primaryWindow,
                    secondary: reading?.secondaryWindow,
                    observedAt: reading?.date,
                    thirdParty: false
                )
                Divider().frame(height: 48).opacity(0.4)
                ringColumn(
                    title: "Claude / GPT",
                    primary: reading?.antigravityThirdPartyPrimary,
                    secondary: reading?.antigravityThirdPartySecondary,
                    observedAt: reading?.date,
                    thirdParty: true
                )
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        }
    }

    private func ringColumn(title: String, primary: QuotaWindow?, secondary: QuotaWindow?, observedAt: Date?, thirdParty: Bool) -> some View {
        HStack(spacing: 10) {
            ConcentricQuotaRing(
                primary: primary,
                secondary: secondary,
                provider: .antigravity,
                useThirdPartyPalette: thirdParty,
                size: 52,
                outerLineWidth: 5.5,
                innerLineWidth: 2.5,
                isStale: reading?.isStale(now: now) ?? false
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                if let primary {
                    HStack(spacing: 3.5) {
                        Text(primary.compactLabel)
                            .foregroundStyle(.secondary)
                        Text("\(primary.roundedPercent)%")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                        if let reset = primary.compactReset(now: now, observedAt: observedAt) {
                            HStack(spacing: 1.5) {
                                Image(systemName: "clock")
                                    .font(.system(size: 7.5, weight: .semibold))
                                Text(reset)
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 9.8, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .help(primary.fullReset(now: now, observedAt: observedAt) ?? "")
                }
                if let secondary {
                    HStack(spacing: 3.5) {
                        Text(secondary.compactLabel)
                            .foregroundStyle(.secondary)
                        Text("\(secondary.roundedPercent)%")
                            .fontWeight(.medium)
                            .monospacedDigit()
                        if let reset = secondary.compactReset(now: now, observedAt: observedAt) {
                            HStack(spacing: 1.5) {
                                Image(systemName: "clock")
                                    .font(.system(size: 7.5, weight: .semibold))
                                Text(reset)
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 9.5, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .help(secondary.fullReset(now: now, observedAt: observedAt) ?? "")
                } else if primary == nil {
                    Text("等待读取")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ProviderGaugeCard: View {
    let provider: Provider
    let reading: QuotaReading?
    let now: Date
    let onOpenWeb: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: provider.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(QuotaTheme.accent(for: provider))
                Text(provider.name)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let onOpenWeb {
                    Button(action: onOpenWeb) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("打开\(provider.name)官方用量页")
                }
            }

            HStack(spacing: 10) {
                ConcentricQuotaRing(
                    primary: reading?.primaryWindow,
                    secondary: reading?.secondaryWindow,
                    provider: provider,
                    size: 50,
                    outerLineWidth: 5.2,
                    innerLineWidth: 2.3,
                    isStale: reading?.isStale(now: now) ?? false
                )

                VStack(alignment: .leading, spacing: 3.5) {
                    if let primary = reading?.primaryWindow {
                        if let secondary = reading?.secondaryWindow {
                            HStack(spacing: 3) {
                                Text(primary.compactLabel)
                                    .foregroundStyle(.secondary)
                                Text("\(primary.roundedPercent)%")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.primary)
                                if let reset = primary.compactReset(now: now, observedAt: reading?.date) {
                                    HStack(spacing: 1.5) {
                                        Image(systemName: "clock")
                                            .font(.system(size: 7.5, weight: .semibold))
                                        Text(reset)
                                    }
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .font(.system(size: 9.8, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .help(primary.fullReset(now: now, observedAt: reading?.date) ?? "")

                            HStack(spacing: 3) {
                                Text(secondary.compactLabel)
                                    .foregroundStyle(.secondary)
                                Text("\(secondary.roundedPercent)%")
                                    .fontWeight(.medium)
                                    .foregroundStyle(.secondary)
                                if let reset = secondary.compactReset(now: now, observedAt: reading?.date) {
                                    HStack(spacing: 1.5) {
                                        Image(systemName: "clock")
                                            .font(.system(size: 7.5, weight: .semibold))
                                        Text(reset)
                                    }
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .font(.system(size: 9.3, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .help(secondary.fullReset(now: now, observedAt: reading?.date) ?? "")
                        } else {
                            QuotaMetricPill(
                                label: primary.shortDisplayLabel,
                                value: "\(primary.roundedPercent)%",
                                tint: .primary
                            )
                            if let reset = primary.fullReset(now: now, observedAt: reading?.date) {
                                Text(reset)
                                    .font(.system(size: 9.5, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                        }
                    } else {
                        Text(statusHint)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let onOpenWeb {
                            Button("去同步") { onOpenWeb() }
                                .font(.system(size: 10, weight: .medium))
                                .buttonStyle(.link)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        }
    }

    private var statusHint: String {
        if let reading {
            switch reading.status {
            case .loginRequired: return "请先登录网页"
            case .error: return "读取失败"
            case .unavailable: return "暂无额度数据"
            case .ok: return ""
            }
        }
        return provider.webURL != nil ? "待浏览器同步" : "读取中…"
    }
}
