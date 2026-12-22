import SwiftUI
import Charts

struct ActivitySleepView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var healthStore: HealthStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Activity & Sleep")
                            .font(.title2.weight(.bold))
                        Text("Synced directly from your watch (non-destructive ACK 0x09 keeps data on watch)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Realtime Steps", isOn: Binding(
                        get: { bluetooth.realtimeStepsActive },
                        set: { bluetooth.setRealtimeSteps($0) }
                    ))
                    .toggleStyle(.switch)
                    .disabled(bluetooth.zeppAuthState != .authenticated)

                    Button {
                        bluetooth.syncSingleHealthKind(.activity, daysBack: 14)
                    } label: {
                        Label("Sync Activity", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(bluetooth.zeppAuthState != .authenticated || bluetooth.isSyncingHealth)
                }

                // Steps summary + hourly chart
                DashboardCard(tint: AppTheme.steps) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Steps Today")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(healthStore.displayedStepsToday.map { $0.formatted() } ?? "—")
                                    .font(.system(size: 38, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(AppTheme.steps)
                            }
                            Spacer()
                            MetricRing(
                                progress: Double(healthStore.displayedStepsToday ?? 0) / 10000.0,
                                color: AppTheme.steps,
                                size: 70,
                                centerText: "\(min(100, (healthStore.displayedStepsToday ?? 0) / 100))%"
                            )
                        }
                        let hourly = healthStore.todayHourlySteps
                        if hourly.allSatisfy({ $0.steps == 0 }) {
                            Text("No hourly step samples yet — tap Sync Activity once authenticated.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 160)
                        } else {
                            Chart(hourly, id: \.hour) { item in
                                BarMark(
                                    x: .value("Hour", item.hour),
                                    y: .value("Steps", item.steps)
                                )
                                .foregroundStyle(AppTheme.steps.gradient)
                                .cornerRadius(4)
                            }
                            .frame(height: 190)
                        }
                    }
                }

                // 14-day trend
                DashboardCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Recent Daily Steps")
                            .font(.headline)
                        let daily = healthStore.recentDailySteps
                        if daily.isEmpty {
                            Text("Daily totals will populate after your first activity sync.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 130)
                        } else {
                            Chart(daily, id: \.day) { item in
                                BarMark(
                                    x: .value("Day", item.day, unit: .day),
                                    y: .value("Steps", item.steps)
                                )
                                .foregroundStyle(Color.green.opacity(0.8).gradient)
                                .cornerRadius(5)
                            }
                            .frame(height: 180)
                        }
                    }
                }

                // Sleep Breakdown
                let sleep = healthStore.lastNightSleepBreakdown
                DashboardCard(tint: AppTheme.sleep) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Label("Sleep Breakdown (Last 36h)", systemImage: "bed.double.fill")
                                .font(.headline)
                                .foregroundStyle(AppTheme.sleep)
                            Spacer()
                            Text(sleep.totalMin > 0 ? "\(sleep.totalMin / 60)h \(sleep.totalMin % 60)m" : "—")
                                .font(.title3.weight(.bold))
                                .monospacedDigit()
                        }

                        if sleep.totalMin > 0 {
                            GeometryReader { geo in
                                let total = CGFloat(max(sleep.totalMin, 1))
                                HStack(spacing: 3) {
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(Color.indigo)
                                        .frame(width: geo.size.width * CGFloat(sleep.deepMin) / total)
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(Color.blue.opacity(0.7))
                                        .frame(width: geo.size.width * CGFloat(sleep.lightMin) / total)
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(Color.purple)
                                        .frame(width: geo.size.width * CGFloat(sleep.remMin) / total)
                                }
                            }
                            .frame(height: 18)

                            HStack(spacing: 24) {
                                sleepStat("Deep", minutes: sleep.deepMin, color: .indigo)
                                sleepStat("Light", minutes: sleep.lightMin, color: .blue)
                                sleepStat("REM", minutes: sleep.remMin, color: .purple)
                                Spacer()
                                Text("\(healthStore.archive.sleepSessions.count) session blob(s) archived")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Sync activity & sleep sessions to see your Deep / Light / REM sleep breakdown.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func sleepStat(_ label: String, minutes: Int, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text("\(minutes / 60)h \(minutes % 60)m")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
        }
    }
}
