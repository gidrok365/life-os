import Foundation
import Compression
import LifeOSCore

/// Чтение экспорта «Здоровья» (Здоровье → профиль → «Экспортировать все медданные»): export.zip или export.xml.
/// Файл читается потоком прямо на телефоне — в памяти только текущий кусок, наружу ничего не уходит.
/// Так приходят и данные браслета (Mi Band через Mi Fitness), если его приложение пишет в «Здоровье».
enum HealthExport {
    struct Failure: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct Result: Sendable {
        let rows: [String: HealthRow]
        let records: Int
        let sources: [String]
    }

    /// Читает файл за последние `days` дней. `progress` получает число прочитанных мегабайт.
    static func read(_ url: URL, since: String, progress: @escaping @Sendable (Int) -> Void) async throws -> Result {
        try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let fh = try FileHandle(forReadingFrom: url)
            defer { try? fh.close() }
            let scanner = AppleHealthScanner(since: since)
            let head = try fh.read(upToCount: 4) ?? Data()
            var total = 0, lastReport = 0
            func consume(_ chunk: Data) {
                scanner.feed(chunk)
                total += chunk.count
                if total - lastReport > 8_000_000 { lastReport = total; progress(total / 1_000_000) }
            }
            if head.starts(with: [0x50, 0x4B]) {
                let entry = try zipEntry(fh, matching: "export.xml")
                try fh.seek(toOffset: entry.dataOffset)
                var remaining = entry.compressedSize
                let readRaw: (Int) throws -> Data? = { want in
                    guard remaining > 0 else { return nil }
                    let n = Int(min(UInt64(want), remaining))
                    guard let d = try fh.read(upToCount: n), !d.isEmpty else { return nil }
                    remaining -= UInt64(d.count)
                    return d
                }
                if entry.method == 0 {
                    while let d = try readRaw(1 << 20) { consume(d) }
                } else if entry.method == 8 {
                    // .zlib в Compression — это «сырой» DEFLATE, как в ZIP.
                    let filter = try InputFilter<Data>(.decompress, using: .zlib, bufferCapacity: 1 << 16, readingFrom: readRaw)
                    while let d = try filter.readData(ofLength: 1 << 20), !d.isEmpty { consume(d) }
                } else {
                    throw Failure(message: "Неизвестный способ сжатия архива. Распакуйте его в «Файлах» и выберите export.xml.")
                }
            } else {
                try fh.seek(toOffset: 0)
                while let d = try fh.read(upToCount: 1 << 20), !d.isEmpty { consume(d) }
            }
            let rows = scanner.finish()
            return Result(rows: rows, records: scanner.records, sources: scanner.sourceNames.sorted())
        }.value
    }

    struct Entry { let method: Int; let compressedSize: UInt64; let dataOffset: UInt64 }

    private static func u16(_ d: Data, _ p: Int) -> UInt64 { UInt64(d[d.startIndex + p]) | UInt64(d[d.startIndex + p + 1]) << 8 }
    private static func u32(_ d: Data, _ p: Int) -> UInt64 { u16(d, p) | u16(d, p + 2) << 16 }
    private static func u64(_ d: Data, _ p: Int) -> UInt64 { u32(d, p) | u32(d, p + 4) << 32 }

    /// Находит файл в ZIP по центральному каталогу (в том числе ZIP64 — экспорт бывает больше 4 ГБ).
    static func zipEntry(_ fh: FileHandle, matching suffix: String) throws -> Entry {
        let size = try fh.seekToEnd()
        let tailLen = min(size, 65_557)
        try fh.seek(toOffset: size - tailLen)
        let tail = try fh.read(upToCount: Int(tailLen)) ?? Data()
        var e = tail.count - 22
        while e >= 0 && u32(tail, e) != 0x0605_4B50 { e -= 1 }
        guard e >= 0 else { throw Failure(message: "Это не ZIP-архив.") }
        var cdSize = u32(tail, e + 12), cdOff = u32(tail, e + 16)
        if cdOff == 0xFFFF_FFFF || cdSize == 0xFFFF_FFFF {
            // ZIP64: локатор лежит прямо перед концом каталога.
            guard e >= 20, u32(tail, e - 20) == 0x0706_4B50 else { throw Failure(message: "Архив повреждён (ZIP64).") }
            let rec = u64(tail, e - 20 + 8)
            try fh.seek(toOffset: rec)
            let z = try fh.read(upToCount: 56) ?? Data()
            guard z.count == 56, u32(z, 0) == 0x0606_4B50 else { throw Failure(message: "Архив повреждён (ZIP64).") }
            cdSize = u64(z, 40); cdOff = u64(z, 48)
        }
        guard cdSize < 200_000_000 else { throw Failure(message: "Слишком большой каталог архива.") }
        try fh.seek(toOffset: cdOff)
        let cd = try fh.read(upToCount: Int(cdSize)) ?? Data()
        var p = 0
        while p + 46 <= cd.count, u32(cd, p) == 0x0201_4B50 {
            let method = Int(u16(cd, p + 10))
            var csize = u32(cd, p + 20), usize = u32(cd, p + 24)
            let nl = Int(u16(cd, p + 28)), xl = Int(u16(cd, p + 30)), cl = Int(u16(cd, p + 32))
            var lo = u32(cd, p + 42)
            guard p + 46 + nl + xl <= cd.count else { break }
            let name = String(decoding: cd.subdata(in: (cd.startIndex + p + 46)..<(cd.startIndex + p + 46 + nl)), as: UTF8.self)
            // Дополнительное поле ZIP64 (0x0001): размеры и смещение, если в заголовке 0xFFFFFFFF.
            var x = p + 46 + nl
            let xEnd = x + xl
            while x + 4 <= xEnd {
                let id = u16(cd, x), len = Int(u16(cd, x + 2))
                if id == 1 {
                    var q = x + 4
                    if usize == 0xFFFF_FFFF { usize = u64(cd, q); q += 8 }
                    if csize == 0xFFFF_FFFF { csize = u64(cd, q); q += 8 }
                    if lo == 0xFFFF_FFFF { lo = u64(cd, q) }
                }
                x += 4 + len
            }
            p += 46 + nl + xl + cl
            guard name == suffix || name.hasSuffix("/" + suffix) else { continue }
            try fh.seek(toOffset: lo)
            let lh = try fh.read(upToCount: 30) ?? Data()
            guard lh.count == 30, u32(lh, 0) == 0x0403_4B50 else { throw Failure(message: "Архив повреждён.") }
            let start = lo + 30 + u16(lh, 26) + u16(lh, 28)
            return Entry(method: method, compressedSize: csize, dataOffset: start)
        }
        throw Failure(message: "В архиве нет export.xml.")
    }
}
