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

                // Centered crisp rounded percentage (or infinity symbol when unlimited)
                if primary.isUnlimited {
                    Text("∞")
                        .font(.system(size: centerFontSize * 1.15, weight: .bold, design: .rounded))
                        .padding(.horizontal, outerLineWidth + (showInnerRing && secondary != nil ? innerLineWidth + 5 : 3))
                } else {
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
                }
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

struct QuotaSparklineSeries {
    let label: String
    let color: Color
    let points: [HistoryPoint]
}

struct QuotaSparklineView: View {
    let series: [QuotaSparklineSeries]
    let since: Date
    let now: Date

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let height = max(geo.size.height, 1)
            let padY: CGFloat = 4
            let plotHeight = max(height - padY * 2, 1)
            let span = max(now.timeIntervalSince(since), 3600)
            let startTs = since.timeIntervalSince1970

            ZStack {
                ForEach([0.0, 0.5, 1.0], id: \.self) { level in
                    let y = padY + (1 - level) * plotHeight
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: width, y: y))
                    }
                    .stroke(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
                }

                ForEach(Array(series.enumerated()), id: \.offset) { idx, item in
                    let coords = mappedPoints(item.points, startTs: startTs, span: span, width: width, padY: padY, plotHeight: plotHeight)
                    if coords.count >= 2 {
                        if idx == 0 {
                            Path { path in
                                path.move(to: CGPoint(x: coords[0].x, y: padY + plotHeight))
                                for pt in coords { path.addLine(to: pt) }
                                path.addLine(to: CGPoint(x: coords[coords.count - 1].x, y: padY + plotHeight))
                                path.closeSubpath()
                            }
                            .fill(
                                LinearGradient(
                                    colors: [item.color.opacity(0.22), item.color.opacity(0.01)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                        Path { path in
                            path.move(to: coords[0])
                            for pt in coords.dropFirst() { path.addLine(to: pt) }
                        }
                        .stroke(item.color, style: StrokeStyle(lineWidth: idx == 0 ? 1.8 : 1.3, lineCap: .round, lineJoin: .round))
                    } else if let single = coords.first {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: single.y))
                            path.addLine(to: CGPoint(x: width, y: single.y))
                        }
                        .stroke(item.color.opacity(0.35), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
                    }

                    if let last = coords.last {
                        Circle()
                            .fill(item.color)
                            .frame(width: idx == 0 ? 5.5 : 4.5, height: idx == 0 ? 5.5 : 4.5)
                            .position(x: min(max(last.x, 3), width - 3), y: last.y)
                    }
                }
            }
        }
        .frame(height: 54)
    }

    private func mappedPoints(
        _ points: [HistoryPoint],
        startTs: TimeInterval,
        span: TimeInterval,
        width: CGFloat,
        padY: CGFloat,
        plotHeight: CGFloat
    ) -> [CGPoint] {
        points.map { point in
            let xRatio = min(max((point.timestamp - startTs) / span, 0), 1)
            let yRatio = min(max(point.remaining / 100.0, 0), 1)
            return CGPoint(
                x: xRatio * width,
                y: padY + (1 - yRatio) * plotHeight
            )
        }
    }
}
