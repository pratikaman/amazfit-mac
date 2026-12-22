import SwiftUI

struct ControlsView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var healthStore: HealthStore

    @State private var newAlarmHour: Int = 7
    @State private var newAlarmMinute: Int = 30
    @State private var newAlarmRepeat: UInt8 = 0x7F // Every day
    @State private var newAlarmSmart: Bool = false

    private var unlocked: Bool { bluetooth.zeppAuthState == .authenticated }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Watch Controls & Alarms")
                            .font(.title2.weight(.bold))
                        Text("Two-way remote control for your Amazfit GTR 4 New over encrypted Zepp OS V2")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(
                        text: unlocked ? "Ready" : "Auth Required",
                        color: unlocked ? .green : .orange,
                        icon: unlocked ? "checkmark.circle.fill" : "lock.fill"
                    )
                }

                // Remote control tiles
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                    DashboardCard(tint: .orange) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Find My Watch", systemImage: "bell.and.waves.left.and.right.fill")
                                .font(.headline)
                                .foregroundStyle(.orange)
                            Text("Vibrate and ring your watch to locate it nearby.")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button(bluetooth.isFindingWatch ? "Stop Ringing" : "Ring Watch") {
                                    bluetooth.setFindWatch(!bluetooth.isFindingWatch)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                                .disabled(!unlocked)
                                Spacer()
                            }
                        }
                    }

                    DashboardCard(tint: .red) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Heart Rate Sensor", systemImage: "heart.fill")
                                .font(.headline)
                                .foregroundStyle(.red)
                            Text(bluetooth.realtimeHRActive ? "Live BPM streaming active" : "Trigger a one-shot measurement or continuous stream.")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button(bluetooth.realtimeHRActive ? "Stop Stream" : "Start Live HR") {
                                    bluetooth.setRealtimeHeartRate(!bluetooth.realtimeHRActive)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.red)
                                .disabled(!unlocked)
                                Button("Measure Once") {
                                    bluetooth.setRealtimeHeartRate(true, oneShot: true)
                                }
                                .disabled(!unlocked)
                            }
                        }
                    }

                    DashboardCard(tint: .green) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Realtime Step Stream", systemImage: "figure.walk")
                                .font(.headline)
                                .foregroundStyle(.green)
                            Text("Receive live step updates as you walk.")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Toggle("Stream live steps", isOn: Binding(
                                    get: { bluetooth.realtimeStepsActive },
                                    set: { bluetooth.setRealtimeSteps($0) }
                                ))
                                .disabled(!unlocked)
                                Spacer()
                                Button("Read Now") { bluetooth.requestStepsNow() }
                                    .disabled(!unlocked)
                            }
                        }
                    }

                    DashboardCard(tint: .purple) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Watch Clock Sync", systemImage: "clock.arrow.2.circlepath")
                                .font(.headline)
                                .foregroundStyle(.purple)
                            Text(bluetooth.clockDriftSeconds.map { "Current drift vs Mac: \(BLEDecoders.formatDrift($0))" } ?? "Sync exact Mac time and timezone.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Sync Time to Mac") {
                                bluetooth.syncWatchTimeToMac()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.purple)
                            .disabled(bluetooth.connectionState != .connected)
                        }
                    }
                }

                // Alarms Manager (Endpoint 0x000F)
                DashboardCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Label("Watch Alarms (Zepp Endpoint 0x000F)", systemImage: "alarm.fill")
                                .font(.headline)
                            Spacer()
                            Button {
                                bluetooth.requestAlarms()
                            } label: {
                                Label("Reload Alarms", systemImage: "arrow.clockwise")
                            }
                            .controlSize(.small)
                            .disabled(!unlocked)
                        }

                        if healthStore.archive.alarms.isEmpty {
                            Text("No alarms loaded yet. Click Reload Alarms to read them from your watch.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(healthStore.archive.alarms) { alarm in
                                HStack(spacing: 14) {
                                    Text(alarm.formattedTime)
                                        .font(.system(.title3, design: .rounded).weight(.bold))
                                        .monospacedDigit()
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(alarm.repeatSummary).font(.caption.weight(.medium))
                                        Text("Slot #\(alarm.position)\(alarm.smartWakeup ? " · Smart wake" : "")")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { alarm.isEnabled },
                                        set: { newVal in
                                            var updated = alarm
                                            updated.isEnabled = newVal
                                            bluetooth.saveAlarm(updated)
                                        }
                                    ))
                                    .labelsHidden()
                                    .disabled(!unlocked)

                                    Button(role: .destructive) {
                                        bluetooth.deleteAlarm(position: alarm.position)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(!unlocked)
                                }
                                .padding(10)
                                .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }

                        Divider()

                        HStack(spacing: 12) {
                            Text("Add Alarm:").font(.subheadline.weight(.medium))
                            Picker("Hour", selection: $newAlarmHour) {
                                ForEach(0..<24, id: \.self) { h in Text(String(format: "%02d", h)).tag(h) }
                            }
                            .frame(width: 72)
                            Text(":")
                            Picker("Min", selection: $newAlarmMinute) {
                                ForEach(0..<60, id: \.self) { m in Text(String(format: "%02d", m)).tag(m) }
                            }
                            .frame(width: 72)
                            Picker("Repeat", selection: $newAlarmRepeat) {
                                Text("Once").tag(UInt8(0x00))
                                Text("Every day").tag(UInt8(0x7F))
                                Text("Weekdays").tag(UInt8(0x1F))
                                Text("Weekends").tag(UInt8(0x60))
                            }
                            .frame(width: 120)
                            Toggle("Smart", isOn: $newAlarmSmart).controlSize(.small)
                            Spacer()
                            Button("Save to Watch") {
                                let used = Set(healthStore.archive.alarms.map(\.position))
                                let nextSlot = (0..<10).first { !used.contains($0) } ?? healthStore.archive.alarms.count
                                bluetooth.saveAlarm(WatchAlarm(
                                    position: nextSlot,
                                    hour: newAlarmHour,
                                    minute: newAlarmMinute,
                                    isEnabled: true,
                                    smartWakeup: newAlarmSmart,
                                    repetitionMask: newAlarmRepeat
                                ))
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!unlocked)
                        }
                    }
                }
            }
            .padding(24)
        }
    }
}
