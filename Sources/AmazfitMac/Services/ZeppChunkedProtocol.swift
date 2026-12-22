import Foundation

/// Encodes Zepp OS V2 (Huami 2021) chunked messages written to FEE0 / 00000016.
final class Huami2021ChunkedEncoder {
    private var writeHandle: UInt8 = 0
    private var encryptedSequenceNr: UInt32 = 0
    private var sharedSessionKey: Data?
    var maxWriteChunk: Int

    init(maxWriteChunk: Int = 20) {
        self.maxWriteChunk = max(20, maxWriteChunk)
    }

    func setEncryptionParameters(sequenceNumber: UInt32, sharedSessionKey: Data) {
        self.encryptedSequenceNr = sequenceNumber
        self.sharedSessionKey = sharedSessionKey
    }

    func reset() {
        writeHandle = 0
        encryptedSequenceNr = 0
        sharedSessionKey = nil
    }

    /// Returns BLE chunks to write sequentially to `00000016`.
    func encode(endpoint: UInt16, payload: Data, encrypt: Bool) -> [Data] {
        writeHandle &+= 1
        let originalLength = payload.count
        var headerSize = 11 // extended_flags = true -> 0x03, flags, 0x00, handle, count, len(4), type(2)

        let dataToSend: Data
        if encrypt {
            guard let sessionKey = sharedSessionKey, sessionKey.count == 16 else {
                return []
            }
            var messageKey = Data(count: 16)
            for i in 0..<16 {
                messageKey[i] = sessionKey[i] ^ writeHandle
            }

            var encLength = originalLength + 8
            let overflow = encLength % 16
            if overflow > 0 {
                encLength += (16 - overflow)
            }

            var plain = Data(count: encLength)
            if originalLength > 0 {
                plain.replaceSubrange(0..<originalLength, with: payload)
            }
            let seq = encryptedSequenceNr
            encryptedSequenceNr &+= 1
            plain[originalLength + 0] = UInt8(seq & 0xFF)
            plain[originalLength + 1] = UInt8((seq >> 8) & 0xFF)
            plain[originalLength + 2] = UInt8((seq >> 16) & 0xFF)
            plain[originalLength + 3] = UInt8((seq >> 24) & 0xFF)

            let checksum = ZeppCrypto.crc32(plain.prefix(originalLength + 4))
            plain[originalLength + 4] = UInt8(checksum & 0xFF)
            plain[originalLength + 5] = UInt8((checksum >> 8) & 0xFF)
            plain[originalLength + 6] = UInt8((checksum >> 16) & 0xFF)
            plain[originalLength + 7] = UInt8((checksum >> 24) & 0xFF)

            guard let encrypted = ZeppCrypto.encryptAES128ECB(plain, key: messageKey) else {
                return []
            }
            dataToSend = encrypted
        } else {
            dataToSend = payload
        }

        var chunks: [Data] = []
        var remaining = dataToSend.count
        var offset = 0
        var count: UInt8 = 0

        while remaining > 0 {
            let maxPayload = max(1, maxWriteChunk - headerSize)
            let copyBytes = min(remaining, maxPayload)
            var chunk = Data(count: copyBytes + headerSize)

            var flags: UInt8 = 0
            if encrypt { flags |= 0x08 }
            if count == 0 {
                flags |= 0x01 // first chunk
                chunk[5] = UInt8(originalLength & 0xFF)
                chunk[6] = UInt8((originalLength >> 8) & 0xFF)
                chunk[7] = UInt8((originalLength >> 16) & 0xFF)
                chunk[8] = UInt8((originalLength >> 24) & 0xFF)
                chunk[9] = UInt8(endpoint & 0xFF)
                chunk[10] = UInt8((endpoint >> 8) & 0xFF)
            }
            if remaining <= maxPayload {
                flags |= 0x02 // last chunk
                flags |= 0x04 // needs ack
            }

            chunk[0] = 0x03
            chunk[1] = flags
            chunk[2] = 0x00 // extended header
            chunk[3] = writeHandle
            chunk[4] = count
            chunk.replaceSubrange(headerSize..<(headerSize + copyBytes), with: dataToSend[offset..<(offset + copyBytes)])

            chunks.append(chunk)
            offset += copyBytes
            remaining -= copyBytes
            headerSize = 5
            count &+= 1
        }
        return chunks
    }
}

