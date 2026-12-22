import SwiftUI
import AppKit

struct MenuBarView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var healthStore: HealthStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle()
                    .fill(bluetooth.zeppAuthState == .authenticated ? .green : (bluetooth.connectionState == .connected ? .blue : .secondary))
                    .frame(width: 8, height: 8)
                Text(bluetooth.connectedName ?? "Amazfit GTR 4 New")
                    .font(.headline)
                Spacer()
                Text(bluetooth.zeppAuthState == .authenticated ? "Unlocked" : bluetooth.connectionState.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(spacing: 14) {
                stat("Battery", bluetooth.batteryLevel.map { "\($0)%" } ?? "—", .green)
                stat("Steps", healthStore.displayedStepsToday.map { $0.formatted() } ?? "—", .blue)
                stat("HR", bluetooth.liveHeartRate.map { "\($0)" } ?? "—", .red)
            }

            Divider()

            HStack(spacing: 8) {
                if bluetooth.connectionState == .connected {
                    Button("Sync") { bluetooth.syncAllHealthData(daysBack: 7) }
                        .buttonStyle(.borderedProminent)
                        .disabled(bluetooth.zeppAuthState != .authenticated || bluetooth.isSyncingHealth)
                    Button(bluetooth.isFindingWatch ? "Stop" : "Find") {
                        bluetooth.setFindWatch(!bluetooth.isFindingWatch)
                    }
                    .disabled(bluetooth.zeppAuthState != .authenticated)
                } else {
                    Button("Connect") { bluetooth.reconnectLastKnown() }
                        .buttonStyle(.borderedProminent)
                }
                Spacer()
                Button("Open") {
                    NSApp.activate(ignoringOtherApps: true)
                    if let window = NSApp.windows.first(where: { $0.title == "Amazfit for Mac" }) {
                        window.makeKeyAndOrderFront(nil)
                    }
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 320)
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
