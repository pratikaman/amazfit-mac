import SwiftUI

enum AppTheme {
    static let steps = Color.green
    static let heart = Color.red
    static let spo2 = Color.cyan
    static let stress = Color.orange
    static let sleep = Color.indigo
    static let pai = Color.pink
    static let hrv = Color.purple
    static let signal = Color.blue
    static let battery = Color.mint

    static let cardRadius: CGFloat = 16
    static let smallRadius: CGFloat = 10

    static func color(forTab tab: SidebarTab) -> Color {
        switch tab {
        case .overview: return .blue
        case .activity: return steps
        case .health: return spo2
        case .heartRate: return heart
        case .workouts: return .mint
        case .controls: return .orange
        case .weather: return .cyan
        case .telemetry: return .purple
        case .deviceInfo: return .gray
        case .gattExplorer: return .indigo
        case .authSetup: return .teal
        }
    }
}

struct DashboardCard<Content: View>: View {
    var tint: Color? = nil
    var padding: CGFloat = 18
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                            .fill(tint?.opacity(0.045) ?? Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                            .stroke(tint?.opacity(0.18) ?? Color.primary.opacity(0.07), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.045), radius: 8, x: 0, y: 3)
            )
    }
}

struct MetricRing: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 8
    var size: CGFloat = 68
    let centerText: String

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.14), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [color.opacity(0.7), color]),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.55, dampingFraction: 0.8), value: progress)
            Text(centerText)
                .font(.system(size: size * 0.26, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: size, height: size)
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .background(color.opacity(0.13), in: Capsule())
        .overlay(Capsule().stroke(color.opacity(0.24), lineWidth: 0.6))
        .foregroundStyle(color)
    }
}

struct KPITile: View {
    let title: String
    let icon: String
    let color: Color
    let value: String
    let unit: String
    let subtitle: String
    var onTap: (() -> Void)? = nil

    var body: some View {
        DashboardCard(tint: color, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(color)
                        .frame(width: 26, height: 26)
                        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap?() }
    }
}
