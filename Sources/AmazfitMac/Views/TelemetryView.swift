import SwiftUI
import Charts
import AppKit
import UniformTypeIdentifiers

struct TelemetryView: View {
    @EnvironmentObject private var store: TelemetryStore
    @State private var exportNotice: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("History & Signal Telemetry")
                            .font(.title2.weight(.semibold))
                        Text("Stored locally at \(store.storagePath)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if let notice = exportNotice {
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    Button {
                        exportCSV()
                    } label: {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        store.clearHistory()
                    } label: {
                        Label("Clear", systemImage: "trash")
                    }
                }

                chartCard(title: "Battery Level History (%)", isEmpty: store.archive.batteryHistory.isEmpty) {
                    Chart(store.archive.batteryHistory.suffix(200)) { pt in
                        LineMark(
                            x: .value("Time", pt.timestamp),
                            y: .value("Battery", pt.level)
                        )
                        .foregroundStyle(.green)
                        PointMark(
                            x: .value("Time", pt.timestamp),
                            y: .value("Battery", pt.level)
                        )
                        .foregroundStyle(.green)
                        .symbolSize(16)
                    }
                    .chartYScale(domain: 0...100)
                    .frame(height: 190)
                }

                chartCard(title: "Bluetooth Signal Strength (RSSI dBm)", isEmpty: store.archive.rssiHistory.isEmpty) {
                    Chart(store.archive.rssiHistory.suffix(200)) { pt in
                        LineMark(
                            x: .value("Time", pt.timestamp),
                            y: .value("RSSI", pt.rssi)
                        )
                        .foregroundStyle(.blue)
                        .interpolationMethod(.catmullRom)
                        AreaMark(
                            x: .value("Time", pt.timestamp),
                            y: .value("RSSI", pt.rssi)
                        )
                        .foregroundStyle(Color.blue.opacity(0.14))
                    }
                    .chartYScale(domain: -100...(-25))
                    .frame(height: 190)
                }

                chartCard(title: "Watch Clock Drift vs Mac (seconds)", isEmpty: store.archive.clockDriftHistory.isEmpty) {
                    Chart(store.archive.clockDriftHistory.suffix(100)) { pt in
                        RuleMark(y: .value("Zero", 0))
                            .foregroundStyle(.secondary.opacity(0.4))
                            .lineStyle(StrokeStyle(dash: [4, 4]))
                        LineMark(
                            x: .value("Time", pt.timestamp),
                            y: .value("Drift (s)", pt.driftSeconds)
                        )
                        .foregroundStyle(.purple)
                        PointMark(
                            x: .value("Time", pt.timestamp),
                            y: .value("Drift (s)", pt.driftSeconds)
                        )
                        .foregroundStyle(.purple)
                        .symbolSize(20)
                    }
                    .frame(height: 170)
                }

                // Event log table
                VStack(alignment: .leading, spacing: 10) {
                    Text("Connection & Telemetry Log")
                        .font(.headline)
                    if store.archive.logs.isEmpty {
                        Text("No events logged yet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.archive.logs.prefix(40)) { entry in
                            HStack(alignment: .top, spacing: 10) {
                                Text(entry.timestamp, style: .time)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 72, alignment: .leading)
                                Text(entry.category)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(entry.isError ? .red : .accentColor)
                                    .frame(width: 60, alignment: .leading)
                                Text(entry.message)
                                    .font(.caption)
                                    .foregroundStyle(entry.isError ? .red : .primary)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.06), lineWidth: 1))
                )
            }
            .padding(24)
        }
    }

    private func chartCard<Content: View>(title: String, isEmpty: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            if isEmpty {
                Text("Connect your watch to start logging live samples.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 110)
            } else {
                content()
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        )
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "amazfit-telemetry.csv"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.exportCSV().write(to: url, atomically: true, encoding: .utf8)
                exportNotice = "Exported!"
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exportNotice = nil }
            } catch {
                exportNotice = "Export failed"
            }
        }
    }
}
