import Foundation
#if canImport(Compression)
import Compression
#endif

/// Минимальный ZIP: запись без сжатия (STORED, как веб-версия) и чтение STORED/DEFLATE
/// (Android `ZipOutputStream` пишет DEFLATE). Без сторонних библиотек.
public enum Zip {
    public struct Failure: Error, CustomStringConvertible { public let description: String }

    static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    public static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            for byte in b { c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFF_FFFF
    }

    private static func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    private static func le32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8(v >> 24)] }

    /// Архив из файлов (имя → содержимое) без сжатия, в заданном порядке.
    public static func write(_ files: [(name: String, data: Data)]) -> Data {
        var out = Data(), central = Data()
        for f in files {
            let name = Array(f.name.utf8)
            let crc = crc32(f.data)
            let offset = UInt32(out.count)
            let size = UInt32(f.data.count)
            var lh: [UInt8] = le32(0x0403_4B50) + le16(20) + le16(0x0800) + le16(0) + le16(0) + le16(0x21)
            lh += le32(crc) + le32(size) + le32(size) + le16(name.count) + le16(0)
            out.append(contentsOf: lh + name)
            out.append(f.data)
            var cd: [UInt8] = le32(0x0201_4B50) + le16(20) + le16(20) + le16(0x0800) + le16(0) + le16(0) + le16(0x21)
            cd += le32(crc) + le32(size) + le32(size) + le16(name.count) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(offset)
            central.append(contentsOf: cd + name)
        }
        let cdOffset = UInt32(out.count)
        out.append(central)
        let eocd: [UInt8] = le32(0x0605_4B50) + le16(0) + le16(0) + le16(files.count) + le16(files.count)
            + le32(UInt32(central.count)) + le32(cdOffset) + le16(0)
        out.append(contentsOf: eocd)
        return out
    }

    /// Все файлы архива (имя → содержимое). Проверяет CRC.
    public static func read(_ archive: Data) throws -> [String: Data] {
        let b = [UInt8](archive)
        func u16(_ p: Int) throws -> Int {
            guard p >= 0, p + 2 <= b.count else { throw Failure(description: "повреждённый архив") }
            return Int(b[p]) | Int(b[p + 1]) << 8
        }
        func u32(_ p: Int) throws -> Int {
            guard p >= 0, p + 4 <= b.count else { throw Failure(description: "повреждённый архив") }
            return Int(b[p]) | Int(b[p + 1]) << 8 | Int(b[p + 2]) << 16 | Int(b[p + 3]) << 24
        }
        var e = b.count - 22
        while e >= 0, (try? u32(e)) != 0x0605_4B50 { e -= 1 }
        guard e >= 0 else { throw Failure(description: "повреждённый архив") }
        let count = try u16(e + 10)
        var p = try u32(e + 16)
        var out: [String: Data] = [:]
        for _ in 0..<count {
            guard try u32(p) == 0x0201_4B50 else { throw Failure(description: "повреждённый каталог архива") }
            let method = try u16(p + 10)
            let crc = UInt32(try u32(p + 16))
            let csize = try u32(p + 20), usize = try u32(p + 24)
            let nl = try u16(p + 28), xl = try u16(p + 30), cl = try u16(p + 32)
            let lo = try u32(p + 42)
            guard p + 46 + nl <= b.count else { throw Failure(description: "повреждённый архив") }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nl)], as: UTF8.self)
            p += 46 + nl + xl + cl
            if name.hasSuffix("/") { continue }
            let start = lo + 30 + (try u16(lo + 26)) + (try u16(lo + 28))
            guard start >= 0, start + csize <= b.count else { throw Failure(description: "повреждённый архив") }
            let raw = Data(b[start..<(start + csize)])
            let data: Data
            switch method {
            case 0: data = raw
            case 8: data = try inflate(raw, expectedSize: usize)
            default: throw Failure(description: "неподдерживаемое сжатие (\(method))")
            }
            guard data.count == usize, crc32(data) == crc else { throw Failure(description: "контрольная сумма не совпала: \(name)") }
            out[name] = data
        }
        return out
    }

    static func inflate(_ raw: Data, expectedSize: Int) throws -> Data {
        #if canImport(Compression)
        if expectedSize == 0 { return Data() }
        var dst = Data(count: expectedSize)
        let n = dst.withUnsafeMutableBytes { d in
            raw.withUnsafeBytes { s in
                compression_decode_buffer(d.bindMemory(to: UInt8.self).baseAddress!, expectedSize,
                                          s.bindMemory(to: UInt8.self).baseAddress!, raw.count, nil, COMPRESSION_ZLIB)
            }
        }
        if n == expectedSize { return dst }
        #endif
        return try Inflate.decompress(raw)
    }
}

