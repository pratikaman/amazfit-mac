import Foundation

struct TrackPoint: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    let timestamp: Date
    var latitude: Double?
    var longitude: Double?
    var altitudeMeters: Double?
    var heartRate: Int?
    var cadence: Int?
    var speedMps: Double?
    var distanceMeters: Double?
    var segmentIndex: Int = 0
}

struct WorkoutLap: Identifiable, Codable, Equatable {
    var id: Int { number }
    let number: Int
    let avgHR: Int
    let paceSecPerKm: Int
    let calories: Int
    let distanceMeters: Int
    let durationMs: Int
}

struct ParsedWorkoutTrack: Codable, Equatable {
    var points: [TrackPoint] = []
    var laps: [WorkoutLap] = []
    var gpsPointCount: Int = 0
    var maxDistanceMeters: Double = 0
    var avgHeartRate: Int?
    var maxHeartRate: Int?
}

/// Swift port of Gadgetbridge's ZeppOsActivityDetailsParser (ASN.1 BER TLV stream).
enum WorkoutGPXParser {
    private static let huamiDivisor: Double = 3_000_000.0

    static func parseDetails(_ data: Data) -> ParsedWorkoutTrack {
        let bytes = [UInt8](data)
        var pos = 0
        var track = ParsedWorkoutTrack()

        var timestampMs: Int64 = 0
        var offsetMs: Int64 = 0
        var rawLon: Int32 = 0
        var rawLat: Int32 = 0
        var currentAlt: Double?
        var currentHR: Int?
        var currentCadence: Int?
        var currentSpeed: Double?
        var currentDist: Double?
        var segmentIdx = 0

        func flushPoint() {
            guard timestampMs > 0 else { return }
            let roundedSec = (Double(timestampMs + offsetMs) / 1000.0).rounded()
            let ts = Date(timeIntervalSince1970: roundedSec)
            let lat = rawLat != 0 ? Double(rawLat) / huamiDivisor : nil
            let lon = rawLon != 0 ? Double(rawLon) / huamiDivisor : nil
            let pt = TrackPoint(
                timestamp: ts,
                latitude: lat,
                longitude: lon,
                altitudeMeters: currentAlt,
                heartRate: currentHR,
                cadence: currentCadence,
                speedMps: currentSpeed,
                distanceMeters: currentDist,
                segmentIndex: segmentIdx
            )
            if let last = track.points.last, last.timestamp == ts, last.segmentIndex == segmentIdx {
                track.points[track.points.count - 1] = pt
            } else {
                track.points.append(pt)
            }
        }

        func readTag() -> Int? {
            guard pos < bytes.count else { return nil }
            let first = Int(bytes[pos]); pos += 1
            if (first & 0x1F) != 0x1F { return first }
            var tag = first
            while pos < bytes.count {
                let b = Int(bytes[pos]); pos += 1
                tag = (tag << 8) | b
                if (b & 0x80) == 0 { break }
            }
            return tag
        }

        func readLength() -> Int? {
            guard pos < bytes.count else { return nil }
            let first = Int(bytes[pos]); pos += 1
            if (first & 0x80) == 0 { return first }
            let numBytes = first & 0x7F
            guard numBytes > 0, numBytes <= 4, pos + numBytes <= bytes.count else { return nil }
            var val = 0
            for _ in 0..<numBytes {
                val = (val << 8) | Int(bytes[pos]); pos += 1
            }
            return val
        }

        func i16(_ o: Int) -> Int16 {
            Int16(bitPattern: UInt16(bytes[o]) | (UInt16(bytes[o + 1]) << 8))
        }
        func u16(_ o: Int) -> UInt16 {
            UInt16(bytes[o]) | (UInt16(bytes[o + 1]) << 8)
        }
        func i32(_ o: Int) -> Int32 {
            Int32(bitPattern: ZeppOSParsers.uint32LE(bytes, o))
        }
        func u32(_ o: Int) -> UInt32 {
            ZeppOSParsers.uint32LE(bytes, o)
        }
        func i64(_ o: Int) -> Int64 {
            var v: UInt64 = 0
            for i in 0..<8 { v |= UInt64(bytes[o + i]) << (i * 8) }
            return Int64(bitPattern: v)
        }

        while pos < bytes.count {
            guard let tag = readTag(), let len = readLength(), pos + len <= bytes.count else {
                break
            }
            let start = pos
            switch tag {
            case 1 where len == 12: // TIMESTAMP
                flushPoint()
                timestampMs = i64(start + 4)
                offsetMs = 0

            case 2 where (len == 20 || len == 28): // GPS_COORDS
                rawLon = i32(start + 6)
                rawLat = i32(start + 10)

            case 3 where (len == 8 || len == 16): // GPS_DELTA
                flushPoint()
                offsetMs = Int64(i16(start))
                if rawLon != 0 || rawLat != 0 {
                    rawLon &+= Int32(i16(start + 2))
                    rawLat &+= Int32(i16(start + 4))
                }

            case 4 where len == 4: // STATUS
                flushPoint()
                offsetMs = Int64(i16(start))
                let code = i16(start + 2)
                if code == 4 || code == 5 { segmentIdx += 1 }
                else if code == 6 { flushPoint() }

            case 5 where len == 8: // SPEED
                flushPoint()
                offsetMs = Int64(i16(start))
                currentCadence = Int(i16(start + 2))
                let pace = Int(i16(start + 6))
                if pace > 0 { currentSpeed = 1000.0 / Double(pace) }

            case 7 where (len == 6 || len == 7): // ALTITUDE
                flushPoint()
                offsetMs = Int64(i16(start))
                let altRaw = i32(start + 2)
                if len == 7 {
                    if altRaw != -1 && bytes[start + 6] != 0xFF {
                        currentAlt = Double(altRaw) / 100_000.0
                    }
                } else if altRaw != -1 {
                    currentAlt = Double(altRaw) / 100.0
                }

            case 8 where len == 3: // HEARTRATE
                flushPoint()
                offsetMs = Int64(i16(start))
                let hr = Int(bytes[start + 2])
                if (25...240).contains(hr) { currentHR = hr }

            case 11 where len == 99: // LAP
                track.laps.append(WorkoutLap(
                    number: Int(u16(start + 2)),
                    avgHR: Int(bytes[start + 5]),
                    paceSecPerKm: Int(u16(start + 6)),
                    calories: Int(u16(start + 8)),
                    distanceMeters: Int(u16(start + 10)),
                    durationMs: Int(u32(start + 16))
                ))

            case 0x1F09 where len == 6: // DISTANCE
                flushPoint()
                offsetMs = Int64(i16(start))
                let d = Double(u32(start + 2)) / 100.0
                currentDist = d
                if d > track.maxDistanceMeters { track.maxDistanceMeters = d }

            default:
                break
            }
            pos = start + len
        }
        flushPoint()

        track.gpsPointCount = track.points.filter { $0.latitude != nil && $0.longitude != nil }.count
        let hrs = track.points.compactMap(\.heartRate)
        if !hrs.isEmpty {
            track.avgHeartRate = hrs.reduce(0, +) / hrs.count
            track.maxHeartRate = hrs.max()
        }
        return track
    }

