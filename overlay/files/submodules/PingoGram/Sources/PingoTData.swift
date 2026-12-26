import CommonCrypto
import Foundation

/// Reads accounts from Telegram Desktop's `tdata` folder.
enum PingoTData {
    enum Failure: Error {
        /// The folder is locked with a passcode, or the given one is wrong.
        case locked
        case damaged
    }

    /// `file` gives a file of the folder by its name.
    static func accounts(passcode: String, file: (String) -> Data?) throws -> [PingoSession] {
        guard let key = self.content("key_data", file) else {
            throw Failure.damaged
        }
        var stream = QtStream(key)
        guard let salt = stream.bytes(), let lockedKey = stream.bytes(), let lockedInfo = stream.bytes(), salt.count == 32 else {
            throw Failure.damaged
        }
        guard let localKey = self.open(lockedKey, with: self.derive(passcode, salt)), localKey.count >= 256 else {
            throw Failure.locked
        }
        let local = localKey.prefix(256)
        guard let info = self.open(lockedInfo, with: Data(local)) else {
            throw Failure.damaged
        }
        var list = QtStream(info)
        guard let count = list.i32(), (1 ... 100).contains(count) else {
            throw Failure.damaged
        }
        var result: [PingoSession] = []
        for _ in 0 ..< count {
            guard let index = list.i32() else {
                break
            }
            let name = self.fileName(index == 0 ? "data" : "data#\(index + 1)")
            if let outer = self.content(name, file) {
                var stream = QtStream(outer)
                if let locked = stream.bytes(), let opened = self.open(locked, with: Data(local)), let account = self.account(opened) {
                    result.append(account)
                }
            }
        }
        return result
    }

    private static func account(_ data: Data) -> PingoSession? {
        var outer = QtStream(data)
        // 0x4b: the block with the login keys.
        guard outer.i32() == 0x4b, let block = outer.bytes() else {
            return nil
        }
        var stream = QtStream(block)
        guard let first = stream.i32(), let second = stream.i32() else {
            return nil
        }
        var user = Int64(first), main = second
        if first == -1, second == -1 {
            guard let high = stream.i32(), let low = stream.i32(), let dc = stream.i32() else {
                return nil
            }
            user = Int64(high) << 32 | Int64(UInt32(bitPattern: low))
            main = dc
        }
        guard let count = stream.i32(), (1 ... 50).contains(count) else {
            return nil
        }
        var keys: [Int32: Data] = [:]
        for _ in 0 ..< count {
            guard let dc = stream.i32(), let key = stream.raw(256) else {
                return nil
            }
            keys[dc] = key
        }
        return PingoSession(datacenter: main, user: user, keys: keys)
    }

    /// A file is kept in one or two copies; the first whole one counts.
    private static func content(_ name: String, _ file: (String) -> Data?) -> Data? {
        for suffix in ["s", "0", "1"] {
            guard let data = file(name + suffix), data.count >= 24, data.prefix(4).elementsEqual("TDF$".utf8) else {
                continue
            }
            let version = data.subdata(in: data.startIndex + 4 ..< data.startIndex + 8)
            let body = data.subdata(in: data.startIndex + 8 ..< data.endIndex - 16)
            var signed = body
            signed.append(little: UInt32(body.count))
            signed.append(version)
            signed.append(contentsOf: "TDF$".utf8)
            if self.md5(signed) == data.suffix(16) {
                return body
            }
        }
        return nil
    }

    static func fileName(_ name: String) -> String {
        return self.md5(Data(name.utf8)).prefix(8).map { String(format: "%X%X", $0 & 15, $0 >> 4) }.joined()
    }