/// Decodes Zepp OS V2 (Huami 2021) chunked notifications from FEE0 / 00000017.
final class Huami2021ChunkedDecoder {
    private var currentHandle: UInt8?
    private var currentEndpoint: UInt16 = 0
    private var currentOriginalLength: Int = 0
    private var reassembly = Data()
    private var expectedTotalLength: Int = 0
    private var sharedSessionKey: Data?

    private(set) var lastHandle: UInt8 = 0
    private(set) var lastCount: UInt8 = 0

    func setEncryptionParameters(sharedSessionKey: Data) {
        self.sharedSessionKey = sharedSessionKey
    }

    func reset() {
        currentHandle = nil
        currentEndpoint = 0
        currentOriginalLength = 0
        reassembly.removeAll(keepingCapacity: false)
        expectedTotalLength = 0
    }

    struct DecodeResult {
        let needsAck: Bool
        let ackPacket: Data?
        let endpoint: UInt16?
        let payload: Data?
    }

    func decode(_ data: Data) -> DecodeResult {
        guard data.count >= 5, data[0] == 0x03 else {
            return DecodeResult(needsAck: false, ackPacket: nil, endpoint: nil, payload: nil)
        }
        let bytes = [UInt8](data)
        let flags = bytes[1]
        let encrypted = (flags & 0x08) != 0
        let firstChunk = (flags & 0x01) != 0
        let lastChunk = (flags & 0x02) != 0
        let needsAck = (flags & 0x04) != 0

        let handle = bytes[3]
        if let expected = currentHandle, expected != handle {
            return DecodeResult(needsAck: false, ackPacket: nil, endpoint: nil, payload: nil)
        }
        lastHandle = handle
        lastCount = bytes[4]

        var i = 5
        if firstChunk {
            guard bytes.count >= 11 else {
                reset()
                return DecodeResult(needsAck: false, ackPacket: nil, endpoint: nil, payload: nil)
            }
            let fullLen = Int(bytes[5])
                | (Int(bytes[6]) << 8)
                | (Int(bytes[7]) << 16)
                | (Int(bytes[8]) << 24)
            currentOriginalLength = fullLen
            var total = fullLen
            if encrypted {
                total = fullLen + 8
                let overflow = total % 16
                if overflow > 0 { total += (16 - overflow) }
            }
            expectedTotalLength = total
            reassembly = Data()
            reassembly.reserveCapacity(total)
            currentEndpoint = UInt16(bytes[9]) | (UInt16(bytes[10]) << 8)
            currentHandle = handle
            i = 11
        }

        if i < bytes.count {
            reassembly.append(contentsOf: bytes[i..<bytes.count])
        }

        let ackPacket = needsAck ? Data([0x04, 0x00, lastHandle, 0x01, lastCount]) : nil

        if lastChunk {
            var payload = reassembly
            let endpoint = currentEndpoint
            let origLen = currentOriginalLength
            if encrypted {
                guard let sessionKey = sharedSessionKey, sessionKey.count == 16 else {
                    reset()
                    return DecodeResult(needsAck: needsAck, ackPacket: ackPacket, endpoint: nil, payload: nil)
                }
                var messageKey = Data(count: 16)
                for j in 0..<16 {
                    messageKey[j] = sessionKey[j] ^ handle
                }
                let aligned = payload.prefix(expectedTotalLength)
                guard let decrypted = ZeppCrypto.decryptAES128ECB(Data(aligned), key: messageKey),
                      decrypted.count >= origLen else {
                    reset()
                    return DecodeResult(needsAck: needsAck, ackPacket: ackPacket, endpoint: nil, payload: nil)
                }
                payload = decrypted.prefix(origLen)
            } else if payload.count > origLen {
                payload = payload.prefix(origLen)
            }
            reset()
            return DecodeResult(needsAck: needsAck, ackPacket: ackPacket, endpoint: endpoint, payload: Data(payload))
        }

        return DecodeResult(needsAck: needsAck, ackPacket: ackPacket, endpoint: nil, payload: nil)
    }
}
