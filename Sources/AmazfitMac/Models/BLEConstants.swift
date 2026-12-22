import Foundation
import CoreBluetooth

enum BLEConstants {
    static let huamiCompanyID: UInt16 = 0x0157

    // Standard Services
    static let deviceInfoService = CBUUID(string: "180A")
    static let batteryService = CBUUID(string: "180F")
    static let heartRateService = CBUUID(string: "180D")
    static let alertNotificationService = CBUUID(string: "1811")

    // Huami / Zepp Proprietary Services
    static let huamiPrimaryService = CBUUID(string: "FEE0")
    static let huamiSecondaryService = CBUUID(string: "FEE1")
    static let dfuService = CBUUID(string: "00001530-0000-3512-2118-0009AF100700")
    static let extraService3802 = CBUUID(string: "3802")

    // Standard Characteristics
    static let systemID = CBUUID(string: "2A23")
    static let serialNumber = CBUUID(string: "2A25")
    static let hardwareRevision = CBUUID(string: "2A27")
    static let softwareRevision = CBUUID(string: "2A28")
    static let pnpID = CBUUID(string: "2A50")
    static let batteryLevel = CBUUID(string: "2A19")
    static let heartRateMeasurement = CBUUID(string: "2A37")
    static let newAlert = CBUUID(string: "2A46")
    static let currentTime = CBUUID(string: "2A2B")

    // Huami / Zepp Characteristics (observed on Amazfit GTR 4 New)
    static let huamiChar01 = CBUUID(string: "00000001-0000-3512-2118-0009AF100700")
    static let huamiChar02 = CBUUID(string: "00000002-0000-3512-2118-0009AF100700")
    static let huamiChar04 = CBUUID(string: "00000004-0000-3512-2118-0009AF100700")
    static let huamiChar05 = CBUUID(string: "00000005-0000-3512-2118-0009AF100700")
    static let huamiChar06 = CBUUID(string: "00000006-0000-3512-2118-0009AF100700")
    static let zeppChunkedWrite = CBUUID(string: "00000016-0000-3512-2118-0009AF100700")
    static let zeppChunkedRead = CBUUID(string: "00000017-0000-3512-2118-0009AF100700")
    static let huamiAuthWrite = CBUUID(string: "FEDD")
    static let huamiAuthRead = CBUUID(string: "FEDE")

    static let serviceNames: [String: String] = [
        "180A": "Device Information",
        "180F": "Battery Service",
        "180D": "Heart Rate Service",
        "1811": "Alert Notification",
        "FEE0": "Huami / Zepp OS Primary",
        "FEE1": "Huami / Zepp Secondary",
        "00001530-0000-3512-2118-0009AF100700": "DFU / Watchface Transfer",
        "3802": "Zepp Auxiliary (3802)",
        "CC353442-BE58-4EA2-876E-11D8D6976366": "Zepp Custom Channel"
    ]

    static let characteristicNames: [String: String] = [
        "2A23": "System ID",
        "2A25": "Serial Number",
        "2A27": "Hardware Revision",
        "2A28": "Firmware / Software Rev",
        "2A50": "PnP ID",
        "2A19": "Battery Level",
        "2A37": "Heart Rate Measurement",
        "2A46": "New Alert",
        "2A2B": "Current Time",
        "00000001-0000-3512-2118-0009AF100700": "Huami Control 01",
        "00000002-0000-3512-2118-0009AF100700": "Huami Notify 02",
        "00000004-0000-3512-2118-0009AF100700": "Huami Activity Data 04",
        "00000005-0000-3512-2118-0009AF100700": "Huami Fetch 05",
        "00000006-0000-3512-2118-0009AF100700": "Huami Device Config 06 (Auth)",
        "00000016-0000-3512-2118-0009AF100700": "Zepp OS V2 Chunked TX/RX (16)",
        "00000017-0000-3512-2118-0009AF100700": "Zepp OS V2 Chunked RX/TX (17)",
        "00001531-0000-3512-2118-0009AF100700": "DFU Control Point",
        "00001532-0000-3512-2118-0009AF100700": "DFU Packet Data",
        "FEDD": "Huami Auth Write",
        "FEDE": "Huami Auth Read",
        "4A02": "Zepp Aux Channel (4A02)",
        "C551C36A-0377-4A29-9657-74FFB655A188": "Zepp Custom Endpoint"
    ]

    static let authRequiredUUIDs: Set<String> = [
        "00000006-0000-3512-2118-0009AF100700"
    ]

    static let authKeyFilePath: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.config/amazfit-mac/auth_key"
    }()
}
