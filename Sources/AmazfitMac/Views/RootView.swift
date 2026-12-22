import SwiftUI

struct RootView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var store: TelemetryStore
    @EnvironmentObject private var healthStore: HealthStore
    @State private var selectedTab: SidebarTab = .overview

    private let trackTabs: [SidebarTab] = [.overview, .activity, .health, .heartRate, .workouts]
    private let watchTabs: [SidebarTab] = [.controls, .weather]
    private let systemTabs: [SidebarTab] = [.telemetry, .deviceInfo, .gattExplorer, .authSetup]

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                sidebarWatchCard
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                List(selection: $selectedTab) {
                    Section("Track") {
                        ForEach(trackTabs) { tab in sidebarRow(tab) }
                    }
                    Section("Watch") {
                        ForEach(watchTabs) { tab in sidebarRow(tab) }
                    }
                    Section("System") {
                        ForEach(systemTabs) { tab in sidebarRow(tab) }
                    }
                }
                .listStyle(.sidebar)

                Divider()
                sidebarFooter
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 270)
        } detail: {
            Group {
                switch selectedTab {
                case .overview: OverviewView(selectedTab: $selectedTab)
                case .activity: ActivitySleepView()
                case .health: HealthMetricsView()
                case .heartRate: HeartRateView()
                case .workouts: WorkoutsView()
                case .controls: ControlsView()
                case .weather: WeatherView()
                case .telemetry: TelemetryView()
                case .deviceInfo: DeviceInfoView()
                case .gattExplorer: GATTExplorerView()
                case .authSetup: AuthSetupView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [Color(nsColor: .windowBackgroundColor), Color.accentColor.opacity(0.02)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .toolbar {
                ToolbarItemGroup(placement: .automatic) {
                    if bluetooth.isSyncingHealth {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(bluetooth.syncProgressText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if bluetooth.connectionState == .connected {
                        if bluetooth.zeppAuthState == .authenticated {
                            Button {
                                bluetooth.syncAllHealthData(daysBack: 7)
                            } label: {
                                Label("Sync All", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(bluetooth.isSyncingHealth)
                        }
                        Button {
                            bluetooth.refreshAllData()
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        Button {
                            bluetooth.disconnect()
                        } label: {
                            Label("Disconnect", systemImage: "eject")
                        }
                    } else if bluetooth.connectionState == .scanning || bluetooth.connectionState == .connecting {
                        ProgressView().controlSize(.small)
                        Button("Stop") { bluetooth.stopScan() }
                    } else {
                        Button {
                            bluetooth.startScan()
                        } label: {
                            Label("Connect Watch", systemImage: "dot.radiowaves.left.and.right")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }

    private func sidebarRow(_ tab: SidebarTab) -> some View {
        Label {
            HStack {
                Text(tab.rawValue)
                Spacer()
                if tab == .heartRate, let hr = bluetooth.liveHeartRate {
                    Text("\(hr)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.red)
                } else if tab == .authSetup && bluetooth.zeppAuthState == .authenticated {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
            }
        } icon: {
            Image(systemName: tab.symbol)
                .foregroundStyle(AppTheme.color(forTab: tab))
        }
        .tag(tab)
    }

    private var sidebarWatchCard: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.16))
                    .frame(width: 36, height: 36)
                Image(systemName: bluetooth.zeppAuthState == .authenticated ? "applewatch.radiowaves.left.and.right" : "applewatch")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(statusColor)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(bluetooth.connectedName ?? "Amazfit GTR 4 New")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(statusShortText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let lvl = bluetooth.batteryLevel {
                        Text("· \(lvl)%")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.85))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(statusColor.opacity(0.22), lineWidth: 1))
        )
    }

    private var sidebarFooter: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(bluetooth.zeppAuthState == .authenticated ? .green : (bluetooth.authKeyLoaded ? .blue : .orange))
                .frame(width: 7, height: 7)
            Text(bluetooth.zeppAuthState == .authenticated ? "Zepp OS Unlocked" : (bluetooth.authKeyLoaded ? "Key Ready" : "No Auth Key"))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            if let last = healthStore.archive.lastHealthSyncAt {
                Text(last, style: .time)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var statusColor: Color {
        if bluetooth.zeppAuthState == .authenticated { return .green }
        switch bluetooth.connectionState {
        case .connected: return .blue
        case .scanning, .connecting: return .orange
        case .bluetoothOff, .unauthorized, .error: return .red
        case .idle: return .secondary
        }
    }

    private var statusShortText: String {
        if bluetooth.zeppAuthState == .authenticated { return "Unlocked" }
        if bluetooth.zeppAuthState == .authenticating { return "Auth…" }
        return bluetooth.connectionState.rawValue
    }
}
