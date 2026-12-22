import SwiftUI
import Charts
import AppKit
import UniformTypeIdentifiers

struct HealthMetricsView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var healthStore: HealthStore
    @State private var exportMsg: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Health Metrics")
                            .font(.title2.weight(.bold))
                        Text("SpO₂, Stress, PAI, HRV, Resting HR & Workouts pulled over encrypted Zepp OS V2")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let msg = exportMsg {
                        Text(msg).font(.caption).foregroundStyle(.green)
                    }
                    Button { exportCSV() } label: {
                        Label("Export Health CSV", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        bluetooth.syncAllHealthData(daysBack: 14)
                    } label: {
                        Label("Sync All", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(bluetooth.zeppAuthState != .authenticated || bluetooth.isSyncingHealth)
                }

                // SpO2 + Stress
                HStack(alignment: .top, spacing: 14) {
                    DashboardCard(tint: AppTheme.spo2) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Blood Oxygen (SpO₂)", systemImage: "lungs.fill")
                                    .font(.headline)
                                    .foregroundStyle(AppTheme.spo2)
                                Spacer()
                                Text(healthStore.latestSpO2.map { "\($0.value)%" } ?? "—")
                                    .font(.title3.weight(.bold))
                                    .monospacedDigit()
                            }
                            if healthStore.archive.spo2Records.isEmpty {
                                Text("No SpO₂ readings synced yet.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 160)
                            } else {
                                Chart(healthStore.archive.spo2Records.suffix(80)) { r in
                                    PointMark(x: .value("Time", r.timestamp), y: .value("SpO₂", r.value))
                                        .foregroundStyle(AppTheme.spo2)
                                    LineMark(x: .value("Time", r.timestamp), y: .value("SpO₂", r.value))
                                        .foregroundStyle(AppTheme.spo2.opacity(0.6))
                                }
                                .chartYScale(domain: 88...100)
                                .frame(height: 170)
                            }
                        }
                    }

                    DashboardCard(tint: AppTheme.stress) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Stress", systemImage: "brain.head.profile")
                                    .font(.headline)
                                    .foregroundStyle(AppTheme.stress)
                                Spacer()
                                Text(healthStore.latestStress.map { "\($0.value) · \($0.levelLabel)" } ?? "—")
                                    .font(.subheadline.weight(.bold))
                            }
                            if healthStore.archive.stressRecords.isEmpty {
                                Text("No stress samples synced yet.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 160)
                            } else {
                                Chart(healthStore.archive.stressRecords.suffix(120)) { r in
                                    AreaMark(x: .value("Time", r.timestamp), y: .value("Stress", r.value))
                                        .foregroundStyle(AppTheme.stress.opacity(0.22))
                                    LineMark(x: .value("Time", r.timestamp), y: .value("Stress", r.value))
                                        .foregroundStyle(AppTheme.stress)
                                }
                                .chartYScale(domain: 0...100)
                                .frame(height: 170)
                            }
                        }
                    }
                }

                // PAI + HRV + Resting HR
                HStack(alignment: .top, spacing: 14) {
                    DashboardCard(tint: AppTheme.pai) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("PAI Breakdown", systemImage: "flame.fill")
                                .font(.headline)
                                .foregroundStyle(AppTheme.pai)
                            if let pai = healthStore.latestPAI {
                                HStack(spacing: 18) {
                                    MetricRing(
                                        progress: Double(pai.paiTotal) / 100.0,
                                        color: AppTheme.pai,
                                        size: 74,
                                        centerText: String(format: "%.0f", pai.paiTotal)
                                    )
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(String(format: "Today: +%.1f PAI", pai.paiToday)).font(.subheadline.weight(.semibold))
                                        Text(String(format: "Low %.1f (%dm) · Mod %.1f (%dm)", pai.paiLow, pai.timeLow, pai.paiModerate, pai.timeModerate))
                                            .font(.caption).foregroundStyle(.secondary)
                                        Text(String(format: "High %.1f (%dm)", pai.paiHigh, pai.timeHigh))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            } else {
                                Text("No PAI records yet.").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
                    }

                    DashboardCard(tint: AppTheme.hrv) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("HRV", systemImage: "waveform.path.ecg")
                                    .font(.headline)
                                    .foregroundStyle(AppTheme.hrv)
                                Spacer()
                                Text(healthStore.latestHRV.map { "\($0.value) ms" } ?? "—")
                                    .font(.subheadline.weight(.bold)).monospacedDigit()
                            }
                            if healthStore.archive.hrvRecords.isEmpty {
                                Text("No HRV readings yet.").font(.subheadline).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 90)
                            } else {
                                Chart(healthStore.archive.hrvRecords.suffix(60)) { r in
                                    LineMark(x: .value("Time", r.timestamp), y: .value("HRV", r.value))
                                        .foregroundStyle(AppTheme.hrv)
                                    PointMark(x: .value("Time", r.timestamp), y: .value("HRV", r.value))
                                        .foregroundStyle(AppTheme.hrv).symbolSize(14)
                                }
                                .frame(height: 110)
                            }
                        }
                    }

                    DashboardCard(tint: AppTheme.heart) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Resting HR", systemImage: "heart.text.square.fill")
                                    .font(.headline)
                                    .foregroundStyle(AppTheme.heart)
                                Spacer()
                                Text(healthStore.latestRestingHR.map { "\($0.bpm) BPM" } ?? "—")
                                    .font(.subheadline.weight(.bold)).monospacedDigit()
                            }
                            if healthStore.archive.restingHRRecords.isEmpty {
                                Text("No resting HR synced yet.").font(.subheadline).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 90)
                            } else {
                                Chart(healthStore.archive.restingHRRecords.suffix(30)) { r in
                                    BarMark(x: .value("Day", r.timestamp, unit: .day), y: .value("BPM", r.bpm))
                                        .foregroundStyle(AppTheme.heart.opacity(0.75))
                                        .cornerRadius(3)
                                }
                                .chartYScale(domain: .automatic(includesZero: false))
                                .frame(height: 110)
                            }
                        }
                    }
                }

                // Workouts raw summary archive
                DashboardCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Synced Workouts Archive", systemImage: "figure.run")
                                .font(.headline)
                            Spacer()
                            Button("Sync Workouts") { bluetooth.syncSingleHealthKind(.sportsSummaries, daysBack: 30) }
                                .controlSize(.small)
                                .disabled(bluetooth.zeppAuthState != .authenticated || bluetooth.isSyncingHealth)
                        }
                        if healthStore.archive.workouts.isEmpty {
                            Text("No workout summary payloads synced yet.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ForEach(healthStore.archive.workouts.prefix(10)) { w in
                                HStack {
                                    Text(w.timestamp, style: .date).font(.subheadline.weight(.medium))
                                    Text("\(w.rawByteCount) bytes").font(.caption).foregroundStyle(.secondary)
                                    Text("0x\(w.rawHexPreview)…")
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "amazfit-health.csv"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try healthStore.exportHealthCSV().write(to: url, atomically: true, encoding: .utf8)
                exportMsg = "Exported!"
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exportMsg = nil }
            } catch {
                exportMsg = "Failed"
            }
        }
    }
}
