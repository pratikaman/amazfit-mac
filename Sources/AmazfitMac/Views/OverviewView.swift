import SwiftUI
import Charts

struct OverviewView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var store: TelemetryStore
    @EnvironmentObject private var healthStore: HealthStore
    @Binding var selectedTab: SidebarTab

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroBanner

                if bluetooth.connectionState != .connected {
                    scannerCard
                }

                // 6-card KPI Bento Grid
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                    KPITile(
                        title: "Steps Today",
                        icon: "figure.walk",
                        color: AppTheme.steps,
                        value: healthStore.displayedStepsToday.map { $0.formatted() } ?? "—",
                        unit: "steps",
                        subtitle: bluetooth.realtimeStepsActive ? "Realtime streaming on" : "Tap for hourly activity",
                        onTap: { selectedTab = .activity }
                    )
                    KPITile(
                        title: "Heart Rate",
                        icon: "heart.fill",
                        color: AppTheme.heart,
                        value: (bluetooth.liveHeartRate ?? healthStore.todayHeartRateSamples.last?.validHeartRate).map { "\($0)" } ?? "—",
                        unit: "BPM",
                        subtitle: bluetooth.realtimeHRActive ? "Live stream active" : (healthStore.latestRestingHR.map { "Resting \($0.bpm) BPM" } ?? "Tap to measure live"),
                        onTap: { selectedTab = .heartRate }
                    )
                    KPITile(
                        title: "Blood Oxygen",
                        icon: "lungs.fill",
                        color: AppTheme.spo2,
                        value: healthStore.latestSpO2.map { "\($0.value)" } ?? "—",
                        unit: "%",
                        subtitle: healthStore.latestSpO2.map { $0.timestamp.formatted(date: .omitted, time: .shortened) } ?? "Sync to load SpO₂",
                        onTap: { selectedTab = .health }
                    )
                    KPITile(
                        title: "Stress",
                        icon: "brain.head.profile",
                        color: AppTheme.stress,
                        value: healthStore.latestStress.map { "\($0.value)" } ?? "—",
                        unit: "/100",
                        subtitle: healthStore.latestStress?.levelLabel ?? "Sync to load stress",
                        onTap: { selectedTab = .health }
                    )
                    KPITile(
                        title: "Sleep",
                        icon: "bed.double.fill",
                        color: AppTheme.sleep,
                        value: sleepHeadline,
                        unit: "",
                        subtitle: sleepSubtitle,
                        onTap: { selectedTab = .activity }
                    )
                    KPITile(
                        title: "PAI Score",
                        icon: "flame.fill",
                        color: AppTheme.pai,
                        value: healthStore.latestPAI.map { String(format: "%.0f", $0.paiTotal) } ?? "—",
                        unit: "PAI",
                        subtitle: healthStore.latestPAI.map { String(format: "+%.0f today", $0.paiToday) } ?? "Personal Activity Intel.",
                        onTap: { selectedTab = .health }
                    )
                }

                // Mid row: Today's Hourly Steps + Watch Quick Actions
                HStack(alignment: .top, spacing: 14) {
                    DashboardCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label("Today's Steps by Hour", systemImage: "chart.bar.fill")
                                    .font(.headline)
                                    .foregroundStyle(AppTheme.steps)
                                Spacer()
                                Button("Details") { selectedTab = .activity }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                            }
                            let hourly = healthStore.todayHourlySteps
                            if hourly.allSatisfy({ $0.steps == 0 }) {
                                Text("Sync activity from your watch to visualize hourly steps.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 165)
                            } else {
                                Chart(hourly, id: \.hour) { item in
                                    BarMark(
                                        x: .value("Hour", item.hour),
                                        y: .value("Steps", item.steps)
                                    )
                                    .foregroundStyle(AppTheme.steps.gradient)
                                    .cornerRadius(4)
                                }
                                .chartXAxis {
                                    AxisMarks(values: [0, 6, 12, 18, 23]) { val in
                                        AxisValueLabel {
                                            if let h = val.as(Int.self) { Text("\(h):00") }
                                        }
                                    }
                                }
                                .frame(height: 165)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    DashboardCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Quick Actions", systemImage: "bolt.fill")
                                .font(.headline)
                                .foregroundStyle(.orange)

                            quickActionButton(
                                title: bluetooth.isSyncingHealth ? "Syncing…" : "Sync All Health Data",
                                subtitle: "Non-destructive (keeps data on watch)",
                                icon: "arrow.triangle.2.circlepath",
                                color: .blue,
                                disabled: bluetooth.zeppAuthState != .authenticated || bluetooth.isSyncingHealth
                            ) { bluetooth.syncAllHealthData(daysBack: 7) }

                            quickActionButton(
                                title: bluetooth.realtimeHRActive ? "Stop Live Heart Rate" : "Measure Live Heart Rate",
                                subtitle: "Streams live BPM from watch sensor",
                                icon: "heart.fill",
                                color: .red,
                                disabled: bluetooth.zeppAuthState != .authenticated
                            ) { bluetooth.setRealtimeHeartRate(!bluetooth.realtimeHRActive) }

                            quickActionButton(
                                title: bluetooth.isFindingWatch ? "Stop Ringing Watch" : "Find My Watch",
                                subtitle: "Vibrate & ring Amazfit GTR 4 New",
                                icon: "bell.and.waves.left.and.right.fill",
                                color: .orange,
                                disabled: bluetooth.zeppAuthState != .authenticated
                            ) { bluetooth.setFindWatch(!bluetooth.isFindingWatch) }

                            quickActionButton(
                                title: "Sync Watch Clock to Mac",
                                subtitle: bluetooth.clockDriftSeconds.map { "Drift: \(BLEDecoders.formatDrift($0))" } ?? "Match exact Mac time",
                                icon: "clock.arrow.2.circlepath",
                                color: .purple,
                                disabled: bluetooth.connectionState != .connected
                            ) { bluetooth.syncWatchTimeToMac() }
                        }
                    }
                    .frame(width: 310)
                }

                // Recent activity log
                DashboardCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Live Protocol Log", systemImage: "terminal")
                                .font(.headline)
                            Spacer()
                            Button("All Logs") { selectedTab = .telemetry }
                                .buttonStyle(.borderless)
                                .font(.caption)
                        }
                        if store.archive.logs.isEmpty {
                            Text("Protocol events will appear here automatically.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(store.archive.logs.prefix(6)) { entry in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(entry.timestamp, style: .time)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 64, alignment: .leading)
                                    Text(entry.category)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(entry.isError ? .red : .accentColor)
                                        .frame(width: 58, alignment: .leading)
                                    Text(entry.message)
                                        .font(.caption)
                                        .foregroundStyle(entry.isError ? .red : .primary)
                                        .lineLimit(2)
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

    private var heroBanner: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: heroColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )

            HStack(spacing: 20) {
                MetricRing(
                    progress: Double(bluetooth.batteryLevel ?? 0) / 100.0,
                    color: bluetooth.isCharging ? .yellow : .green,
                    lineWidth: 9,
                    size: 78,
                    centerText: bluetooth.batteryLevel.map { "\($0)%" } ?? "—"
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text(bluetooth.connectedName ?? bluetooth.deviceInfo.modelName)
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                        StatusPill(
                            text: bluetooth.zeppAuthState == .authenticated ? "Zepp OS Unlocked" : bluetooth.connectionState.rawValue,
                            color: bluetooth.zeppAuthState == .authenticated ? .green : (bluetooth.connectionState == .connected ? .blue : .secondary),
                            icon: bluetooth.zeppAuthState == .authenticated ? "lock.open.fill" : nil
                        )
                        if bluetooth.isCharging {
                            StatusPill(text: "Charging", color: .yellow, icon: "bolt.fill")
                        }
                    }
                    Text(bluetooth.statusMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        if let fw = bluetooth.deviceInfo.softwareRevision {
                            Label("FW \(fw)", systemImage: "cpu")
                        }
                        if let rssi = bluetooth.currentRSSI {
                            Label("\(rssi) dBm", systemImage: "wifi")
                        }
                        if !healthStore.archive.supportedEndpoints.isEmpty {
                            Label("\(healthStore.archive.supportedEndpoints.count) Zepp services", systemImage: "sparkles")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 8) {
                    Toggle("Auto-connect", isOn: $bluetooth.autoConnectEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    if bluetooth.connectionState == .connected && bluetooth.zeppAuthState != .authenticated && bluetooth.authKeyLoaded {
                        Button("Authenticate Now") {
                            bluetooth.startZeppAuthentication()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
            .padding(22)
        }
    }

    private var scannerCard: some View {
        DashboardCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Nearby Watches", systemImage: "dot.radiowaves.left.and.right")
                        .font(.headline)
                    Spacer()
                    Toggle("Show all BLE", isOn: $bluetooth.showAllDevicesInScan)
                        .controlSize(.small)
                    Button("Scan Now") { bluetooth.startScan() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }

                let list = bluetooth.showAllDevicesInScan
                    ? bluetooth.discoveredWatches
                    : bluetooth.discoveredWatches.filter(\.isHuami)

                if list.isEmpty {
                    HStack(spacing: 10) {
                        if bluetooth.connectionState == .scanning { ProgressView().controlSize(.small) }
                        Text(bluetooth.connectionState == .scanning
                             ? "Searching for Amazfit GTR 4 New… keep Bluetooth off in iPhone Settings."
                             : "No Amazfit devices visible yet. Click Scan Now to search.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(list) { watch in
                        HStack(spacing: 12) {
                            Image(systemName: watch.isHuami ? "applewatch" : "wave.3.right")
                                .font(.title3)
                                .foregroundStyle(watch.isHuami ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(watch.name).font(.body.weight(.semibold))
                                    if watch.isHuami { StatusPill(text: "Amazfit", color: .green) }
                                    if !watch.isConnectable { StatusPill(text: "Connected elsewhere", color: .orange) }
                                }
                                Text("RSSI \(watch.rssi) dBm")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Connect") { bluetooth.connect(to: watch) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(!watch.isConnectable)
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }

    private func quickActionButton(title: String, subtitle: String, icon: String, color: Color, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 32, height: 32)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(9)
            .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    private var sleepHeadline: String {
        let m = healthStore.lastNightSleepBreakdown.totalMin
        guard m > 0 else { return "—" }
        return "\(m / 60)h \(m % 60)m"
    }

    private var sleepSubtitle: String {
        let b = healthStore.lastNightSleepBreakdown
        guard b.totalMin > 0 else { return bluetooth.lastSleepEventText ?? "Sync to load sleep" }
        return "Deep \(b.deepMin)m · REM \(b.remMin)m"
    }

    private var heroColors: [Color] {
        if bluetooth.zeppAuthState == .authenticated {
            return [Color.green.opacity(0.14), Color.blue.opacity(0.08)]
        }
        return [Color.accentColor.opacity(0.12), Color.purple.opacity(0.05)]
    }
}
