import Foundation
import CoreBluetooth

@MainActor
final class BluetoothManager: NSObject, ObservableObject {
    // Connection & discovery
    @Published var connectionState: ConnectionState = .idle
    @Published var statusMessage: String = "Initializing Bluetooth…"
    @Published var discoveredWatches: [DiscoveredWatch] = []
    @Published var connectedName: String?
    @Published var connectedID: UUID?
    @Published var currentRSSI: Int?
    @Published var lastSyncTime: Date?
    @Published var autoConnectEnabled: Bool = true
    @Published var showAllDevicesInScan: Bool = false

    // Auth & Zepp OS session
    @Published var authKeyLoaded: Bool = false
    @Published var authKeyPreview: String?
    @Published var zeppAuthState: ZeppAuthState = .idle
    @Published var zeppAuthError: String?
    @Published var isSyncingHealth: Bool = false
    @Published var syncProgressText: String = ""
    @Published var realtimeHRActive: Bool = false
    @Published var realtimeStepsActive: Bool = false
    @Published var isFindingWatch: Bool = false
    @Published var lastSleepEventText: String?

    // Live telemetry
    @Published var batteryLevel: Int?
    @Published var isCharging: Bool = false
    @Published var liveHeartRate: Int?
    @Published var sensorContact: Bool?
    @Published var lastHeartRateAt: Date?
    @Published var heartRateSubscribed: Bool = false
    @Published var watchTime: Date?
    @Published var clockDriftSeconds: Double?
    @Published var deviceInfo: DeviceInfoSnapshot = DeviceInfoSnapshot()
    @Published var gattServices: [GATTServiceInfo] = []

    let store: TelemetryStore
    let healthStore: HealthStore

    private var central: CBCentralManager!
    private var activePeripheral: CBPeripheral?
    private var characteristicsByKey: [String: CBCharacteristic] = [:]
    private var rssiTimer: Timer?
    private var clockTimer: Timer?
    private var hrContinueTimer: Timer?
    private var scanStopWorkItem: DispatchWorkItem?
    private var hasAttemptedAutoConnect = false

    // Zepp OS V2 protocol engine
    private let encoder = Huami2021ChunkedEncoder(maxWriteChunk: 20)
    private let decoder = Huami2021ChunkedDecoder()
    private var privateEC = ECDHB163.randomPrivateKey()
    private var activeAuthKeyData: Data?
    private var encryptedEndpoints: [UInt16: Bool] = [:]
    private var oneShotHR = false

    // Historical fetch queue
    private var fetchQueue: [FetchDataKind] = []
    private var currentFetchKind: FetchDataKind?
    private var currentFetchStartDate: Date?
    private var currentFetchExpectedBytes: Int = 0
    private var currentFetchBuffer = Data()
    private var lastFetchPacketCounter: UInt8 = 0xFF

    init(store: TelemetryStore, healthStore: HealthStore) {
        self.store = store
        self.healthStore = healthStore
        super.init()
        if let saved = store.archive.lastDeviceInfo {
            self.deviceInfo = saved
        }
        if let lastBattery = store.archive.batteryHistory.last {
            self.batteryLevel = lastBattery.level
        }
        if let detailed = healthStore.archive.detailedBattery {
            self.batteryLevel = detailed.level
            self.isCharging = detailed.isCharging
        }
        // Auto-import key from ~/.config/amazfit-mac/auth_key if Keychain is empty
        if KeychainService.loadAuthKey() == nil, let imported = KeychainService.importKeyFromConfigFile() {
            _ = KeychainService.saveAuthKey(imported)
            store.log("Auth", "Imported auth key from ~/.config/amazfit-mac/auth_key into Keychain.")
        }
        reloadAuthKeyStatus()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - Auth Key Management

    func reloadAuthKeyStatus() {
        if let key = KeychainService.loadAuthKey(), let data = Data(hexString: key) {
            authKeyLoaded = true
            authKeyPreview = "\(key.prefix(4))••••\(key.suffix(4))"
            activeAuthKeyData = data
        } else {
            authKeyLoaded = false
            authKeyPreview = nil
            activeAuthKeyData = nil
        }
    }

    func saveAuthKey(_ raw: String) -> Result<String, Error> {
        let res = KeychainService.saveAuthKey(raw)
        switch res {
        case .success(let normalized):
            reloadAuthKeyStatus()
            store.log("Auth", "Saved valid 128-bit auth key to Keychain (\(normalized.prefix(4))…\(normalized.suffix(4))).")
            if activePeripheral?.state == .connected && zeppAuthState != .authenticated {
                startZeppAuthentication()
            }
        case .failure(let err):
            store.log("Auth", "Key validation failed: \(err.localizedDescription)", isError: true)
        }
        return res
    }

    func deleteAuthKey() {
        KeychainService.deleteAuthKey()
        reloadAuthKeyStatus()
        zeppAuthState = .idle
        store.log("Auth", "Removed auth key from macOS Keychain.")
    }

    func importAuthKeyFromFile() -> Result<String, Error> {
        guard let hex = KeychainService.importKeyFromConfigFile() else {
            return .failure(NSError(domain: "AmazfitMac", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "No valid 32-char hex key found at \(BLEConstants.authKeyFilePath)"
            ]))
        }
        return saveAuthKey(hex)
    }

    // MARK: - Scan & Connect

