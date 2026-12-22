import Foundation

enum ConnectionState: String, Equatable {
    case bluetoothOff = "Bluetooth Off"
    case unauthorized = "Permission Needed"
    case idle = "Disconnected"
    case scanning = "Scanning"
    case connecting = "Connecting"
    case connected = "Connected"
    case error = "Error"
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case activity = "Activity & Sleep"
    case health = "Health Metrics"
    case heartRate = "Heart Rate"
    case workouts = "Workouts & GPX"
    case controls = "Controls & Alarms"
    case weather = "Weather"
    case telemetry = "Signals & Logs"
    case deviceInfo = "Device Info"
    case gattExplorer = "GATT Explorer"
    case authSetup = "Auth & Services"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .activity: return "figure.walk"
        case .health: return "lungs.fill"
        case .heartRate: return "heart.fill"
        case .workouts: return "figure.run"
        case .controls: return "slider.horizontal.3"
        case .weather: return "cloud.sun.fill"
        case .telemetry: return "chart.xyaxis.line"
        case .deviceInfo: return "applewatch"
        case .gattExplorer: return "antenna.radiowaves.left.and.right"
        case .authSetup: return "lock.shield.fill"
        }
    }

    var section: String {
        switch self {
        case .overview, .activity, .health, .heartRate, .workouts: return "Track"
        case .controls, .weather: return "Watch"
        case .telemetry, .deviceInfo, .gattExplorer, .authSetup: return "System"
        }
    }

    var tint: String {
        switch self {
        case .overview: return "blue"
        case .activity: return "green"
        case .health: return "cyan"
        case .heartRate: return "red"
        case .workouts: return "mint"
        case .controls: return "orange"
        case .weather: return "cyan"
        case .telemetry: return "purple"
        case .deviceInfo: return "gray"
        case .gattExplorer: return "indigo"
        case .authSetup: return "teal"
        }
    }
}

struct DiscoveredWatch: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    var isConnectable: Bool
    var manufacturerHex: String
    var serviceUUIDs: [String]
    var isHuami: Bool
    var lastSeen: Date
}

struct DeviceInfoSnapshot: Equatable, Codable {
    var modelName: String = "Amazfit GTR 4 New"
    var peripheralID: String = ""
    var systemID: String?
    var serialNumber: String?
    var hardwareRevision: String?
    var softwareRevision: String?
    var pnpIDHex: String?
    var vendorID: String?
    var productID: String?
    var productVersion: String?
    var manufacturerDataHex: String?
    var decodedAddress: String?
    var alertNotificationByte: String?
    var huamiFedeHex: String?
    var mtuWithResponse: Int?
    var mtuWithoutResponse: Int?
}

struct GATTCharacteristicInfo: Identifiable, Equatable {
    let id: String
    let serviceUUID: String
    let uuid: String
    let friendlyName: String
    let properties: [String]
    var isNotifying: Bool
    var lastValueHex: String?
    var lastValueText: String?
    var lastError: String?
    var lastUpdated: Date?
    var requiresAuth: Bool
}

struct GATTServiceInfo: Identifiable, Equatable {
    let id: String
    let uuid: String
    let friendlyName: String
    var characteristics: [GATTCharacteristicInfo]
}

struct BatterySample: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var level: Int
}

struct RSSISample: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var rssi: Int
}

struct HeartRateSample: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var bpm: Int
    var sensorContact: Bool?
}

struct ClockDriftSample: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var watchTime: Date
    var driftSeconds: Double
}

struct ActivityLogEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var category: String
    var message: String
    var isError: Bool = false
}

struct TelemetryArchive: Codable {
    var lastDeviceID: String?
    var lastDeviceName: String?
    var lastDeviceInfo: DeviceInfoSnapshot?
    var batteryHistory: [BatterySample] = []
    var rssiHistory: [RSSISample] = []
    var heartRateHistory: [HeartRateSample] = []
    var clockDriftHistory: [ClockDriftSample] = []
    var logs: [ActivityLogEntry] = []
}

struct AuthKeyValidationResult: Equatable {
    let isValid: Bool
    let normalizedHex: String
    let message: String
}