/// Распаковка DEFLATE (RFC 1951) на чистом Swift.
enum Inflate {
    struct Failure: Error {}

    private struct Huffman {
        var count = [Int](repeating: 0, count: 16)
        var symbol: [Int]
        init(_ lengths: [Int]) {
            symbol = [Int](repeating: 0, count: lengths.count)
            for l in lengths { count[l] += 1 }
            count[0] = 0
            var offs = [Int](repeating: 0, count: 16)
            for l in 1..<16 { offs[l] = offs[l - 1] + count[l - 1] }
            for (s, l) in lengths.enumerated() where l != 0 {
                symbol[offs[l]] = s
                offs[l] += 1
            }
        }
    }

    private static let lbase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lext = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let dbase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let dext = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    private struct State {
        let src: [UInt8]
        var pos = 0, bitbuf = 0, bitcnt = 0
        var out: [UInt8] = []

        mutating func bits(_ need: Int) throws -> Int {
            var val = bitbuf
            while bitcnt < need {
                guard pos < src.count else { throw Failure() }
                val |= Int(src[pos]) << bitcnt
                pos += 1
                bitcnt += 8
            }
            bitbuf = val >> need
            bitcnt -= need
            return val & ((1 << need) - 1)
        }

        mutating func decode(_ h: Huffman) throws -> Int {
            var code = 0, first = 0, index = 0
            for len in 1..<16 {
                code |= try bits(1)
                let c = h.count[len]
                if code - c < first { return h.symbol[index + (code - first)] }
                index += c
                first += c
                first <<= 1
                code <<= 1
            }
            throw Failure()
        }

        mutating func stored() throws {
            bitbuf = 0; bitcnt = 0
            guard pos + 4 <= src.count else { throw Failure() }
            let len = Int(src[pos]) | Int(src[pos + 1]) << 8
            let nlen = Int(src[pos + 2]) | Int(src[pos + 3]) << 8
            guard len == (~nlen & 0xFFFF) else { throw Failure() }
            pos += 4
            guard pos + len <= src.count else { throw Failure() }
            out.append(contentsOf: src[pos..<(pos + len)])
            pos += len
        }

        mutating func codes(_ lencode: Huffman, _ distcode: Huffman) throws {
            while true {
                var sym = try decode(lencode)
                if sym < 256 { out.append(UInt8(sym)); continue }
                if sym == 256 { return }
                sym -= 257
                guard sym < 29 else { throw Failure() }
                let len = lbase[sym] + (try bits(lext[sym]))
                let ds = try decode(distcode)
                guard ds < 30 else { throw Failure() }
                let dist = dbase[ds] + (try bits(dext[ds]))
                guard dist <= out.count else { throw Failure() }
                let from = out.count - dist
                for i in 0..<len { out.append(out[from + i]) }
            }
        }
    }

    private static let fixedLen: Huffman = {
        var l = [Int](repeating: 8, count: 288)
        for i in 144..<256 { l[i] = 9 }
        for i in 256..<280 { l[i] = 7 }
        return Huffman(l)
    }()
    private static let fixedDist = Huffman([Int](repeating: 5, count: 30))

    static func decompress(_ data: Data) throws -> Data {
        var s = State(src: [UInt8](data))
        var last = 0
        repeat {
            last = try s.bits(1)
            switch try s.bits(2) {
            case 0: try s.stored()
            case 1: try s.codes(fixedLen, fixedDist)
            case 2:
                let nlen = try s.bits(5) + 257, ndist = try s.bits(5) + 1, ncode = try s.bits(4) + 4
                guard nlen <= 286, ndist <= 30 else { throw Failure() }
                var lengths = [Int](repeating: 0, count: 19)
                for i in 0..<ncode { lengths[order[i]] = try s.bits(3) }
                let lencode = Huffman(lengths)
                var ll = [Int]()
                while ll.count < nlen + ndist {
                    let sym = try s.decode(lencode)
                    if sym < 16 { ll.append(sym); continue }
                    var rep = 0, val = 0
                    if sym == 16 {
                        guard let prev = ll.last else { throw Failure() }
                        val = prev; rep = 3 + (try s.bits(2))
                    } else if sym == 17 { rep = 3 + (try s.bits(3)) }
                    else { rep = 11 + (try s.bits(7)) }
                    guard ll.count + rep <= nlen + ndist else { throw Failure() }
                    ll += [Int](repeating: val, count: rep)
                }
                try s.codes(Huffman(Array(ll[0..<nlen])), Huffman(Array(ll[nlen...])))
            default: throw Failure()
            }
        } while last == 0
        return Data(s.out)
    }
}
