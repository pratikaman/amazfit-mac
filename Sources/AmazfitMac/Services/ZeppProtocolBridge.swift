import Foundation

enum ZeppFeatureStatus: String {
    case availableNow = "Live Now"
    case awaitingAuthKey = "Needs Auth Key"
    case plannedNextPhase = "Ready for Phase 2"
}

struct ZeppFeatureItem: Identifiable {
    let id = UUID()
    let name: String
    let detail: String
    let status: ZeppFeatureStatus
    let symbol: String
}

/// Placeholder boundary for the encrypted Huami / Zepp OS V2 protocol layer.
/// Once the user supplies their 16-byte AES-128 auth key, Phase 2 implements:
/// 1. AES-128-ECB challenge/response on FEE0 / 00000009 or Zepp OS V2 chunked (00000016 / 00000017)
/// 2. Session encryption & authenticated activity/sleep/SpO2/stress/PAI/workout fetching
/// 3. Alarms, calendar sync, weather push, notification mirroring, watch settings
enum ZeppProtocolRoadmap {
    static let features: [ZeppFeatureItem] = [
        ZeppFeatureItem(name: "Battery & Charging Status", detail: "Standard BLE 180F/2A19 read + live notifications", status: .availableNow, symbol: "battery.100"),
        ZeppFeatureItem(name: "Device Info & Firmware", detail: "Serial, hardware rev, firmware 2.0.1.1, System ID, PnP ID", status: .availableNow, symbol: "cpu"),
        ZeppFeatureItem(name: "Watch Clock & Drift", detail: "Current Time 1805/FEE0 2A2B synced vs Mac clock", status: .availableNow, symbol: "clock"),
        ZeppFeatureItem(name: "Signal Strength & Logging", detail: "Continuous RSSI, local JSON history, CSV export", status: .availableNow, symbol: "antenna.radiowaves.left.and.right"),
        ZeppFeatureItem(name: "Live Heart Rate Broadcast", detail: "Subscribes to 180D/2A37 when watch broadcasts HR", status: .availableNow, symbol: "heart.fill"),
        ZeppFeatureItem(name: "GATT Explorer", detail: "Inspect all 9 services & 22 characteristics live", status: .availableNow, symbol: "list.bullet.rectangle"),
        ZeppFeatureItem(name: "Steps, Calories & Distance", detail: "Zepp OS V2 encrypted sync via 00000016/00000017", status: .awaitingAuthKey, symbol: "figure.walk"),
        ZeppFeatureItem(name: "Continuous HR, HRV & SpO₂", detail: "Historical & real-time biometric fetch", status: .awaitingAuthKey, symbol: "waveform.path.ecg"),
        ZeppFeatureItem(name: "Sleep Stages & Stress", detail: "Deep/Light/REM sleep & all-day stress logs", status: .awaitingAuthKey, symbol: "bed.double.fill"),
        ZeppFeatureItem(name: "PAI & VO₂ Max", detail: "Activity intelligence and fitness metrics", status: .awaitingAuthKey, symbol: "flame.fill"),
        ZeppFeatureItem(name: "Workouts & GPS Tracks", detail: "Workout summaries + GPX route export", status: .awaitingAuthKey, symbol: "figure.run"),
        ZeppFeatureItem(name: "Alarms, Weather & Settings", detail: "Two-way watch control over encrypted channel", status: .plannedNextPhase, symbol: "bell.badge"),
        ZeppFeatureItem(name: "Mac Notifications & Media", detail: "Mirror macOS notifications to your wrist", status: .plannedNextPhase, symbol: "app.badge")
    ]
}
