import Foundation
import CommonCrypto

enum ZeppCrypto {
    /// AES-128-ECB encryption (no padding; caller ensures 16-byte block alignment).
    static func encryptAES128ECB(_ data: Data, key: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, !data.isEmpty, data.count % kCCBlockSizeAES128 == 0 else {
            return nil
        }
        var out = Data(count: data.count)
        var numBytesEncrypted: size_t = 0
        let status = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { dataPtr in
                key.withUnsafeBytes { keyPtr in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES128),
                        CCOptions(kCCOptionECBMode),
                        keyPtr.baseAddress, key.count,
                        nil,
                        dataPtr.baseAddress, data.count,
                        outPtr.baseAddress, data.count,
                        &numBytesEncrypted
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        out.count = numBytesEncrypted
        return out
    }

    /// AES-128-ECB decryption (no padding).
    static func decryptAES128ECB(_ data: Data, key: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, !data.isEmpty, data.count % kCCBlockSizeAES128 == 0 else {
            return nil
        }
        var out = Data(count: data.count)
        var numBytesDecrypted: size_t = 0
        let status = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { dataPtr in
                key.withUnsafeBytes { keyPtr in
                    CCCrypt(
                        CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES128),
                        CCOptions(kCCOptionECBMode),
                        keyPtr.baseAddress, key.count,
                        nil,
                        dataPtr.baseAddress, data.count,
                        outPtr.baseAddress, data.count,
                        &numBytesDecrypted
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        out.count = numBytesDecrypted
        return out
    }

    private static let crc32Table: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                if (c & 1) != 0 {
                    c = 0xEDB88320 ^ (c >> 1)
                } else {
                    c >>= 1
                }
            }
            return c
        }
    }()

    /// Standard IEEE 802.3 CRC32 (matches Gadgetbridge CheckSums.getCRC32 / java.util.zip.CRC32).
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crc32Table[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}