    static func generateGPX(name: String, workout: ParsedWorkoutTrack) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Amazfit for Mac"
             xmlns="http://www.topografix.com/GPX/1/1"
             xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
          <metadata>
            <name>\(escapeXML(name))</name>
            <time>\(iso.string(from: workout.points.first?.timestamp ?? Date()))</time>
          </metadata>
          <trk>
            <name>\(escapeXML(name))</name>
        """

        let grouped = Dictionary(grouping: workout.points, by: \.segmentIndex)
        for seg in grouped.keys.sorted() {
            xml += "\n    <trkseg>"
            for pt in grouped[seg] ?? [] {
                guard let lat = pt.latitude, let lon = pt.longitude else { continue }
                xml += String(format: "\n      <trkpt lat=\"%.7f\" lon=\"%.7f\">", lat, lon)
                if let ele = pt.altitudeMeters {
                    xml += String(format: "\n        <ele>%.1f</ele>", ele)
                }
                xml += "\n        <time>\(iso.string(from: pt.timestamp))</time>"
                if pt.heartRate != nil || pt.cadence != nil {
                    xml += "\n        <extensions><gpxtpx:TrackPointExtension>"
                    if let hr = pt.heartRate {
                        xml += "<gpxtpx:hr>\(hr)</gpxtpx:hr>"
                    }
                    if let cad = pt.cadence {
                        xml += "<gpxtpx:cad>\(cad)</gpxtpx:cad>"
                    }
                    xml += "</gpxtpx:TrackPointExtension></extensions>"
                }
                xml += "\n      </trkpt>"
            }
            xml += "\n    </trkseg>"
        }

        xml += "\n  </trk>\n</gpx>\n"
        return xml
    }

    private static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
