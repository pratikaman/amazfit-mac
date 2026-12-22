import SwiftUI
import Charts
import MapKit
import AppKit
import UniformTypeIdentifiers

struct WorkoutsView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var healthStore: HealthStore
    @State private var selectedWorkoutID: UUID?
    @State private var exportNotice: String?

    private var selectedWorkout: WorkoutSummaryRecord? {
        if let id = selectedWorkoutID {
            return healthStore.archive.workouts.first(where: { $0.id == id })
        }
        return healthStore.archive.workouts.last
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Workouts & GPX Tracks")
                            .font(.title2.weight(.bold))
                        Text("Decoded ASN.1 BER TLV workout details (0x06) with GPS map preview & GPX 1.1 export")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let msg = exportNotice {
                        Text(msg).font(.caption).foregroundStyle(.green)
                    }
                    Button {
                        bluetooth.syncSingleHealthKind(.sportsDetails, daysBack: 30)
                    } label: {
                        Label("Fetch GPS Details", systemImage: "location.circle")
                    }
                    .disabled(bluetooth.zeppAuthState != .authenticated || bluetooth.isSyncingHealth)

                    Button {
                        bluetooth.syncSingleHealthKind(.sportsSummaries, daysBack: 30)
                    } label: {
                        Label("Sync Workouts", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(bluetooth.zeppAuthState != .authenticated || bluetooth.isSyncingHealth)
                }

                if healthStore.archive.workouts.isEmpty {
                    DashboardCard {
                        VStack(spacing: 10) {
                            Image(systemName: "figure.run")
                                .font(.system(size: 38))
                                .foregroundStyle(.tertiary)
                            Text("No workouts synced yet")
                                .font(.headline)
                            Text("Tap Sync Workouts to pull workout summaries (0x05) and GPS track details (0x06) from your Amazfit watch.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 200)
                    }
                } else {
                    // Workout selector cards
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(healthStore.archive.workouts.reversed()) { w in
                                let isSelected = (selectedWorkout?.id == w.id)
                                Button {
                                    selectedWorkoutID = w.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(w.timestamp, style: .date)
                                            .font(.subheadline.weight(.semibold))
                                        Text(w.parsedTrack.map { "\($0.gpsPointCount) GPS · \(String(format: "%.2f km", $0.maxDistanceMeters / 1000))" } ?? "\(w.rawByteCount) B summary")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(isSelected ? Color.mint.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
                                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? Color.mint : Color.primary.opacity(0.08), lineWidth: 1))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let w = selectedWorkout {
                        if let track = w.parsedTrack {
                            // Summary KPI row
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                                KPITile(title: "Distance", icon: "ruler", color: .mint, value: String(format: "%.2f", track.maxDistanceMeters / 1000.0), unit: "km", subtitle: "\(track.laps.count) lap(s)")
                                KPITile(title: "GPS Points", icon: "map.fill", color: .blue, value: "\(track.gpsPointCount)", unit: "pts", subtitle: "\(track.points.count) total samples")
                                KPITile(title: "Avg HR", icon: "heart.fill", color: .red, value: track.avgHeartRate.map { "\($0)" } ?? "—", unit: "BPM", subtitle: track.maxHeartRate.map { "Peak \($0) BPM" } ?? "No HR")
                                DashboardCard(tint: .mint, padding: 16) {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Label("Export Route", systemImage: "square.and.arrow.up")
                                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                        Button("Export .GPX") {
                                            exportGPX(workout: w, track: track)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(.mint)
                                        .disabled(track.gpsPointCount == 0)
                                        Text(track.gpsPointCount > 0 ? "GPX 1.1 + HR & elevation" : "No GPS coordinates")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }

                            // GPS Route Map (if coordinates exist)
                            let coords = track.points.compactMap { pt -> CLLocationCoordinate2D? in
                                guard let lat = pt.latitude, let lon = pt.longitude else { return nil }
                                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
                            }
                            if coords.count >= 2 {
                                DashboardCard {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Label("GPS Route Preview", systemImage: "map")
                                            .font(.headline)
                                        Map {
                                            MapPolyline(coordinates: coords)
                                                .stroke(.mint, lineWidth: 4)
                                            if let first = coords.first {
                                                Marker("Start", coordinate: first).tint(.green)
                                            }
                                            if let last = coords.last {
                                                Marker("Finish", coordinate: last).tint(.red)
                                            }
                                        }
                                        .frame(height: 260)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                    }
                                }
                            }

                            // Workout HR & Elevation charts
                            let hrPoints = track.points.filter { $0.heartRate != nil }
                            if !hrPoints.isEmpty {
                                DashboardCard(tint: .red) {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("Workout Heart Rate").font(.headline)
                                        Chart(hrPoints) { pt in
                                            LineMark(x: .value("Time", pt.timestamp), y: .value("BPM", pt.heartRate ?? 0))
                                                .foregroundStyle(.red)
                                                .interpolationMethod(.catmullRom)
                                        }
                                        .chartYScale(domain: .automatic(includesZero: false))
                                        .frame(height: 170)
                                    }
                                }
                            }

                            if !track.laps.isEmpty {
                                DashboardCard {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("Laps").font(.headline)
                                        ForEach(track.laps) { lap in
                                            HStack {
                                                Text("Lap \(lap.number)").font(.subheadline.weight(.semibold)).frame(width: 64, alignment: .leading)
                                                Text("\(lap.distanceMeters) m").monospacedDigit()
                                                Text("· \(lap.avgHR) BPM").foregroundStyle(.red).monospacedDigit()
                                                Text("· \(lap.calories) kcal").foregroundStyle(.orange).monospacedDigit()
                                                Spacer()
                                                Text(String(format: "%.1fs", Double(lap.durationMs) / 1000.0))
                                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                            }
                                            .padding(.vertical, 3)
                                        }
                                    }
                                }
                            }
                        } else {
                            DashboardCard {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Workout Summary Archived (\(w.rawByteCount) bytes)")
                                        .font(.headline)
                                    Text("Summary captured on \(w.timestamp.formatted()). Tap **Fetch GPS Details** above to pull the detailed GPS / HR / lap TLV stream (0x06) and unlock GPX export.")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    Text("Raw header: 0x\(w.rawHexPreview)…")
                                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func exportGPX(workout: WorkoutSummaryRecord, track: ParsedWorkoutTrack) {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd-HHmm"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml]
        panel.nameFieldStringValue = "amazfit-workout-\(df.string(from: workout.timestamp)).gpx"
        if panel.runModal() == .OK, let url = panel.url {
            let xml = WorkoutGPXParser.generateGPX(name: "Amazfit Workout \(df.string(from: workout.timestamp))", workout: track)
            do {
                try xml.write(to: url, atomically: true, encoding: .utf8)
                exportNotice = "Exported GPX!"
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exportNotice = nil }
            } catch {
                exportNotice = "Export failed"
            }
        }
    }
}
