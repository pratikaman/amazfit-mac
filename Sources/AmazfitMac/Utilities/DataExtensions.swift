import Foundation

extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }

    var colonHexString: String {
        map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    init?(hexString: String) {
        let cleaned = hexString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard cleaned.count % 2 == 0, !cleaned.isEmpty else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(cleaned.count / 2)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2)
            guard let byte = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
            bytes.append(byte)
            idx = next
        }
        self.init(bytes)
    }
}

enum BLEDecoders {
    /// Decodes Bluetooth SIG Current Time Service (0x2A2B)
    static func decodeCurrentTime(_ data: Data) -> Date? {
        guard data.count >= 7 else { return nil }
        let bytes = [UInt8](data)
        let year = Int(bytes[0]) | (Int(bytes[1]) << 8)
        let month = Int(bytes[2])
        let day = Int(bytes[3])
        let hour = Int(bytes[4])
        let minute = Int(bytes[5])
        let second = Int(bytes[6])
        guard year >= 2000, (1...12).contains(month), (1...31).contains(day) else { return nil }

        var comps = DateComponents()
        comps.calendar = Calendar.current
        comps.timeZone = TimeZone.current
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        return comps.date
    }

    /// Decodes Bluetooth SIG Heart Rate Measurement (0x2A37)
    static func decodeHeartRate(_ data: Data) -> (bpm: Int, sensorContact: Bool?)? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        let flags = bytes[0]
        let is16Bit = (flags & 0x01) != 0
        let contactSupported = (flags & 0x04) != 0
        let contactDetected = (flags & 0x02) != 0
        let bpm: Int
        if is16Bit {
            guard data.count >= 3 else { return nil }
            bpm = Int(bytes[1]) | (Int(bytes[2]) << 8)
        } else {
            bpm = Int(bytes[1])
        }
        return (bpm, contactSupported ? contactDetected : nil)
    }

    /// Decodes Bluetooth SIG PnP ID (0x2A50)
    static func decodePnPID(_ data: Data) -> (vendor: String, product: String, version: String)? {
        guard data.count >= 7 else { return nil }
        let bytes = [UInt8](data)
        let vendorID = UInt16(bytes[1]) | (UInt16(bytes[2]) << 8)
        let productID = UInt16(bytes[3]) | (UInt16(bytes[4]) << 8)
        let version = UInt16(bytes[5]) | (UInt16(bytes[6]) << 8)
        let vendorName = vendorID == 0x0157 ? "0x0157 (Huami / Amazfit)" : String(format: "0x%04X", vendorID)
        return (
            vendor: vendorName,
            product: String(format: "0x%04X", productID),
            version: String(format: "%d.%d.%d", (version >> 8) & 0xFF, (version >> 4) & 0x0F, version & 0x0F)
        )
    }

    /// Extracts likely device address from Huami manufacturer payload if present (last 6 bytes)
    static func decodeHuamiAddress(from mfgData: Data) -> String? {
        guard mfgData.count >= 8 else { return nil }
        let bytes = [UInt8](mfgData)
        let vendor = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        guard vendor == BLEConstants.huamiCompanyID else { return nil }
        let tail = bytes.suffix(6)
        return tail.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    static func printableString(_ data: Data) -> String? {
        guard !data.isEmpty,
              let s = String(data: data, encoding: .utf8),
              s.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0.isPunctuation || $0.isSymbol || $0 == " ") })
        else { return nil }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func signalQuality(rssi: Int) -> (label: String, bars: Int) {
        switch rssi {
        case -55...0: return ("Excellent", 4)
        case -67..<(-55): return ("Good", 3)
        case -80..<(-67): return ("Fair", 2)
        default: return ("Weak", 1)
        }
    }

    static func formatDrift(_ seconds: Double) -> String {
        if abs(seconds) < 1.0 {
            return String(format: "%+.0f ms", seconds * 1000)
        }
        return String(format: "%+.1f s", seconds)
    }
}
