import Compression
import Foundation

/// Just enough of ZIP for session archives. Everything stays in memory, so an archive cannot write anywhere.
enum PingoZip {
    static let maxFile = 20_000_000, maxTotal = 60_000_000, maxEntries = 20_000

    struct Entry {
        let path: String
        fileprivate let method: Int, packed: Range<Int>, size: Int
    }

    static func isArchive(_ data: Data) -> Bool {
        return data.count > 22 && data.prefix(4).elementsEqual([0x50, 0x4b, 0x03, 0x04])
    }

    /// The files of an archive. Nil when it is damaged.
    static func entries(_ data: Data) -> [Entry]? {
        let bytes = PingoBytes(data)
        // The list of files is found from the end; a comment of up to 64 KB can follow it.
        var end = bytes.count - 22
        let stop = max(0, end - 65_535)
        while end >= stop, bytes.u32(end) != 0x0605_4b50 { end -= 1 }
        guard end >= stop, let count = bytes.u16(end + 10), var at = bytes.u32(end + 16).map(Int.init), count <= self.maxEntries else {
            return nil
        }
        var result: [Entry] = []
        for _ in 0 ..< count {
            guard bytes.u32(at) == 0x0201_4b50, let flags = bytes.u16(at + 8), let method = bytes.u16(at + 10),
                  let packed = bytes.u32(at + 20).map(Int.init), let size = bytes.u32(at + 24).map(Int.init),
                  let name = bytes.u16(at + 28), let extra = bytes.u16(at + 30), let comment = bytes.u16(at + 32),
                  let header = bytes.u32(at + 42).map(Int.init), let nameData = bytes.data(at + 46, name),
                  let localName = bytes.u16(header + 26), let localExtra = bytes.u16(header + 28) else {
                return nil
            }
            at += 46 + name + extra + comment
            let start = header + 30 + localName + localExtra
            let path = String(decoding: nameData, as: UTF8.self)
            guard start + packed <= bytes.count else {
                return nil
            }
            // Folders, encrypted files and huge ones are not session files.
            if flags & 1 == 0, !path.hasSuffix("/"), size <= self.maxFile, method == 0 || method == 8 {
                result.append(Entry(path: path, method: method, packed: start ..< start + packed, size: size))
            }
        }
        return result
    }

    static func read(_ entry: Entry, from data: Data) -> Data? {
        let packed = data.subdata(in: data.startIndex + entry.packed.lowerBound ..< data.startIndex + entry.packed.upperBound)
        if entry.method == 0 {
            return packed.count == entry.size ? packed : nil
        }
        if entry.size == 0 {
            return Data()
        }
        guard !packed.isEmpty else {
            return nil
        }
        var result = Data(count: entry.size)
        let written = result.withUnsafeMutableBytes { target in
            packed.withUnsafeBytes { source in
                compression_decode_buffer(target.bindMemory(to: UInt8.self).baseAddress!, entry.size, source.bindMemory(to: UInt8.self).baseAddress!, packed.count, nil, COMPRESSION_ZLIB)
            }
        }
        return written == entry.size ? result : nil
    }

    /// Files are stored as they are: a session is a few kilobytes.
    static func archive(_ files: [(name: String, data: Data)]) -> Data {
        var body = Data(), list = Data()
        for file in files {
            let name = Data(file.name.utf8), offset = body.count
            var common = Data()
            // Version 2.0, UTF-8 names, stored, 1 January 2026.
            for value in [20, 0x0800, 0, 0, 0x5c21] as [UInt16] { common.append(little: value) }
            common.append(little: self.crc(file.data))
            common.append(little: UInt32(file.data.count))
            common.append(little: UInt32(file.data.count))
            common.append(little: UInt16(name.count))
            common.append(little: UInt16(0))
            body.append(little: UInt32(0x0403_4b50))
            body.append(common)
            body.append(name)
            body.append(file.data)
            list.append(little: UInt32(0x0201_4b50))
            list.append(little: UInt16(20))
            list.append(common)
            list.append(Data(count: 10))
            list.append(little: UInt32(offset))
            list.append(name)
        }
        let start = body.count
        body.append(list)
        body.append(little: UInt32(0x0605_4b50))
        body.append(Data(count: 4))
        body.append(little: UInt16(files.count))
        body.append(little: UInt16(files.count))
        body.append(little: UInt32(list.count))
        body.append(little: UInt32(start))
        body.append(little: UInt16(0))
        return body
    }

    private static func crc(_ data: Data) -> UInt32 {
        var crc = UInt32.max
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0 ..< 8 { crc = crc & 1 == 1 ? crc >> 1 ^ 0xedb8_8320 : crc >> 1 }
        }
        return ~crc
    }
}

/// Reads numbers out of a file from outside; past its end there is nil, never a crash.
struct PingoBytes {
    private let data: Data
    var count: Int { return self.data.count }

    init(_ data: Data) {
        self.data = data
    }

    func data(_ at: Int, _ length: Int) -> Data? {
        guard at >= 0, length >= 0, at <= self.data.count, length <= self.data.count - at else {
            return nil
        }
        return self.data.subdata(in: self.data.startIndex + at ..< self.data.startIndex + at + length)
    }

    func u16(_ at: Int) -> Int? {
        return self.data(at, 2).map { $0.reversed().reduce(0) { $0 << 8 | Int($1) } }
    }

    func u32(_ at: Int) -> UInt32? {
        return self.data(at, 4).map { $0.reversed().reduce(0) { $0 << 8 | UInt32($1) } }
    }
}

extension Data {
    mutating func append<T: FixedWidthInteger>(little value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { self.append(contentsOf: $0) }
    }
}
