import Foundation

@MainActor
final class TelemetryStore: ObservableObject {
    @Published private(set) var archive: TelemetryArchive

    private let fileURL: URL
    private let maxSamples = 1500
    private let maxLogs = 300
    private var saveWorkItem: DispatchWorkItem?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AmazfitMac", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("telemetry.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder.withISO8601.decode(TelemetryArchive.self, from: data) {
            self.archive = decoded
        } else {
            self.archive = TelemetryArchive()
        }
    }

    func updateDevice(id: String, name: String, info: DeviceInfoSnapshot) {
        archive.lastDeviceID = id
        archive.lastDeviceName = name
        archive.lastDeviceInfo = info
        scheduleSave()
    }

    func recordBattery(_ level: Int) {
        let now = Date()
        if let last = archive.batteryHistory.last,
           last.level == level,
           now.timeIntervalSince(last.timestamp) < 60 {
            return
        }
        archive.batteryHistory.append(BatterySample(timestamp: now, level: level))
        if archive.batteryHistory.count > maxSamples {
            archive.batteryHistory.removeFirst(archive.batteryHistory.count - maxSamples)
        }
        scheduleSave()
    }

    func recordRSSI(_ rssi: Int) {
        let now = Date()
        if let last = archive.rssiHistory.last,
           now.timeIntervalSince(last.timestamp) < 4 {
            return
        }
        archive.rssiHistory.append(RSSISample(timestamp: now, rssi: rssi))
        if archive.rssiHistory.count > maxSamples {
            archive.rssiHistory.removeFirst(archive.rssiHistory.count - maxSamples)
        }
        scheduleSave()
    }

    func recordHeartRate(bpm: Int, sensorContact: Bool?) {
        archive.heartRateHistory.append(HeartRateSample(timestamp: Date(), bpm: bpm, sensorContact: sensorContact))
        if archive.heartRateHistory.count > maxSamples {
            archive.heartRateHistory.removeFirst(archive.heartRateHistory.count - maxSamples)
        }
        scheduleSave()
    }

    func recordClockDrift(watchTime: Date) {
        let now = Date()
        let drift = watchTime.timeIntervalSince(now)
        archive.clockDriftHistory.append(ClockDriftSample(timestamp: now, watchTime: watchTime, driftSeconds: drift))
        if archive.clockDriftHistory.count > maxSamples {
            archive.clockDriftHistory.removeFirst(archive.clockDriftHistory.count - maxSamples)
        }
        scheduleSave()
    }

    func log(_ category: String, _ message: String, isError: Bool = false) {
        let entry = ActivityLogEntry(timestamp: Date(), category: category, message: message, isError: isError)
        archive.logs.insert(entry, at: 0)
        if archive.logs.count > maxLogs {
            archive.logs.removeLast(archive.logs.count - maxLogs)
        }
        scheduleSave()
    }

    func clearHistory() {
        archive.batteryHistory.removeAll()
        archive.rssiHistory.removeAll()
        archive.heartRateHistory.removeAll()
        archive.clockDriftHistory.removeAll()
        archive.logs.removeAll()
        saveNow()
    }

    func exportCSV() -> String {
        var lines = ["type,timestamp,value,extra"]
        let iso = ISO8601DateFormatter()
        for b in archive.batteryHistory {
            lines.append("battery,\(iso.string(from: b.timestamp)),\(b.level),%")
        }
        for r in archive.rssiHistory {
            lines.append("rssi,\(iso.string(from: r.timestamp)),\(r.rssi),dBm")
        }
        for h in archive.heartRateHistory {
            lines.append("heart_rate,\(iso.string(from: h.timestamp)),\(h.bpm),\(h.sensorContact.map { $0 ? "contact" : "no_contact" } ?? "unknown")")
        }
        for c in archive.clockDriftHistory {
            lines.append(String(format: "clock_drift,%@,%.3f,%@", iso.string(from: c.timestamp), c.driftSeconds, iso.string(from: c.watchTime)))
        }
        return lines.joined(separator: "\n")
    }

    var storagePath: String { fileURL.path }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    func saveNow() {
        do {
            let data = try JSONEncoder.withISO8601.encode(archive)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Silently ignore write error in prototype
        }
    }
}

private extension JSONEncoder {
    static var withISO8601: JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        return enc
    }
}

private extension JSONDecoder {
    static var withISO8601: JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }
}
