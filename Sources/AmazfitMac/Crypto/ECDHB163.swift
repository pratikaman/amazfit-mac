import Foundation

/// Exact Swift port of NIST B-163 ECDH used by Huami / Zepp OS 2021+ authentication
/// (matching Gadgetbridge's ECDH_B163 / tiny-ECDH-c).
enum ECDHB163 {
    static let curveDegree = 163
    static let privateKeySize = 24
    static let publicKeySize = 48

    private static let bitvecMargin = 3
    private static let bitvecNBits = curveDegree + bitvecMargin
    private static let bitvecNWords = (bitvecNBits + 31) / 32 // 6
    private static let bitvecNBytes = 4 * bitvecNWords        // 24

    // NIST B-163 curve parameters (6 x UInt32 little-endian words)
    private static let polynomial: [UInt32] = [0x000000c9, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000008]
    private static let coeffB: [UInt32]     = [0x4a3205fd, 0x512f7874, 0x1481eb10, 0xb8c953ca, 0x0a601907, 0x00000002]
    private static let baseX: [UInt32]      = [0xe8343e36, 0xd4994637, 0xa0991168, 0x86a2d57e, 0xf0eba162, 0x00000003]
    private static let baseY: [UInt32]      = [0x797324f1, 0xb11c5c0c, 0xa2cdd545, 0x71a0094f, 0xd51fbc6c, 0x00000000]
    private static let baseOrder: [UInt32]  = [0xa4234c33, 0x77e70c12, 0x000292fe, 0x00000000, 0x00000000, 0x00000004]

    private static func getBit(_ x: [UInt32], _ idx: Int) -> UInt32 {
        (x[idx / 32] >> (idx & 31)) & 1
    }

    private static func clearBit(_ x: inout [UInt32], _ idx: Int) {
        x[idx / 32] &= ~(1 << (idx & 31))
    }

    private static func isZero(_ x: [UInt32]) -> Bool {
        for v in x where v != 0 { return false }
        return true
    }

    private static func degree(_ x: [UInt32]) -> Int {
        var i = bitvecNWords * 32
        var y = bitvecNWords
        while i > 0 {
            y -= 1
            if x[y] != 0 { break }
            i -= 32
        }
        if i != 0 {
            var mask: UInt32 = 1 << 31
            while (x[y] & mask) == 0 {
                mask >>= 1
                i -= 1
            }
        }
        return i
    }

    private static func lshift(_ y: [UInt32], by nbitsInput: Int) -> [UInt32] {
        var x = [UInt32](repeating: 0, count: bitvecNWords)
        let nwords = nbitsInput / 32
        var i = nwords
        var j = 0
        while i < bitvecNWords {
            x[i] = y[j]
            i += 1
            j += 1
        }
        let nbits = nbitsInput & 31
        if nbits != 0 {
            for k in stride(from: bitvecNWords - 1, to: 0, by: -1) {
                x[k] = (x[k] << nbits) | (x[k - 1] >> (32 - nbits))
            }
            x[0] <<= nbits
        }
        return x
    }

    private static func gf2Add(_ x: [UInt32], _ y: [UInt32]) -> [UInt32] {
        var z = [UInt32](repeating: 0, count: bitvecNWords)
        for i in 0..<bitvecNWords { z[i] = x[i] ^ y[i] }
        return z
    }

    private static func gf2Mul(_ x: [UInt32], _ y: [UInt32]) -> [UInt32] {
        var tmp = x
        var z = getBit(y, 0) != 0 ? x : [UInt32](repeating: 0, count: bitvecNWords)
        for i in 1..<curveDegree {
            tmp = lshift(tmp, by: 1)
            if getBit(tmp, curveDegree) != 0 {
                tmp = gf2Add(tmp, polynomial)
            }
            if getBit(y, i) != 0 {
                z = gf2Add(z, tmp)
            }
        }
        return z
    }

    private static func gf2Inv(_ x: [UInt32]) -> [UInt32] {
        var u = x
        var v = polynomial
        var g = [UInt32](repeating: 0, count: bitvecNWords)
        var z = [UInt32](repeating: 0, count: bitvecNWords)
        z[0] = 1
        while !(u[0] == 1 && u.dropFirst().allSatisfy { $0 == 0 }) {
            var i = degree(u) - degree(v)
            if i < 0 {
                swap(&u, &v)
                swap(&g, &z)
                i = -i
            }
            u = gf2Add(u, lshift(v, by: i))
            z = gf2Add(z, lshift(g, by: i))
        }
        return z
    }

    private static func pointDouble(_ x: inout [UInt32], _ y: inout [UInt32]) {
        if isZero(x) {
            y = [UInt32](repeating: 0, count: bitvecNWords)
            return
        }
        var l = gf2Inv(x)
        l = gf2Mul(l, y)
        l = gf2Add(l, x)
        y = gf2Mul(x, x)
        x = gf2Mul(l, l)
        l[0] ^= 1
        x = gf2Add(x, l)
        l = gf2Mul(l, x)
        y = gf2Add(y, l)
    }

