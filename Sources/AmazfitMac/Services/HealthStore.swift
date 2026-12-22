import Foundation

@MainActor
final class HealthStore: ObservableObject {
    @Published private(set) var archive: HealthArchive

    private let fileURL: URL
    private var saveWorkItem: DispatchWorkItem?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AmazfitMac", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("health_data.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder.iso8601.decode(HealthArchive.self, from: data) {
            self.archive = decoded
        } else {
            self.archive = HealthArchive()
        }
    }

    var storagePath: String { fileURL.path }

    // MARK: - Computed Dashboard Summaries

    var todayStepsFromSamples: Int {
        let cal = Calendar.current
        return archive.activitySamples
            .filter { cal.isDateInToday($0.timestamp) }
            .reduce(0) { $0 + $1.steps }
    }

    var displayedStepsToday: Int? {
        if let live = archive.liveStepsToday {
            return max(live, todayStepsFromSamples)
        }
        return todayStepsFromSamples > 0 ? todayStepsFromSamples : nil
    }

    var todayHourlySteps: [(hour: Int, steps: Int)] {
        let cal = Calendar.current
        var buckets = Array(repeating: 0, count: 24)
        for s in archive.activitySamples where cal.isDateInToday(s.timestamp) {
            let h = cal.component(.hour, from: s.timestamp)
            if (0..<24).contains(h) { buckets[h] += s.steps }
        }
        return (0..<24).map { ($0, buckets[$0]) }
    }

    var recentDailySteps: [(day: Date, steps: Int)] {
        let cal = Calendar.current
        var map: [Date: Int] = [:]
        for s in archive.activitySamples {
            let day = cal.startOfDay(for: s.timestamp)
            map[day, default: 0] += s.steps
        }
        return map.keys.sorted().suffix(14).map { ($0, map[$0] ?? 0) }
    }

    var lastNightSleepBreakdown: (totalMin: Int, deepMin: Int, lightMin: Int, remMin: Int) {
        let cutoff = Calendar.current.date(byAdding: .hour, value: -36, to: Date()) ?? Date()
        var deep = 0
        var light = 0
        var rem = 0
        for s in archive.activitySamples where s.timestamp >= cutoff {
            switch s.rawKind {
            case 122:
                deep += 1
            case 123:
                rem += 1
            case 121:
                light += 1
            case 120:
                // GTR 4 New Zepp OS 2 reports sleep minutes as rawKind 120 (0x78)
                if s.intensity == 0 && (s.validHeartRate ?? 100) < 60 {
                    deep += 1
                } else {
                    light += 1
                }
            default:
                break
            }
        }
        return (deep + light + rem, deep, light, rem)
    }

    var latestSpO2: SpO2Record? { archive.spo2Records.last }
    var latestStress: StressRecord? { archive.stressRecords.last }
    var latestPAI: PAIRecord? { archive.paiRecords.last }
    var latestHRV: HRVRecord? { archive.hrvRecords.last }
    var latestRestingHR: RestingHRRecord? { archive.restingHRRecords.last }

    var todayHeartRateSamples: [MinuteActivitySample] {
        let cal = Calendar.current
        return archive.activitySamples.filter { cal.isDateInToday($0.timestamp) && $0.validHeartRate != nil }
    }

    // MARK: - Mutators

    func setDetailedBattery(_ info: DetailedBatteryInfo) {
        archive.detailedBattery = info
        scheduleSave()
    }

    func setSupportedEndpoints(_ endpoints: [ZeppEndpointInfo]) {
        archive.supportedEndpoints = endpoints.sorted { $0.endpoint < $1.endpoint }
        scheduleSave()
    }

    func setLiveSteps(_ steps: Int) {
        archive.liveStepsToday = steps
        scheduleSave()
    }

    func setAlarms(_ alarms: [WatchAlarm]) {
        archive.alarms = alarms.sorted { $0.position < $1.position }
        scheduleSave()
    }

    func mergeActivitySamples(_ incoming: [MinuteActivitySample]) {
        guard !incoming.isEmpty else { return }
        var dict = Dictionary(uniqueKeysWithValues: archive.activitySamples.map { (Int($0.timestamp.timeIntervalSince1970 / 60), $0) })
        for s in incoming {
            dict[Int(s.timestamp.timeIntervalSince1970 / 60)] = s
        }
        archive.activitySamples = dict.values.sorted { $0.timestamp < $1.timestamp }.suffix(20000).map { $0 }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func mergeSpO2(_ incoming: [SpO2Record]) {
        guard !incoming.isEmpty else { return }
        var dict = Dictionary(uniqueKeysWithValues: archive.spo2Records.map { (Int($0.timestamp.timeIntervalSince1970), $0) })
        for r in incoming { dict[Int(r.timestamp.timeIntervalSince1970)] = r }
        archive.spo2Records = dict.values.sorted { $0.timestamp < $1.timestamp }.suffix(2000).map { $0 }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func mergeStress(_ incoming: [StressRecord]) {
        guard !incoming.isEmpty else { return }
        var dict = Dictionary(uniqueKeysWithValues: archive.stressRecords.map { (Int($0.timestamp.timeIntervalSince1970 / 60), $0) })
        for r in incoming { dict[Int(r.timestamp.timeIntervalSince1970 / 60)] = r }
        archive.stressRecords = dict.values.sorted { $0.timestamp < $1.timestamp }.suffix(5000).map { $0 }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func mergePAI(_ incoming: [PAIRecord]) {
        guard !incoming.isEmpty else { return }
        var dict = Dictionary(uniqueKeysWithValues: archive.paiRecords.map { (Int($0.timestamp.timeIntervalSince1970), $0) })
        for r in incoming { dict[Int(r.timestamp.timeIntervalSince1970)] = r }
        archive.paiRecords = dict.values.sorted { $0.timestamp < $1.timestamp }.suffix(365).map { $0 }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func mergeHRV(_ incoming: [HRVRecord]) {
        guard !incoming.isEmpty else { return }
        var dict = Dictionary(uniqueKeysWithValues: archive.hrvRecords.map { (Int($0.timestamp.timeIntervalSince1970), $0) })
        for r in incoming { dict[Int(r.timestamp.timeIntervalSince1970)] = r }
        archive.hrvRecords = dict.values.sorted { $0.timestamp < $1.timestamp }.suffix(2000).map { $0 }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func mergeRestingHR(_ incoming: [RestingHRRecord]) {
        guard !incoming.isEmpty else { return }
        var dict = Dictionary(uniqueKeysWithValues: archive.restingHRRecords.map { (Int($0.timestamp.timeIntervalSince1970), $0) })
        for r in incoming { dict[Int(r.timestamp.timeIntervalSince1970)] = r }
        archive.restingHRRecords = dict.values.sorted { $0.timestamp < $1.timestamp }.suffix(365).map { $0 }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func mergeSleepSessions(_ incoming: [SleepSessionRecord]) {
        guard !incoming.isEmpty else { return }
        var dict = Dictionary(uniqueKeysWithValues: archive.sleepSessions.map { (Int($0.timestamp.timeIntervalSince1970), $0) })
        for r in incoming { dict[Int(r.timestamp.timeIntervalSince1970)] = r }
        archive.sleepSessions = dict.values.sorted { $0.timestamp < $1.timestamp }.suffix(180).map { $0 }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func mergeWorkouts(_ incoming: [WorkoutSummaryRecord]) {
        guard !incoming.isEmpty else { return }
        archive.workouts.append(contentsOf: incoming)
        if archive.workouts.count > 200 {
            archive.workouts.removeFirst(archive.workouts.count - 200)
        }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func attachWorkoutTrack(_ track: ParsedWorkoutTrack, timestamp: Date) {
        if let idx = archive.workouts.indices.last {
            archive.workouts[idx].parsedTrack = track
        } else {
            archive.workouts.append(WorkoutSummaryRecord(timestamp: timestamp, rawByteCount: 0, rawHexPreview: "", parsedTrack: track))
        }
        archive.lastHealthSyncAt = Date()
        scheduleSave()
    }

    func setSavedWeatherLocation(_ loc: WeatherLocation) {
        archive.savedWeatherLocation = loc
        scheduleSave()
    }

    func lastSyncDate(for kind: FetchDataKind) -> Date? {
        archive.lastSyncTimestamps[String(kind.rawValue)]
    }

    func markSynced(_ kind: FetchDataKind, at date: Date = Date()) {
        archive.lastSyncTimestamps[String(kind.rawValue)] = date
        archive.lastHealthSyncAt = date
        scheduleSave()
    }

    func exportHealthCSV() -> String {
        var lines = ["type,timestamp,value1,value2,value3"]
        let iso = ISO8601DateFormatter()
        for a in archive.activitySamples {
            lines.append("activity,\(iso.string(from: a.timestamp)),\(a.steps),\(a.validHeartRate.map(String.init) ?? ""),\(a.rawKind)")
        }
        for s in archive.spo2Records {
            lines.append("spo2,\(iso.string(from: s.timestamp)),\(s.value),\(s.isAutomatic ? "auto" : "manual"),")
        }
        for s in archive.stressRecords {
            lines.append("stress,\(iso.string(from: s.timestamp)),\(s.value),\(s.levelLabel),")
        }
        for p in archive.paiRecords {
            lines.append(String(format: "pai,%@,%.1f,%.1f,%.1f", iso.string(from: p.timestamp), p.paiToday, p.paiTotal, p.paiHigh))
        }
        for h in archive.hrvRecords {
            lines.append("hrv,\(iso.string(from: h.timestamp)),\(h.value),,")
        }
        for r in archive.restingHRRecords {
            lines.append("resting_hr,\(iso.string(from: r.timestamp)),\(r.bpm),,")
        }
        return lines.joined(separator: "\n")
    }

    func clearAll() {
        archive = HealthArchive()
        saveNow()
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    func saveNow() {
        do {
            let data = try JSONEncoder.iso8601.encode(archive)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // ignore
        }
    }
}

private extension JSONEncoder {
    static var iso8601: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted]
        return e
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
