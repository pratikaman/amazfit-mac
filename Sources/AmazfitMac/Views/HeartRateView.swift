import SwiftUI
import Charts

struct HeartRateView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var store: TelemetryStore
    @EnvironmentObject private var healthStore: HealthStore

    private var samples: [HeartRateSample] { store.archive.heartRateHistory }
    private var avgBPM: Int? {
        guard !samples.isEmpty else { return nil }
        return samples.map(\.bpm).reduce(0, +) / samples.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Heart Rate Monitor", systemImage: "heart.fill")
                            .font(.title2.weight(.bold))
                        Text("Live BLE stream (180D/2A37) + Zepp OS sensor trigger (0x001D) + all-day history")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Measure Once") {
                        bluetooth.setRealtimeHeartRate(true, oneShot: true)
                    }
                    .disabled(bluetooth.zeppAuthState != .authenticated)

                    Button(bluetooth.realtimeHRActive ? "Stop Live" : "Start Live HR") {
                        bluetooth.setRealtimeHeartRate(!bluetooth.realtimeHRActive)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(bluetooth.zeppAuthState != .authenticated)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 14)], spacing: 14) {
                    KPITile(title: "Live BPM", icon: "heart.fill", color: .red, value: bluetooth.liveHeartRate.map { "\($0)" } ?? "—", unit: "BPM", subtitle: bluetooth.realtimeHRActive ? "Streaming…" : "Idle")
                    KPITile(title: "Session Avg", icon: "chart.line.uptrend.xyaxis", color: .orange, value: avgBPM.map { "\($0)" } ?? "—", unit: "BPM", subtitle: "\(samples.count) live readings")
                    KPITile(title: "Resting HR", icon: "moon.zzz.fill", color: .pink, value: healthStore.latestRestingHR.map { "\($0.bpm)" } ?? "—", unit: "BPM", subtitle: healthStore.latestRestingHR.map { $0.timestamp.formatted(date: .abbreviated, time: .omitted) } ?? "Sync health")
                    KPITile(title: "Min / Max", icon: "arrow.up.arrow.down", color: .purple, value: samples.isEmpty ? "—" : "\(samples.map(\.bpm).min()!)/\(samples.map(\.bpm).max()!)", unit: "BPM", subtitle: "Live session")
                }

                DashboardCard(tint: .red) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Live Sensor Stream")
                            .font(.headline)
                        if samples.isEmpty {
                            Text("Click Start Live HR or Measure Once to trigger the optical sensor on your Amazfit GTR 4 New.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 190)
                        } else {
                            Chart(samples.suffix(120)) { sample in
                                LineMark(x: .value("Time", sample.timestamp), y: .value("BPM", sample.bpm))
                                    .foregroundStyle(.red)
                                    .interpolationMethod(.catmullRom)
                                AreaMark(x: .value("Time", sample.timestamp), y: .value("BPM", sample.bpm))
                                    .foregroundStyle(LinearGradient(colors: [.red.opacity(0.28), .red.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .frame(height: 220)
                        }
                    }
                }

                DashboardCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Today's Synced All-Day Heart Rate")
                            .font(.headline)
                        let todayHR = healthStore.todayHeartRateSamples
                        if todayHR.isEmpty {
                            Text("Sync Activity to display your full-day heart rate curve.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 150)
                        } else {
                            Chart(todayHR) { sample in
                                LineMark(x: .value("Time", sample.timestamp), y: .value("BPM", sample.validHeartRate ?? 0))
                                    .foregroundStyle(Color.pink)
                                    .interpolationMethod(.catmullRom)
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .frame(height: 190)
                        }
                    }
                }
            }
            .padding(24)
        }
    }
}