    private static func pointAdd(_ x1: inout [UInt32], _ y1: inout [UInt32], _ x2: [UInt32], _ y2: [UInt32]) {
        if isZero(x2) && isZero(y2) { return }
        if isZero(x1) && isZero(y1) {
            x1 = x2
            y1 = y2
            return
        }
        if x1 == x2 {
            if y1 == y2 {
                pointDouble(&x1, &y1)
            } else {
                x1 = [UInt32](repeating: 0, count: bitvecNWords)
                y1 = [UInt32](repeating: 0, count: bitvecNWords)
            }
            return
        }
        var a = gf2Add(y1, y2)
        let b = gf2Add(x1, x2)
        let c = gf2Mul(gf2Inv(b), a)
        var d = gf2Mul(c, c)
        d = gf2Add(d, c)
        d = gf2Add(d, b)
        d[0] ^= 1
        x1 = gf2Add(x1, d)
        a = gf2Mul(x1, c)
        a = gf2Add(a, d)
        y1 = gf2Add(y1, a)
        x1 = d
    }

    private static func pointMul(_ x: [UInt32], _ y: [UInt32], _ exp: [UInt32]) -> ([UInt32], [UInt32]) {
        var tx = [UInt32](repeating: 0, count: bitvecNWords)
        var ty = [UInt32](repeating: 0, count: bitvecNWords)
        let nbits = degree(exp)
        if nbits == 0 { return (tx, ty) }
        for i in stride(from: nbits - 1, through: 0, by: -1) {
            pointDouble(&tx, &ty)
            if getBit(exp, i) != 0 {
                pointAdd(&tx, &ty, x, y)
            }
        }
        return (tx, ty)
    }

    private static func pointOnCurve(_ x: [UInt32], _ y: [UInt32]) -> Bool {
        if isZero(x) && isZero(y) { return false }
        var a = gf2Mul(x, x)
        var b = gf2Mul(a, x)
        a = gf2Add(a, b)
        a = gf2Add(a, coeffB)
        b = gf2Mul(y, y)
        a = gf2Add(a, b)
        b = gf2Mul(x, y)
        return a == b
    }

    private static func bytesToWords(_ data: Data, offset: Int) -> [UInt32] {
        var words = [UInt32](repeating: 0, count: bitvecNWords)
        let bytes = [UInt8](data)
        for i in 0..<bitvecNWords {
            let p = offset + i * 4
            words[i] = UInt32(bytes[p])
                | (UInt32(bytes[p + 1]) << 8)
                | (UInt32(bytes[p + 2]) << 16)
                | (UInt32(bytes[p + 3]) << 24)
        }
        return words
    }

    private static func wordsToData(_ words: [UInt32]) -> Data {
        var out = Data(capacity: bitvecNBytes)
        for w in words {
            out.append(UInt8(w & 0xFF))
            out.append(UInt8((w >> 8) & 0xFF))
            out.append(UInt8((w >> 16) & 0xFF))
            out.append(UInt8((w >> 24) & 0xFF))
        }
        return out
    }

    static func generatePublicKey(privateKey: Data) -> Data? {
        guard privateKey.count == privateKeySize else { return nil }
        var priv = bytesToWords(privateKey, offset: 0)
        guard degree(priv) >= curveDegree / 2 else { return nil }
        let nbits = degree(baseOrder)
        for i in (nbits - 1)..<(bitvecNWords * 32) {
            clearBit(&priv, i)
        }
        let (px, py) = pointMul(baseX, baseY, priv)
        return wordsToData(px) + wordsToData(py)
    }

    static func generateSharedSecret(privateKey: Data, remotePublicKey: Data) -> Data? {
        guard privateKey.count == privateKeySize, remotePublicKey.count == publicKeySize else { return nil }
        var priv = bytesToWords(privateKey, offset: 0)
        let ox = bytesToWords(remotePublicKey, offset: 0)
        let oy = bytesToWords(remotePublicKey, offset: bitvecNBytes)
        guard !(isZero(ox) && isZero(oy)), pointOnCurve(ox, oy) else { return nil }

        let nbits = degree(baseOrder)
        for i in (nbits - 1)..<(bitvecNWords * 32) {
            clearBit(&priv, i)
        }
        let (sx, sy) = pointMul(ox, oy, priv)
        return wordsToData(sx) + wordsToData(sy)
    }

    static func randomPrivateKey() -> Data {
        var bytes = [UInt8](repeating: 0, count: privateKeySize)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        // Ensure high enough bit degree
        bytes[19] |= 0x01
        return Data(bytes)
    }
}