    func startScan(duration: TimeInterval = 12) {
        guard central.state == .poweredOn else {
            updateStateMessage()
            return
        }
        if activePeripheral?.state == .connected { return }
        discoveredWatches.removeAll()
        connectionState = .scanning
        statusMessage = "Scanning for Amazfit smartwatch…"
        store.log("BLE", "Started BLE scan (\(Int(duration))s).")
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])

        scanStopWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.stopScan() }
        scanStopWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    func stopScan() {
        scanStopWorkItem?.cancel()
        guard central.state == .poweredOn else { return }
        central.stopScan()
        if connectionState == .scanning {
            connectionState = .idle
            let count = discoveredWatches.filter(\.isHuami).count
            statusMessage = count > 0 ? "Found \(count) Amazfit device(s)." : "Scan complete — no watch connected."
        }
    }

    func connect(to watch: DiscoveredWatch) {
        stopScan()
        guard let peripheral = central.retrievePeripherals(withIdentifiers: [watch.id]).first else {
            statusMessage = "Could not retrieve peripheral."
            return
        }
        if !watch.manufacturerHex.isEmpty {
            deviceInfo.manufacturerDataHex = watch.manufacturerHex
            if let mfgData = Data(hexString: watch.manufacturerHex),
               let addr = BLEDecoders.decodeHuamiAddress(from: mfgData) {
                deviceInfo.decodedAddress = addr
            }
        }
        connectPeripheral(peripheral)
    }

    func reconnectLastKnown() {
        guard central.state == .poweredOn else { return }
        if let lastIDStr = store.archive.lastDeviceID,
           let lastID = UUID(uuidString: lastIDStr),
           let p = central.retrievePeripherals(withIdentifiers: [lastID]).first {
            connectPeripheral(p)
        } else {
            startScan()
        }
    }

    func disconnect() {
        stopTimers()
        scanStopWorkItem?.cancel()
        central.stopScan()
        if let p = activePeripheral {
            central.cancelPeripheralConnection(p)
        }
        zeppAuthState = .idle
        realtimeHRActive = false
        realtimeStepsActive = false
        isFindingWatch = false
        isSyncingHealth = false
        connectionState = .idle
        statusMessage = "Disconnected."
    }

    func refreshAllData() {
        guard let p = activePeripheral, p.state == .connected else { return }
        p.readRSSI()
        for (_, ch) in characteristicsByKey {
            let uuid = ch.uuid.uuidString
            if ch.properties.contains(.read), !BLEConstants.authRequiredUUIDs.contains(uuid) {
                p.readValue(for: ch)
            }
        }
        if zeppAuthState == .authenticated {
            requestDetailedBattery()
            requestStepsNow()
            requestAlarms()
        }
        lastSyncTime = Date()
        store.log("Sync", "Refreshed watch data.")
    }

    func readCharacteristic(serviceUUID: String, charUUID: String) {
        guard let p = activePeripheral, p.state == .connected,
              let ch = characteristicsByKey["\(serviceUUID)|\(charUUID)"] else { return }
        p.readValue(for: ch)
    }

    func toggleNotify(serviceUUID: String, charUUID: String) {
        guard let p = activePeripheral, p.state == .connected,
              let ch = characteristicsByKey["\(serviceUUID)|\(charUUID)"] else { return }
        p.setNotifyValue(!ch.isNotifying, for: ch)
    }

    // MARK: - Zepp OS V2 Encrypted Commands

    func startZeppAuthentication() {
        guard activePeripheral?.state == .connected,
              characteristicsByKey["FEE0|\(BLEConstants.zeppChunkedWrite.uuidString)"] != nil,
              characteristicsByKey["FEE0|\(BLEConstants.zeppChunkedRead.uuidString)"] != nil else {
            return
        }
        guard activeAuthKeyData != nil else {
            zeppAuthState = .idle
            return
        }
        encoder.reset()
        decoder.reset()
        encryptedEndpoints.removeAll()
        zeppAuthError = nil
        zeppAuthState = .authenticating
        statusMessage = "Authenticating with Amazfit watch…"

        privateEC = ECDHB163.randomPrivateKey()
        guard let pubKey = ECDHB163.generatePublicKey(privateKey: privateEC) else {
            zeppAuthState = .failed
            zeppAuthError = "ECDH-B163 public key generation failed."
            store.log("Auth", zeppAuthError!, isError: true)
            return
        }
        var cmd = Data([0x04, 0x02, 0x00, 0x02])
        cmd.append(pubKey)
        sendZepp(endpoint: 0x0082, payload: cmd, encrypt: false)
        store.log("Auth", "Sent ECDH-B163 handshake to endpoint 0x0082.")
    }

    func requestDetailedBattery() {
        guard zeppAuthState == .authenticated else { return }
        sendZepp(endpoint: 0x0029, payload: Data([0x03]), encrypt: encryptedEndpoints[0x0029] ?? true)
    }

    func requestStepsNow() {
        guard zeppAuthState == .authenticated else { return }
        sendZepp(endpoint: 0x0016, payload: Data([0x03]), encrypt: encryptedEndpoints[0x0016] ?? false)
    }

    func setRealtimeSteps(_ enable: Bool) {
        guard zeppAuthState == .authenticated else { return }
        realtimeStepsActive = enable
        sendZepp(endpoint: 0x0016, payload: Data([0x05, enable ? 0x01 : 0x00]), encrypt: encryptedEndpoints[0x0016] ?? false)
        store.log("Steps", "Realtime steps \(enable ? "enabled" : "disabled").")
    }

    func setRealtimeHeartRate(_ enable: Bool, oneShot: Bool = false) {
        guard zeppAuthState == .authenticated,
              let p = activePeripheral, p.state == .connected else { return }
        if let hrChar = characteristicsByKey["180D|2A37"] {
            p.setNotifyValue(enable, for: hrChar)
        }
        realtimeHRActive = enable
        oneShotHR = oneShot
        hrContinueTimer?.invalidate()
        hrContinueTimer = nil
        let cmd: UInt8 = enable ? 0x01 : 0x00
        sendZepp(endpoint: 0x001D, payload: Data([0x04, cmd]), encrypt: encryptedEndpoints[0x001D] ?? false)
        store.log("HR", enable ? (oneShot ? "Started one-shot HR measurement." : "Started live HR streaming.") : "Stopped live HR streaming.")
        if enable {
            hrContinueTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, self.realtimeHRActive, self.zeppAuthState == .authenticated else { return }
                    self.sendZepp(endpoint: 0x001D, payload: Data([0x04, 0x02]), encrypt: self.encryptedEndpoints[0x001D] ?? false)
                }
            }
        }
    }

    func setFindWatch(_ start: Bool) {
        guard zeppAuthState == .authenticated else { return }
        isFindingWatch = start
        let cmd: UInt8 = start ? 0x03 : 0x06
        sendZepp(endpoint: 0x001A, payload: Data([cmd]), encrypt: encryptedEndpoints[0x001A] ?? true)
        store.log("Watch", start ? "Ringing/vibrating watch…" : "Stopped Find Watch.")
    }

    func syncWatchTimeToMac() {
        guard let p = activePeripheral, p.state == .connected else { return }
        let payload = ZeppOSParsers.encodeCurrentTime(Date())
        if zeppAuthState == .authenticated, encryptedEndpoints[0x0047] != nil {
            var cmd = Data([0x05])
            cmd.append(payload)
            sendZepp(endpoint: 0x0047, payload: cmd, encrypt: encryptedEndpoints[0x0047] ?? false)
            store.log("Time", "Synced watch clock via Zepp Time Service (0x0047).")
        } else if let ch = characteristicsByKey["FEE0|2A2B"] {
            p.writeValue(payload, for: ch, type: .withResponse)
            store.log("Time", "Wrote Mac time to BLE 2A2B.")
        }
    }

    func requestAlarms() {
        guard zeppAuthState == .authenticated, encryptedEndpoints[0x000F] != nil else { return }
        sendZepp(endpoint: 0x000F, payload: Data([0x09]), encrypt: encryptedEndpoints[0x000F] ?? false)
    }

    func saveAlarm(_ alarm: WatchAlarm) {
        guard zeppAuthState == .authenticated, encryptedEndpoints[0x000F] != nil else { return }
        var flags: UInt8 = 0
        if alarm.isEnabled { flags |= 0x04 }
        if alarm.smartWakeup { flags |= 0x01 }
        let cmd = Data([
            0x03, 0x01, flags,
            UInt8(alarm.position & 0xFF),
            UInt8(alarm.hour & 0xFF),
            UInt8(alarm.minute & 0xFF),
            alarm.repetitionMask,
            0x00, 0x00, 0x00, 0x00, 0x00
        ])
        sendZepp(endpoint: 0x000F, payload: cmd, encrypt: encryptedEndpoints[0x000F] ?? false)
        store.log("Alarms", "Updated alarm #\(alarm.position) (\(alarm.formattedTime), \(alarm.isEnabled ? "on" : "off")).")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.requestAlarms() }
    }

    func deleteAlarm(position: Int) {
        guard zeppAuthState == .authenticated, encryptedEndpoints[0x000F] != nil else { return }
        sendZepp(endpoint: 0x000F, payload: Data([0x05, 0x01, UInt8(position & 0xFF)]), encrypt: encryptedEndpoints[0x000F] ?? false)
        store.log("Alarms", "Deleted alarm #\(position).")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.requestAlarms() }
    }

    // MARK: - Weather Location Push (Endpoint 0x000E)

    func pushWeatherLocationToWatch(_ location: WeatherLocation) {
        guard zeppAuthState == .authenticated, encryptedEndpoints[0x000E] != nil else {
            store.log("Weather", "Connect & authenticate watch first to push weather.", isError: true)
            return
        }
        let ts = UInt32(Date().timeIntervalSince1970)
        let key = String(format: "%.4f,%.4f,xiaomi_accu:%u", location.latitude, location.longitude, ts)
        var payload = Data([0x09, 0x02, 0x00, 0x00, 0x00])
        if let d = key.data(using: .utf8) { payload.append(d) }
        payload.append(0x00)
        if let d = location.name.data(using: .utf8) { payload.append(d) }
        payload.append(0x00)
        sendZepp(endpoint: 0x000E, payload: payload, encrypt: encryptedEndpoints[0x000E] ?? false)
        healthStore.setSavedWeatherLocation(location)
        store.log("Weather", "Pushed weather location '\(location.displayName)' to watch (0x000E).")
    }

    // MARK: - Non-Destructive Health Sync Queue (ACK 0x09 = Keep Data on Watch!)

    func syncAllHealthData(daysBack: Int = 7) {
        guard zeppAuthState == .authenticated, !isSyncingHealth else { return }
        fetchQueue = [.activity, .spo2Normal, .stressAuto, .pai, .hrv, .restingHR, .sleepSession, .sportsSummaries]
        isSyncingHealth = true
        setActivityNotifications(control: true, data: true)
        store.log("Health", "Starting non-destructive sync (last \(daysBack) days, keeping data on watch)…")
        startNextFetch(defaultDaysBack: daysBack)
    }

    func syncSingleHealthKind(_ kind: FetchDataKind, daysBack: Int = 14) {
        guard zeppAuthState == .authenticated, !isSyncingHealth else { return }
        fetchQueue = [kind]
        isSyncingHealth = true
        setActivityNotifications(control: true, data: true)
        startNextFetch(defaultDaysBack: daysBack)
    }

    private func setActivityNotifications(control: Bool, data: Bool) {
        guard let p = activePeripheral, p.state == .connected else { return }
        if let ctrl = characteristicsByKey["FEE0|\(BLEConstants.huamiChar04.uuidString)"] {
            p.setNotifyValue(control, for: ctrl)
        }
        if let d = characteristicsByKey["FEE0|\(BLEConstants.huamiChar05.uuidString)"] {
            p.setNotifyValue(data, for: d)
        }
    }

    private func writeActivityControl(_ payload: Data) {
        if encryptedEndpoints[0x004B] != nil {
            sendZepp(endpoint: 0x004B, payload: payload, encrypt: encryptedEndpoints[0x004B] ?? true)
        } else if let p = activePeripheral, let ctrl = characteristicsByKey["FEE0|\(BLEConstants.huamiChar04.uuidString)"] {
            p.writeValue(payload, for: ctrl, type: .withoutResponse)
        }
    }

    private func startNextFetch(defaultDaysBack: Int = 7) {
        guard let next = fetchQueue.first else {
            currentFetchKind = nil
            isSyncingHealth = false
            syncProgressText = "Sync complete"
            setActivityNotifications(control: false, data: false)
            store.log("Health", "Health sync completed (all watch data preserved with ACK 0x09).")
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                if self?.isSyncingHealth == false { self?.syncProgressText = "" }
            }
            return
        }
        fetchQueue.removeFirst()
        currentFetchKind = next
        currentFetchBuffer = Data()
        currentFetchExpectedBytes = 0
        lastFetchPacketCounter = 0xFF
        syncProgressText = "Syncing \(next.label)…"

        let since = healthStore.lastSyncDate(for: next)?.addingTimeInterval(-3600)
            ?? Calendar.current.date(byAdding: .day, value: -defaultDaysBack, to: Date())!
        currentFetchStartDate = since

        var cmd = Data([0x01, next.rawValue])
        cmd.append(ZeppOSParsers.encodeFetchTimestamp(since))
        writeActivityControl(cmd)
    }

    private func handleActivityControl(_ data: Data) {
        guard let kind = currentFetchKind else { return }
        let b = [UInt8](data)
        guard b.count >= 3, b[0] == 0x10 else {
            store.log("Health", "\(kind.label): unexpected metadata \(data.hexString)", isError: true)
            startNextFetch()
            return
        }

        switch b[1] {
        case 0x01: // START_DATE response
            guard b[2] == 0x01, b.count >= 15 else {
                store.log("Health", "\(kind.label): unavailable or empty (status 0x\(String(format: "%02x", b[2])))")
                startNextFetch()
                return
            }
            let expected = Int(ZeppOSParsers.uint32LE(b, 3))
            currentFetchExpectedBytes = expected
            if let ts = ZeppOSParsers.parseRawCalendar(Data(b[7..<min(b.count, 15)])) {
                currentFetchStartDate = ts
            }
            if expected == 0 {
                store.log("Health", "\(kind.label): up to date (0 new bytes).")
                healthStore.markSynced(kind)
                // Always ACK 0x09 (keep data on watch)
                writeActivityControl(Data([0x03, 0x09]))
            } else {
                syncProgressText = "Downloading \(kind.label) (\(expected) B)…"
                currentFetchBuffer = Data()
                lastFetchPacketCounter = 0xFF
                writeActivityControl(Data([0x02]))
            }

        case 0x02: // FETCH_DATA finished
            guard b[2] == 0x01 else {
                store.log("Health", "\(kind.label): fetch failed (0x\(String(format: "%02x", b[2])))", isError: true)
                startNextFetch()
                return
            }
            if b.count >= 7 {
                let expectedCRC = ZeppOSParsers.uint32LE(b, 3)
                let actualCRC = ZeppCrypto.crc32(currentFetchBuffer)
                if expectedCRC != actualCRC {
                    store.log("Health", "\(kind.label): CRC mismatch (got \(currentFetchBuffer.count) B) — skipping & preserving on watch.", isError: true)
                    writeActivityControl(Data([0x03, 0x09]))
                    return
                }
            }
            processFetchedBuffer(kind: kind, start: currentFetchStartDate ?? Date(), bytes: currentFetchBuffer)
            healthStore.markSynced(kind)
            // Always send 0x09 so Zepp app keeps full watch data!
            writeActivityControl(Data([0x03, 0x09]))

        case 0x03: // ACK reply
            startNextFetch()

        default:
            startNextFetch()
        }
    }

    private func handleActivityData(_ data: Data) {
        guard !data.isEmpty, currentFetchKind != nil else { return }
        let counter = data[0]
        if counter == (lastFetchPacketCounter &+ 1) {
            lastFetchPacketCounter = counter
            currentFetchBuffer.append(data.dropFirst())
        }
    }

    private func processFetchedBuffer(kind: FetchDataKind, start: Date, bytes: Data) {
        guard !bytes.isEmpty else { return }
        switch kind {
        case .activity:
            let samples = ZeppOSParsers.parseActivitySamples(start: start, bytes: bytes)
            healthStore.mergeActivitySamples(samples)
            let steps = samples.reduce(0) { $0 + $1.steps }
            store.log("Health", "Activity: \(samples.count) min samples (\(steps) steps total).")
        case .spo2Normal:
            let recs = ZeppOSParsers.parseSpO2(bytes)
            healthStore.mergeSpO2(recs)
            store.log("Health", "SpO₂: \(recs.count) readings synced.")
        case .stressAuto:
            let recs = ZeppOSParsers.parseStressAuto(start: start, bytes: bytes)
            healthStore.mergeStress(recs)
            store.log("Health", "Stress: \(recs.count) readings synced.")
        case .pai:
            let recs = ZeppOSParsers.parsePAI(bytes)
            healthStore.mergePAI(recs)
            store.log("Health", "PAI: \(recs.count) day record(s) synced.")
        case .hrv:
            let recs = ZeppOSParsers.parseHRV(bytes)
            healthStore.mergeHRV(recs)
            store.log("Health", "HRV: \(recs.count) readings synced.")
        case .restingHR:
            let recs = ZeppOSParsers.parseRestingHR(bytes)
            healthStore.mergeRestingHR(recs)
            store.log("Health", "Resting HR: \(recs.count) day record(s) synced.")
        case .sleepSession:
            let recs = ZeppOSParsers.parseSleepSessions(bytes)
            healthStore.mergeSleepSessions(recs)
            store.log("Health", "Sleep sessions: \(recs.count) synced.")
        case .sportsSummaries:
            let rec = WorkoutSummaryRecord(timestamp: start, rawByteCount: bytes.count, rawHexPreview: bytes.prefix(24).hexString)
            healthStore.mergeWorkouts([rec])
            store.log("Health", "Workouts: received \(bytes.count) bytes summary — queuing GPS/details fetch.")
            if !fetchQueue.contains(.sportsDetails) {
                fetchQueue.insert(.sportsDetails, at: 0)
            }
        case .sportsDetails:
            let track = WorkoutGPXParser.parseDetails(bytes)
            healthStore.attachWorkoutTrack(track, timestamp: start)
            store.log("Health", "Workout details: \(track.points.count) pts, \(track.gpsPointCount) GPS pts, \(track.laps.count) lap(s).")
        }
    }

    // MARK: - Low-level Zepp Chunked Transport

    private func sendZepp(endpoint: UInt16, payload: Data, encrypt: Bool) {
        guard let p = activePeripheral, p.state == .connected,
              let ch = characteristicsByKey["FEE0|\(BLEConstants.zeppChunkedWrite.uuidString)"] else {
            return
        }
        encoder.maxWriteChunk = max(20, p.maximumWriteValueLength(for: .withoutResponse))
        let chunks = encoder.encode(endpoint: endpoint, payload: payload, encrypt: encrypt)
        for chunk in chunks {
            p.writeValue(chunk, for: ch, type: .withoutResponse)
        }
    }

    private func handleZeppPayload(endpoint: UInt16, payload: Data) {
        let b = [UInt8](payload)
        guard !b.isEmpty else { return }

        switch endpoint {
        case 0x0082: // Authentication
            guard b.count >= 3, b[0] == 0x10 else { return }
            if b[1] == 0x04 && b[2] == 0x01 && b.count >= 67, let secretKey = activeAuthKeyData {
                let remoteRandom = Data(b[3..<19])
                let remotePub = Data(b[19..<67])
                guard let sharedEC = ECDHB163.generateSharedSecret(privateKey: privateEC, remotePublicKey: remotePub) else {
                    zeppAuthState = .failed
                    zeppAuthError = "Watch public key validation failed."
                    store.log("Auth", zeppAuthError!, isError: true)
                    return
                }
                let sBytes = [UInt8](sharedEC)
                let seq = ZeppOSParsers.uint32LE(sBytes, 0)
                var sessionAES = Data(count: 16)
                for i in 0..<16 { sessionAES[i] = sBytes[i + 8] ^ secretKey[i] }
                encoder.setEncryptionParameters(sequenceNumber: seq, sharedSessionKey: sessionAES)
                decoder.setEncryptionParameters(sharedSessionKey: sessionAES)

                guard let enc1 = ZeppCrypto.encryptAES128ECB(remoteRandom, key: secretKey),
                      let enc2 = ZeppCrypto.encryptAES128ECB(remoteRandom, key: sessionAES) else {
                    zeppAuthState = .failed
                    zeppAuthError = "AES-128 challenge encryption failed."
                    return
                }
                var resp = Data([0x05])
                resp.append(enc1)
                resp.append(enc2)
                sendZepp(endpoint: 0x0082, payload: resp, encrypt: false)
            } else if b[1] == 0x05 && b[2] == 0x01 {
                zeppAuthState = .authenticated
                zeppAuthError = nil
                statusMessage = "Authenticated · Full Zepp OS access unlocked"
                store.log("Auth", "Authenticated with Amazfit GTR 4 New!")
                // Phase 2: Request supported Zepp OS services list
                sendZepp(endpoint: 0x0000, payload: Data([0x03]), encrypt: false)
            } else {
                zeppAuthState = .failed
                zeppAuthError = b[2] == 0x25 ? "Auth key rejected (0x25) — check your key." : "Auth failed (status 0x\(String(format: "%02x", b[2])))."
                statusMessage = zeppAuthError!
                store.log("Auth", zeppAuthError!, isError: true)
            }

        case 0x0000: // Services Directory
            guard b.count >= 3, b[0] == 0x04 else { return }
            let count = Int(ZeppOSParsers.uint16LE(b, 1))
            var list: [ZeppEndpointInfo] = []
            var idx = 3
            while idx + 2 < b.count && list.count < count {
                let ep = ZeppOSParsers.uint16LE(b, idx)
                let enc = b[idx + 2] != 0
                encryptedEndpoints[ep] = enc
                list.append(ZeppEndpointInfo(endpoint: ep, encrypted: enc))
                idx += 3
            }
            healthStore.setSupportedEndpoints(list)
            store.log("ZeppOS", "Discovered \(list.count) Zepp OS services on watch.")

            // Initialize supported services
            if encryptedEndpoints[0x0029] != nil { requestDetailedBattery() }
            if encryptedEndpoints[0x0016] != nil { requestStepsNow() }
            if encryptedEndpoints[0x000F] != nil { requestAlarms() }
            if encryptedEndpoints[0x001A] != nil {
                sendZepp(endpoint: 0x001A, payload: Data([0x01]), encrypt: encryptedEndpoints[0x001A] ?? true)
            }
            // Kick off a quick non-destructive health sync automatically
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self = self, self.zeppAuthState == .authenticated, !self.isSyncingHealth else { return }
                self.syncAllHealthData(daysBack: 7)
            }

        case 0x0029: // Detailed Battery
            if let info = ZeppOSParsers.parseDetailedBattery(payload) {
                batteryLevel = info.level
                isCharging = info.isCharging
                healthStore.setDetailedBattery(info)
                store.recordBattery(info.level)
                store.log("Battery", "\(info.level)% (\(info.isCharging ? "Charging" : "On battery"))")
            }

        case 0x0016: // Steps
            if b[0] == 0x04 && b.count >= 5 {
                let steps = Int(ZeppOSParsers.uint16LE(b, 3))
                healthStore.setLiveSteps(steps)
                store.log("Steps", "Steps today: \(steps)")
            } else if b[0] == 0x07 && b.count >= 4 {
                let steps = Int(ZeppOSParsers.uint16LE(b, 2))
                healthStore.setLiveSteps(steps)
            }

        case 0x001D: // Heart Rate / Sleep events
            if b[0] == 0x06 && b.count >= 2 {
                lastSleepEventText = b[1] == 0x01 ? "Fell asleep" : "Woke up"
                store.log("Sleep", "Watch event: \(lastSleepEventText!)")
            }

        case 0x000F: // Alarms
            if b[0] == 0x0A {
                let alarms = ZeppOSParsers.parseAlarms(payload)
                healthStore.setAlarms(alarms)
                store.log("Alarms", "Synced \(alarms.count) alarm(s) from watch.")
            } else if b[0] == 0x0F {
                requestAlarms()
            }

        case 0x000E: // Weather ACK
            if b.count >= 2 && b[0] == 0x0A {
                store.log("Weather", "Watch acknowledged weather location (status \(b[1])).")
            }

        case 0x0047: // Time ACK
            if b.count >= 2 && b[0] == 0x06 {
                store.log("Time", "Watch clock synced (ACK \(b[1])).")
                readCharacteristic(serviceUUID: "FEE0", charUUID: "2A2B")
            }

        case 0x004B: // Activity fetch control response
            handleActivityControl(payload)

        default:
            break
        }
    }

    // MARK: - Helpers

    private func connectPeripheral(_ peripheral: CBPeripheral) {
        activePeripheral = peripheral
        peripheral.delegate = self
        characteristicsByKey.removeAll()
        gattServices.removeAll()
        heartRateSubscribed = false
        zeppAuthState = .idle
        connectionState = .connecting
        connectedName = peripheral.name ?? "Amazfit Watch"
        connectedID = peripheral.identifier
        statusMessage = "Connecting to \(peripheral.name ?? "watch")…"
        store.log("BLE", "Connecting to \(peripheral.name ?? peripheral.identifier.uuidString)…")
        central.connect(peripheral, options: nil)
    }

    private func startPolling() {
        rssiTimer?.invalidate()
        rssiTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.activePeripheral?.readRSSI() }
        }
        clockTimer?.invalidate()
        clockTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let p = self.activePeripheral, p.state == .connected,
                      let ch = self.characteristicsByKey["FEE0|2A2B"] else { return }
                p.readValue(for: ch)
            }
        }
    }

    private func stopTimers() {
        rssiTimer?.invalidate(); rssiTimer = nil
        clockTimer?.invalidate(); clockTimer = nil
        hrContinueTimer?.invalidate(); hrContinueTimer = nil
    }

    private func updateStateMessage() {
        switch central.state {
        case .poweredOn:
            if connectionState != .connected && connectionState != .connecting && connectionState != .scanning {
                connectionState = .idle
                statusMessage = "Bluetooth ready."
            }
        case .poweredOff:
            stopTimers()
            connectionState = .bluetoothOff
            statusMessage = "Turn on Bluetooth on your Mac."
        case .unauthorized:
            connectionState = .unauthorized
            statusMessage = "Allow Bluetooth in System Settings → Privacy & Security."
        default:
            statusMessage = "Waiting for Bluetooth…"
        }
    }

    private func makeProperties(for ch: CBCharacteristic) -> [String] {
        var props: [String] = []
        if ch.properties.contains(.read) { props.append("R") }
        if ch.properties.contains(.write) { props.append("W") }
        if ch.properties.contains(.writeWithoutResponse) { props.append("WNR") }
        if ch.properties.contains(.notify) { props.append("N") }
        if ch.properties.contains(.indicate) { props.append("I") }
        return props
    }

    private func updateGATTCharacteristic(serviceUUID: String, charUUID: String, isNotifying: Bool? = nil, valueHex: String? = nil, valueText: String? = nil, errorText: String? = nil) {
        guard let sIdx = gattServices.firstIndex(where: { $0.uuid == serviceUUID }),
              let cIdx = gattServices[sIdx].characteristics.firstIndex(where: { $0.uuid == charUUID }) else { return }
        if let n = isNotifying { gattServices[sIdx].characteristics[cIdx].isNotifying = n }
        if let h = valueHex { gattServices[sIdx].characteristics[cIdx].lastValueHex = h }
        if let t = valueText { gattServices[sIdx].characteristics[cIdx].lastValueText = t }
        gattServices[sIdx].characteristics[cIdx].lastError = errorText
        gattServices[sIdx].characteristics[cIdx].lastUpdated = Date()
    }
}

