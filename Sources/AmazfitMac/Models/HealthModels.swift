import Foundation

// MARK: - Zepp OS Service Discovery

struct ZeppEndpointInfo: Identifiable, Codable, Equatable {
    var id: UInt16 { endpoint }
    let endpoint: UInt16
    let encrypted: Bool

    var hexCode: String { String(format: "0x%04X", endpoint) }
    var name: String {
        switch endpoint {
        case 0x0000: return "Services Directory"
        case 0x000E: return "Weather Location"
        case 0x000F: return "Alarms"
        case 0x0016: return "Steps & Realtime Steps"
        case 0x001A: return "Find Device / Vibrate"
        case 0x001D: return "Heart Rate & Sleep Events"
        case 0x001E: return "Notifications & Calls"
        case 0x0026: return "Music Control"
        case 0x0029: return "Detailed Battery"
        case 0x0043: return "Device Info"
        case 0x0047: return "Time & DST"
        case 0x004B: return "Activity & Health Fetch"
        case 0x0082: return "Authentication (ECDH-B163)"
        default: return "Zepp Service"
        }
    }
}

enum ZeppAuthState: String, Equatable {
    case idle = "Not Authenticated"
    case authenticating = "Handshaking…"
    case authenticated = "Authenticated"
    case failed = "Auth Failed"
}

// MARK: - Detailed Battery

struct DetailedBatteryInfo: Codable, Equatable {
    var level: Int
    var isCharging: Bool
    var lastChargeTime: Date?
    var lastChargeLevel: Int?
    var updatedAt: Date = Date()
}

// MARK: - Health Sync Samples

struct MinuteActivitySample: Identifiable, Codable, Equatable {
    var id: Date { timestamp }
    let timestamp: Date
    let rawKind: Int
    let intensity: Int
    let steps: Int
    let heartRate: Int // 0 or 255 = invalid
    let sleep: Int
    let deepSleep: Int
    let remSleep: Int

    var validHeartRate: Int? {
        (heartRate > 25 && heartRate < 240) ? heartRate : nil
    }
}

struct SpO2Record: Identifiable, Codable, Equatable {
    var id: Date { timestamp }
    let timestamp: Date
    let value: Int
    let isAutomatic: Bool
}

struct StressRecord: Identifiable, Codable, Equatable {
    var id: Date { timestamp }
    let timestamp: Date
    let value: Int

    var levelLabel: String {
        switch value {
        case 0...39: return "Relaxed"
        case 40...59: return "Mild"
        case 60...79: return "Moderate"
        default: return "High"
        }
    }
}

struct PAIRecord: Identifiable, Codable, Equatable {
    var id: Date { timestamp }
    let timestamp: Date
    let paiLow: Float
    let paiModerate: Float
    let paiHigh: Float
    let timeLow: Int
    let timeModerate: Int
    let timeHigh: Int
    let paiToday: Float
    let paiTotal: Float
}

struct HRVRecord: Identifiable, Codable, Equatable {
    var id: Date { timestamp }
    let timestamp: Date
    let value: Int
}

struct RestingHRRecord: Identifiable, Codable, Equatable {
    var id: Date { timestamp }
    let timestamp: Date
    let bpm: Int
}

struct SleepSessionRecord: Identifiable, Codable, Equatable {
    var id: Date { timestamp }
    let timestamp: Date
    let rawByteCount: Int
    let rawHexPreview: String
}

struct WorkoutSummaryRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    let timestamp: Date
    let rawByteCount: Int
    let rawHexPreview: String
    var parsedTrack: ParsedWorkoutTrack?
}

struct WatchAlarm: Identifiable, Codable, Equatable {
    var id: Int { position }
    var position: Int
    var hour: Int
    var minute: Int
    var isEnabled: Bool
    var smartWakeup: Bool
    var repetitionMask: UInt8

    var formattedTime: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var repeatSummary: String {
        if repetitionMask == 0 { return "Once" }
        if repetitionMask == 0x7F { return "Every day" }
        if repetitionMask == 0x1F { return "Weekdays" }
        if repetitionMask == 0x60 { return "Weekends" }
        let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let active = (0..<7).compactMap { (repetitionMask & (1 << $0)) != 0 ? days[$0] : nil }
        return active.joined(separator: ", ")
    }
}

enum FetchDataKind: UInt8, CaseIterable, Identifiable {
    case activity = 0x01
    case pai = 0x0D
    case stressAuto = 0x13
    case spo2Normal = 0x25
    case restingHR = 0x3A
    case sleepSession = 0x48
    case hrv = 0x49
    case sportsSummaries = 0x05
    case sportsDetails = 0x06

    var id: UInt8 { rawValue }

    var label: String {
        switch self {
        case .activity: return "Steps, HR & Activity"
        case .pai: return "PAI Score"
        case .stressAuto: return "Stress"
        case .spo2Normal: return "Blood Oxygen (SpO₂)"
        case .restingHR: return "Resting Heart Rate"
        case .sleepSession: return "Sleep Sessions"
        case .hrv: return "HRV"
        case .sportsSummaries: return "Workouts"
        case .sportsDetails: return "Workout GPS & Details"
        }
    }
}

struct HealthArchive: Codable {
    var detailedBattery: DetailedBatteryInfo?
    var supportedEndpoints: [ZeppEndpointInfo] = []
    var liveStepsToday: Int?
    var activitySamples: [MinuteActivitySample] = []
    var spo2Records: [SpO2Record] = []
    var stressRecords: [StressRecord] = []
    var paiRecords: [PAIRecord] = []
    var hrvRecords: [HRVRecord] = []
    var restingHRRecords: [RestingHRRecord] = []
    var sleepSessions: [SleepSessionRecord] = []
    var workouts: [WorkoutSummaryRecord] = []
    var alarms: [WatchAlarm] = []
    var savedWeatherLocation: WeatherLocation?
    var lastHealthSyncAt: Date?
    var lastSyncTimestamps: [String: Date] = [:]
}
