import Foundation

enum ZeppOSParsers {
    static func uint16LE(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    static func uint32LE(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o])
            | (UInt32(b[o + 1]) << 8)
            | (UInt32(b[o + 2]) << 16)
            | (UInt32(b[o + 3]) << 24)
    }

    static func floatLE(_ b: [UInt8], _ o: Int) -> Float {
        Float(bitPattern: uint32LE(b, o))
    }

    /// Parses Huami/Zepp raw 8-byte timestamp (yearLE, month, day, hour, min, sec, tzQuarterHours).
    static func parseRawCalendar(_ data: Data) -> Date? {
        guard data.count >= 6 else { return nil }
        let b = [UInt8](data)
        let year = Int(uint16LE(b, 0))
        let month = Int(b[2])
        let day = Int(b[3])
        let hour = Int(b[4])
        let minute = Int(b[5])
        let second = b.count >= 7 ? Int(b[6]) : 0
        guard (2000...2100).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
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

    /// Builds 8-byte Huami fetch timestamp (yearLE, month, day, hour, min, sec=0, tzQuarterHours).
    static func encodeFetchTimestamp(_ date: Date) -> Data {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let yr = UInt16(c.year ?? 2026)
        let tzQuarter = Int8(clamping: TimeZone.current.secondsFromGMT(for: date) / 900)
        return Data([
            UInt8(yr & 0xFF), UInt8((yr >> 8) & 0xFF),
            UInt8(c.month ?? 1),
            UInt8(c.day ?? 1),
            UInt8(c.hour ?? 0),
            UInt8(c.minute ?? 0),
            0x00,
            UInt8(bitPattern: tzQuarter)
        ])
    }

    /// Builds 11-byte BLE Current Time Service payload for ZeppOsTimeService (0x0047).
    static func encodeCurrentTime(_ date: Date) -> Data {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: date)
        let yr = UInt16(c.year ?? 2026)
        // Calendar weekday: 1=Sun..7=Sat -> CTS: 1=Mon..7=Sun
        let wd = c.weekday ?? 1
        let ctsDayOfWeek = UInt8(wd == 1 ? 7 : wd - 1)
        let tzQuarter = Int8(clamping: TimeZone.current.secondsFromGMT(for: date) / 900)
        return Data([
            UInt8(yr & 0xFF), UInt8((yr >> 8) & 0xFF),
            UInt8(c.month ?? 1),
            UInt8(c.day ?? 1),
            UInt8(c.hour ?? 0),
            UInt8(c.minute ?? 0),
            UInt8(c.second ?? 0),
            ctsDayOfWeek,
            0x00, // fractions256
            0x00, // adjustReason
            UInt8(bitPattern: tzQuarter)
        ])
    }

    static func parseDetailedBattery(_ payload: Data) -> DetailedBatteryInfo? {
        guard payload.count >= 4 else { return nil }
        let b = [UInt8](payload.dropFirst()) // skip CMD_BATTERY_REPLY (0x04)
        let level = Int(b[1])
        let isCharging = (b[2] == 1)
        let lastChargeTime = b.count >= 18 ? parseRawCalendar(Data(b[10..<18])) : nil
        let lastChargeLevel = b.count >= 20 ? Int(b[19]) : nil
        return DetailedBatteryInfo(
            level: max(0, min(100, level)),
            isCharging: isCharging,
            lastChargeTime: lastChargeTime,
            lastChargeLevel: lastChargeLevel,
            updatedAt: Date()
        )
    }

    static func parseAlarms(_ payload: Data) -> [WatchAlarm] {
        guard payload.count >= 2, payload[0] == 0x0A else { return [] }
        let b = [UInt8](payload)
        let count = Int(b[1])
        guard b.count >= 2 + count * 10 else { return [] }
        var out: [WatchAlarm] = []
        for i in 0..<count {
            let o = 2 + i * 10
            let flags = b[o]
            out.append(WatchAlarm(
                position: Int(b[o + 1]),
                hour: Int(b[o + 2]),
                minute: Int(b[o + 3]),
                isEnabled: (flags & 0x04) != 0,
                smartWakeup: (flags & 0x01) != 0,
                repetitionMask: b[o + 4]
            ))
        }
        return out
    }

    static func parseActivitySamples(start: Date, bytes: Data) -> [MinuteActivitySample] {
        guard bytes.count >= 8, bytes.count % 8 == 0 else { return [] }
        let b = [UInt8](bytes)
        var out: [MinuteActivitySample] = []
        out.reserveCapacity(b.count / 8)
        var ts = start
        for i in stride(from: 0, to: b.count, by: 8) {
            out.append(MinuteActivitySample(
                timestamp: ts,
                rawKind: Int(b[i]),
                intensity: Int(b[i + 1]),
                steps: Int(b[i + 2]),
                heartRate: Int(b[i + 3]),
                sleep: Int(b[i + 5]),
                deepSleep: Int(b[i + 6]),
                remSleep: Int(b[i + 7])
            ))
            ts = ts.addingTimeInterval(60)
        }
        return out
    }

    static func parseSpO2(_ bytes: Data) -> [SpO2Record] {
        guard bytes.count >= 66, (bytes.count - 1) % 65 == 0 else { return [] }
        let b = [UInt8](bytes)
        guard b[0] == 2 else { return [] }
        var out: [SpO2Record] = []
        var o = 1
        while o + 65 <= b.count {
            let ts = Date(timeIntervalSince1970: TimeInterval(uint32LE(b, o)))
            let raw = Int8(bitPattern: b[o + 4])
            let isAuto = raw < 0
            let val = isAuto ? Int(raw) + 128 : Int(raw)
            if (50...100).contains(val) {
                out.append(SpO2Record(timestamp: ts, value: val, isAutomatic: isAuto))
            }
            o += 65
        }
        return out
    }

    static func parseStressAuto(start: Date, bytes: Data) -> [StressRecord] {
        var out: [StressRecord] = []
        var ts = start
        for byte in bytes {
            if byte != 0xFF {
                out.append(StressRecord(timestamp: ts, value: Int(byte)))
            }
            ts = ts.addingTimeInterval(60)
        }
        return out
    }

    static func parsePAI(_ bytes: Data) -> [PAIRecord] {
        guard bytes.count >= 102, bytes.count % 102 == 0 else { return [] }
        let b = [UInt8](bytes)
        var out: [PAIRecord] = []
        var o = 0
        while o + 102 <= b.count {
            let type = b[o]
            if type == 5 {
                let ts = Date(timeIntervalSince1970: TimeInterval(uint32LE(b, o + 1)))
                out.append(PAIRecord(
                    timestamp: ts,
                    paiLow: floatLE(b, o + 37),
                    paiModerate: floatLE(b, o + 41),
                    paiHigh: floatLE(b, o + 45),
                    timeLow: Int(uint16LE(b, o + 49)),
                    timeModerate: Int(uint16LE(b, o + 51)),
                    timeHigh: Int(uint16LE(b, o + 53)),
                    paiToday: floatLE(b, o + 55),
                    paiTotal: floatLE(b, o + 59)
                ))
            }
            o += 102
        }
        return out
    }

    static func parseHRV(_ bytes: Data) -> [HRVRecord] {
        guard bytes.count >= 6, bytes.count % 6 == 0 else { return [] }
        let b = [UInt8](bytes)
        var out: [HRVRecord] = []
        for o in stride(from: 0, to: b.count, by: 6) {
            let ts = Date(timeIntervalSince1970: TimeInterval(uint32LE(b, o)))
            let val = Int(b[o + 5])
            if val > 0 { out.append(HRVRecord(timestamp: ts, value: val)) }
        }
        return out
    }

    static func parseRestingHR(_ bytes: Data) -> [RestingHRRecord] {
        guard bytes.count >= 6, bytes.count % 6 == 0 else { return [] }
        let b = [UInt8](bytes)
        var out: [RestingHRRecord] = []
        for o in stride(from: 0, to: b.count, by: 6) {
            let ts = Date(timeIntervalSince1970: TimeInterval(uint32LE(b, o)))
            let bpm = Int(b[o + 5])
            if (30...220).contains(bpm) { out.append(RestingHRRecord(timestamp: ts, bpm: bpm)) }
        }
        return out
    }

    static func parseSleepSessions(_ bytes: Data) -> [SleepSessionRecord] {
        guard bytes.count >= 594, bytes.count % 594 == 0 else { return [] }
        let b = [UInt8](bytes)
        var out: [SleepSessionRecord] = []
        for o in stride(from: 0, to: b.count, by: 594) {
            let ts = Date(timeIntervalSince1970: TimeInterval(uint32LE(b, o)))
            let preview = Data(b[o..<min(o + 24, b.count)]).hexString
            out.append(SleepSessionRecord(timestamp: ts, rawByteCount: 594, rawHexPreview: preview))
        }
        return out
    }
}