// MARK: - CBCentralManagerDelegate

extension BluetoothManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            updateStateMessage()
            if central.state == .poweredOn && !hasAttemptedAutoConnect && autoConnectEnabled {
                hasAttemptedAutoConnect = true
                startScan(duration: 15)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advName = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let connectable = (advertisementData[CBAdvertisementDataIsConnectable] as? Bool) ?? false
        let mfgData = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data) ?? Data()
        let mfgHex = mfgData.hexString
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString } ?? []
        let rssiInt = RSSI.intValue
        let isHuamiVendor: Bool = {
            guard mfgData.count >= 2 else { return false }
            return (UInt16(mfgData[0]) | (UInt16(mfgData[1]) << 8)) == BLEConstants.huamiCompanyID
        }()
        let isHuami = isHuamiVendor
            || advName.localizedCaseInsensitiveContains("amazfit")
            || advName.localizedCaseInsensitiveContains("zepp")
            || advName.localizedCaseInsensitiveContains("gtr")
            || serviceUUIDs.contains("FEE0")

        Task { @MainActor in
            let entry = DiscoveredWatch(
                id: peripheral.identifier,
                name: advName.isEmpty ? (isHuami ? "Amazfit Watch" : "Unnamed BLE Device") : advName,
                rssi: rssiInt,
                isConnectable: connectable,
                manufacturerHex: mfgHex,
                serviceUUIDs: serviceUUIDs,
                isHuami: isHuami,
                lastSeen: Date()
            )
            if let idx = discoveredWatches.firstIndex(where: { $0.id == entry.id }) {
                var m = discoveredWatches[idx]
                m.rssi = rssiInt; m.lastSeen = Date()
                if !advName.isEmpty { m.name = advName }
                if connectable { m.isConnectable = true }
                if !mfgHex.isEmpty { m.manufacturerHex = mfgHex }
                if !serviceUUIDs.isEmpty { m.serviceUUIDs = Array(Set(m.serviceUUIDs + serviceUUIDs)).sorted() }
                m.isHuami = m.isHuami || isHuami
                discoveredWatches[idx] = m
            } else {
                discoveredWatches.append(entry)
            }
            discoveredWatches.sort {
                if $0.isHuami != $1.isHuami { return $0.isHuami && !$1.isHuami }
                return $0.rssi > $1.rssi
            }
            if autoConnectEnabled, connectionState == .scanning, isHuami, connectable,
               activePeripheral?.state != .connected, activePeripheral?.state != .connecting {
                connect(to: discoveredWatches.first(where: { $0.id == peripheral.identifier }) ?? entry)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            connectionState = .connected
            connectedName = peripheral.name ?? "Amazfit GTR 4 New"
            connectedID = peripheral.identifier
            deviceInfo.modelName = connectedName ?? deviceInfo.modelName
            deviceInfo.peripheralID = peripheral.identifier.uuidString
            deviceInfo.mtuWithoutResponse = peripheral.maximumWriteValueLength(for: .withoutResponse)
            deviceInfo.mtuWithResponse = peripheral.maximumWriteValueLength(for: .withResponse)
            statusMessage = "Connected · discovering services…"
            store.log("BLE", "Connected to \(connectedName ?? "watch").")
            peripheral.readRSSI()
            peripheral.discoverServices(nil)
            startPolling()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            stopTimers()
            connectionState = .error
            statusMessage = "Connection failed: \(error?.localizedDescription ?? "Unknown")"
            store.log("BLE", statusMessage, isError: true)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            stopTimers()
            heartRateSubscribed = false
            zeppAuthState = .idle
            realtimeHRActive = false
            realtimeStepsActive = false
            isFindingWatch = false
            isSyncingHealth = false
            connectionState = .idle
            statusMessage = error.map { "Disconnected: \($0.localizedDescription)" } ?? "Disconnected."
            store.log("BLE", statusMessage, isError: error != nil)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BluetoothManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard error == nil else { return }
        let val = RSSI.intValue
        Task { @MainActor in currentRSSI = val; store.recordRSSI(val) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        Task { @MainActor in
            gattServices = services.map { s in
                GATTServiceInfo(id: s.uuid.uuidString, uuid: s.uuid.uuidString, friendlyName: BLEConstants.serviceNames[s.uuid.uuidString] ?? "Custom Service", characteristics: [])
            }
            for s in services { peripheral.discoverCharacteristics(nil, for: s) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let sID = service.uuid.uuidString
        guard error == nil, let chars = service.characteristics else { return }
        Task { @MainActor in
            var infos: [GATTCharacteristicInfo] = []
            for ch in chars {
                let cID = ch.uuid.uuidString
                characteristicsByKey["\(sID)|\(cID)"] = ch
                infos.append(GATTCharacteristicInfo(
                    id: "\(sID)|\(cID)",
                    serviceUUID: sID,
                    uuid: cID,
                    friendlyName: BLEConstants.characteristicNames[cID] ?? "Characteristic",
                    properties: makeProperties(for: ch),
                    isNotifying: ch.isNotifying,
                    requiresAuth: BLEConstants.authRequiredUUIDs.contains(cID)
                ))

                if ch.properties.contains(.read), !BLEConstants.authRequiredUUIDs.contains(cID) {
                    peripheral.readValue(for: ch)
                }
                if ch.uuid == BLEConstants.batteryLevel
                    || ch.uuid == BLEConstants.heartRateMeasurement
                    || ch.uuid == BLEConstants.zeppChunkedRead {
                    if ch.properties.contains(.notify) {
                        peripheral.setNotifyValue(true, for: ch)
                    }
                }
            }
            if let sIdx = gattServices.firstIndex(where: { $0.uuid == sID }) {
                gattServices[sIdx].characteristics = infos
            }
            lastSyncTime = Date()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let sID = characteristic.service?.uuid.uuidString ?? ""
        let cID = characteristic.uuid.uuidString
        let isNotifying = characteristic.isNotifying
        let errText = error?.localizedDescription
        Task { @MainActor in
            if characteristic.uuid == BLEConstants.heartRateMeasurement {
                heartRateSubscribed = (error == nil && isNotifying)
            }
            updateGATTCharacteristic(serviceUUID: sID, charUUID: cID, isNotifying: isNotifying, errorText: errText)
            if characteristic.uuid == BLEConstants.zeppChunkedRead, error == nil, isNotifying, authKeyLoaded, zeppAuthState == .idle {
                startZeppAuthentication()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let sID = characteristic.service?.uuid.uuidString ?? ""
        let cID = characteristic.uuid.uuidString
        let data = characteristic.value
        let errText = error?.localizedDescription

        Task { @MainActor in
            if let errText = errText {
                updateGATTCharacteristic(serviceUUID: sID, charUUID: cID, errorText: errText)
                return
            }
            guard let data = data else { return }

            // Handle Zepp OS V2 chunked responses
            if characteristic.uuid == BLEConstants.zeppChunkedRead {
                let res = decoder.decode(data)
                if let ack = res.ackPacket {
                    peripheral.writeValue(ack, for: characteristic, type: .withoutResponse)
                }
                if let ep = res.endpoint, let payload = res.payload {
                    handleZeppPayload(endpoint: ep, payload: payload)
                }
                return
            }
            if characteristic.uuid == BLEConstants.huamiChar04 {
                handleActivityControl(data)
                return
            }
            if characteristic.uuid == BLEConstants.huamiChar05 {
                handleActivityData(data)
                return
            }

            let hex = "0x" + data.hexString
            var decodedText: String? = BLEDecoders.printableString(data)

            switch characteristic.uuid {
            case BLEConstants.batteryLevel:
                if let level = data.first {
                    batteryLevel = Int(level)
                    decodedText = "\(level)%"
                    store.recordBattery(Int(level))
                }
            case BLEConstants.heartRateMeasurement:
                if let hr = BLEDecoders.decodeHeartRate(data) {
                    if hr.bpm > 0 {
                        liveHeartRate = hr.bpm
                        sensorContact = hr.sensorContact
                        lastHeartRateAt = Date()
                        decodedText = "\(hr.bpm) BPM"
                        store.recordHeartRate(bpm: hr.bpm, sensorContact: hr.sensorContact)
                        if oneShotHR {
                            oneShotHR = false
                            setRealtimeHeartRate(false)
                        }
                    }
                }
            case BLEConstants.currentTime:
                if let date = BLEDecoders.decodeCurrentTime(data) {
                    watchTime = date
                    clockDriftSeconds = date.timeIntervalSinceNow
                    decodedText = DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .medium)
                    store.recordClockDrift(watchTime: date)
                }
            case BLEConstants.systemID:
                deviceInfo.systemID = hex; decodedText = hex
            case BLEConstants.serialNumber:
                deviceInfo.serialNumber = decodedText ?? hex
            case BLEConstants.hardwareRevision:
                deviceInfo.hardwareRevision = decodedText ?? hex
            case BLEConstants.softwareRevision:
                deviceInfo.softwareRevision = decodedText ?? hex
            case BLEConstants.pnpID:
                deviceInfo.pnpIDHex = hex
                if let pnp = BLEDecoders.decodePnPID(data) {
                    deviceInfo.vendorID = pnp.vendor
                    deviceInfo.productID = pnp.product
                    deviceInfo.productVersion = pnp.version
                    decodedText = "\(pnp.vendor), PID \(pnp.product)"
                }
            case BLEConstants.newAlert:
                deviceInfo.alertNotificationByte = hex; decodedText = hex
            case BLEConstants.huamiAuthRead:
                deviceInfo.huamiFedeHex = hex; decodedText = "\(data.count) bytes"
            default:
                break
            }

            updateGATTCharacteristic(serviceUUID: sID, charUUID: cID, valueHex: hex, valueText: decodedText)
            store.updateDevice(id: deviceInfo.peripheralID, name: deviceInfo.modelName, info: deviceInfo)
            lastSyncTime = Date()
        }
    }
}