    private static func derive(_ passcode: String, _ salt: Data) -> Data {
        let code = Data(passcode.utf8)
        var hash = Data(count: 64)
        let mixed = salt + code + salt
        _ = hash.withUnsafeMutableBytes { target in
            mixed.withUnsafeBytes { CC_SHA512($0.baseAddress, CC_LONG(mixed.count), target.bindMemory(to: UInt8.self).baseAddress) }
        }
        var key = Data(count: 256)
        _ = key.withUnsafeMutableBytes { target in
            hash.withUnsafeBytes { password in
                salt.withUnsafeBytes { salt in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password.bindMemory(to: Int8.self).baseAddress, 64, salt.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), passcode.isEmpty ? 1 : 100_000, target.bindMemory(to: UInt8.self).baseAddress, 256)
                }
            }
        }
        return key
    }

    /// Nil when the key does not fit.
    private static func open(_ locked: Data, with key: Data) -> Data? {
        guard locked.count > 16, locked.count % 16 == 0, key.count == 256 else {
            return nil
        }
        let check = Data(locked.prefix(16)), body = Data(locked.dropFirst(16))
        func part(_ at: Int, _ length: Int) -> Data { return key.subdata(in: 8 + at ..< 8 + at + length) }
        func joined(_ parts: Data...) -> Data { return parts.reduce(into: Data()) { $0.append($1) } }
        let a = self.sha1(joined(check, part(0, 32))), b = self.sha1(joined(part(32, 16), check, part(48, 16)))
        let c = self.sha1(joined(part(64, 32), check)), d = self.sha1(joined(check, part(96, 32)))
        let aesKey = joined(a.subdata(in: 0 ..< 8), b.subdata(in: 8 ..< 20), c.subdata(in: 4 ..< 16))
        let vector = joined(a.subdata(in: 8 ..< 20), b.subdata(in: 0 ..< 8), c.subdata(in: 16 ..< 20), d.subdata(in: 0 ..< 8))
        guard let opened = self.ige(body, key: aesKey, vector: vector), self.sha1(opened).prefix(16) == check else {
            return nil
        }
        guard let size = PingoBytes(opened).u32(0).map(Int.init), size >= 4, size <= opened.count else {
            return nil
        }
        return opened.subdata(in: 4 ..< size)
    }

    private static func ige(_ data: Data, key: Data, vector: Data) -> Data? {
        var plain = [UInt8](repeating: 0, count: data.count)
        var cryptor: CCCryptorRef?
        let created = key.withUnsafeBytes { CCCryptorCreate(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), $0.baseAddress, 32, nil, &cryptor) }
        guard created == kCCSuccess, let cryptor else {
            return nil
        }
        defer { CCCryptorRelease(cryptor) }
        let input = [UInt8](data)
        var lastInput = [UInt8](vector.prefix(16)), lastPlain = [UInt8](vector.suffix(16))
        var block = [UInt8](repeating: 0, count: 16), out = block, moved = 0
        for at in stride(from: 0, to: input.count, by: 16) {
            for i in 0 ..< 16 { block[i] = input[at + i] ^ lastPlain[i] }
            guard CCCryptorUpdate(cryptor, block, 16, &out, 16, &moved) == kCCSuccess else {
                return nil
            }
            for i in 0 ..< 16 {
                lastPlain[i] = out[i] ^ lastInput[i]
                plain[at + i] = lastPlain[i]
                lastInput[i] = input[at + i]
            }
        }
        return Data(plain)
    }

    static func sha1(_ data: Data) -> Data {
        var hash = Data(count: 20)
        _ = hash.withUnsafeMutableBytes { target in
            data.withUnsafeBytes { CC_SHA1($0.baseAddress, CC_LONG(data.count), target.bindMemory(to: UInt8.self).baseAddress) }
        }
        return hash
    }

    /// The desktop app names and checks its files with MD5; nothing is protected by it.
    private static func md5(_ data: Data) -> Data {
        return PingoMD5.hash(data)
    }
}

/// CommonCrypto's MD5 is marked as outdated, which stops this build, and the format needs exactly it.
enum PingoMD5 {
    private static let shifts: [UInt32] = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21]
    private static let table: [UInt32] = (0 ..< 64).map { UInt32(truncatingIfNeeded: Int64(abs(sin(Double($0 + 1))) * 4_294_967_296)) }

    static func hash(_ data: Data) -> Data {
        var message = data
        message.append(0x80)
        message.append(Data(count: (120 - message.count % 64) % 64))
        message.append(little: UInt64(data.count) &* 8)
        var state: [UInt32] = [0x6745_2301, 0xefcd_ab89, 0x98ba_dcfe, 0x1032_5476]
        let bytes = [UInt8](message)
        for start in stride(from: 0, to: bytes.count, by: 64) {
            var words = [UInt32](repeating: 0, count: 16)
            for i in 0 ..< 64 { words[i / 4] |= UInt32(bytes[start + i]) << UInt32(i % 4 * 8) }
            var a = state[0], b = state[1], c = state[2], d = state[3]
            for i in 0 ..< 64 {
                let mix: UInt32, word: Int
                switch i / 16 {
                case 0:
                    mix = (b & c) | (~b & d)
                    word = i
                case 1:
                    mix = (d & b) | (~d & c)
                    word = (5 * i + 1) % 16
                case 2:
                    mix = b ^ c ^ d
                    word = (3 * i + 5) % 16
                default:
                    mix = c ^ (b | ~d)
                    word = 7 * i % 16
                }
                let sum: UInt32 = a &+ mix &+ self.table[i] &+ words[word]
                let shift: UInt32 = self.shifts[i / 16 * 4 + i % 4]
                let turned: UInt32 = (sum << shift) | (sum >> (32 - shift))
                a = d
                d = c
                c = b
                b = b &+ turned
            }
            for (i, value) in [a, b, c, d].enumerated() { state[i] = state[i] &+ value }
        }
        var result = Data()
        state.forEach { result.append(little: $0) }
        return result
    }
}

/// Qt's way of writing numbers and byte strings.
private struct QtStream {
    private let source: PingoBytes
    private var at = 0

    init(_ data: Data) {
        self.source = PingoBytes(data)
    }

    mutating func raw(_ length: Int) -> Data? {
        guard let data = self.source.data(self.at, length) else {
            return nil
        }
        self.at += length
        return data
    }

    mutating func i32() -> Int32? {
        return self.raw(4).map { Int32(bitPattern: $0.reduce(0) { $0 << 8 | UInt32($1) }) }
    }

    mutating func bytes() -> Data? {
        guard let length = self.i32(), length >= 0 else {
            return nil
        }
        return self.raw(Int(length))
    }
}
