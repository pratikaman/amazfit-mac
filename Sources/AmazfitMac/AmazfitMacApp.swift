import SwiftUI

@main
struct AmazfitMacApp: App {
    @StateObject private var store: TelemetryStore
    @StateObject private var healthStore: HealthStore
    @StateObject private var bluetooth: BluetoothManager

    init() {
        let store = TelemetryStore()
        let healthStore = HealthStore()
        _store = StateObject(wrappedValue: store)
        _healthStore = StateObject(wrappedValue: healthStore)
        _bluetooth = StateObject(wrappedValue: BluetoothManager(store: store, healthStore: healthStore))
    }

    var body: some Scene {
        WindowGroup("Amazfit for Mac") {
            RootView()
                .environmentObject(bluetooth)
                .environmentObject(store)
                .environmentObject(healthStore)
                .frame(minWidth: 1020, minHeight: 660)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1180, height: 760)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(bluetooth)
                .environmentObject(store)
                .environmentObject(healthStore)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: bluetooth.zeppAuthState == .authenticated ? "applewatch.radiowaves.left.and.right" : "applewatch")
                if let battery = bluetooth.batteryLevel, bluetooth.connectionState == .connected {
                    Text("\(battery)%")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
