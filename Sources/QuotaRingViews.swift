import SwiftUI

enum QuotaTheme {
    static func ringColors(for provider: Provider, remaining: Double) -> [Color] {
        if remaining < 10 {
            return [Color(red: 1.0, green: 0.27, blue: 0.23), Color(red: 1.0, green: 0.42, blue: 0.35)]
        }
        if remaining < 20 {
            return [Color(red: 1.0, green: 0.62, blue: 0.04), Color(red: 1.0, green: 0.78, blue: 0.18)]
        }
        switch provider {
        case .antigravity:
            return [Color(red: 0.16, green: 0.80, blue: 0.96), Color(red: 0.10, green: 0.56, blue: 1.0)]
        case .gemini:
            return [Color(red: 0.48, green: 0.54, blue: 1.0), Color(red: 0.73, green: 0.47, blue: 1.0)]
        case .codex:
            return [Color(red: 0.23, green: 0.55, blue: 1.0), Color(red: 0.38, green: 0.80, blue: 1.0)]
        case .minimax:
            return [Color(red: 1.0, green: 0.48, blue: 0.34), Color(red: 1.0, green: 0.70, blue: 0.28)]
        }
    }

    static func thirdPartyRingColors(remaining: Double) -> [Color] {
        if remaining < 10 {
            return [Color(red: 1.0, green: 0.27, blue: 0.23), Color(red: 1.0, green: 0.42, blue: 0.35)]
        }
        if remaining < 20 {
            return [Color(red: 1.0, green: 0.62, blue: 0.04), Color(red: 1.0, green: 0.78, blue: 0.18)]
        }
        return [Color(red: 0.34, green: 0.82, blue: 0.68), Color(red: 0.24, green: 0.64, blue: 0.94)]
    }

    static func accent(for provider: Provider) -> Color {
        ringColors(for: provider, remaining: 80).first ?? .accentColor
    }

    static func balanceAccent(for provider: BalanceProvider) -> Color {
        switch provider {
        case .deepseek: Color(red: 0.31, green: 0.45, blue: 1.0)
        case .openai: Color(red: 0.08, green: 0.68, blue: 0.52)
        }
    }

    static func balanceValueColor(for reading: BalanceReading?) -> Color {
        guard let reading, reading.status == .ok else { return .secondary }
        if reading.isCritical { return Color(red: 1.0, green: 0.27, blue: 0.23) }
        if reading.isLow { return Color(red: 1.0, green: 0.62, blue: 0.04) }
        return .primary
    }
}

/// Apple Batteries / Activity-style concentric circular quota ring gauge.
struct ConcentricQuotaRing: View {
    let primary: QuotaWindow?
    let secondary: QuotaWindow?
    let provider: Provider
    var useThirdPartyPalette: Bool = false
    var size: CGFloat = 54
    var outerLineWidth: CGFloat = 5.5
    var innerLineWidth: CGFloat = 2.6
    var showInnerRing: Bool = true
    var isStale: Bool = false

    private var primaryGradient: AngularGradient {
        let colors = useThirdPartyPalette
            ? QuotaTheme.thirdPartyRingColors(remaining: primary?.remaining ?? 100)
            : QuotaTheme.ringColors(for: provider, remaining: primary?.remaining ?? 100)
        return AngularGradient(
            gradient: Gradient(colors: [colors[0], colors[1], colors[0]]),
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(360)
        )
    }

    private var secondaryColor: Color {
        let colors = useThirdPartyPalette
            ? QuotaTheme.thirdPartyRingColors(remaining: secondary?.remaining ?? 100)
            : QuotaTheme.ringColors(for: provider, remaining: secondary?.remaining ?? 100)
        return colors[1]
    }

    var body: some View {
        ZStack {
            if let primary {
                // Outer track
                Circle()
                    .stroke(Color.primary.opacity(0.11), lineWidth: outerLineWidth)

                // Outer progress arc
                Circle()
                    .trim(from: 0, to: max(primary.clampedFraction, primary.remaining > 0 ? 0.02 : 0))
                    .stroke(
                        primaryGradient,
                        style: StrokeStyle(lineWidth: outerLineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .opacity(isStale ? 0.55 : 1.0)

                // Optional inner concentric ring for secondary window (e.g. Weekly)
                if showInnerRing, let secondary {
                    let inset = outerLineWidth + 3.0
                    Circle()
                        .inset(by: inset)
                        .stroke(Color.primary.opacity(0.07), lineWidth: innerLineWidth)

                    Circle()
                        .inset(by: inset)
                        .trim(from: 0, to: max(secondary.clampedFraction, secondary.remaining > 0 ? 0.02 : 0))
                        .stroke(
                            secondaryColor.opacity(isStale ? 0.45 : 0.78),
                            style: StrokeStyle(lineWidth: innerLineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                }

                // Centered crisp rounded percentage
                HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                    Text("\(primary.roundedPercent)")
                        .font(.system(size: centerFontSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if size >= 52 {
                        Text("%")
                            .font(.system(size: max(8, centerFontSize * 0.52), weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .minimumScaleFactor(0.65)
                .lineLimit(1)
                .padding(.horizontal, outerLineWidth + (showInnerRing && secondary != nil ? innerLineWidth + 5 : 3))
            } else {
                // Unconnected / awaiting state: subtle dashed ring + muted provider icon
                Circle()
                    .stroke(
                        Color.primary.opacity(0.16),
                        style: StrokeStyle(lineWidth: max(2.5, outerLineWidth * 0.65), lineCap: .round, dash: [4, 4])
                    )
                Image(systemName: provider.symbol)
                    .font(.system(size: size * 0.28, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
    }

    private var centerFontSize: CGFloat {
        if size >= 76 { return 22 }
        if size >= 60 { return 15 }
        if size >= 50 { return 13.5 }
        return 12
    }
}

/// Compact pill showing secondary metric (e.g. "周 89%" or "20:48").
struct QuotaMetricPill: View {
    let label: String
    let value: String
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 3) {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .font(.system(size: 9.5, design: .rounded))
        .lineLimit(1)
    }
}
