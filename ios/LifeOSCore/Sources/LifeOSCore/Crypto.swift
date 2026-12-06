import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
#if canImport(CommonCrypto)
import CommonCrypto
#endif

/// Шифрование файла резервной копии паролем пользователя — байт-в-байт как Android `BackupCrypto.kt`:
/// PBKDF2-HMAC-SHA256 (120 000 итераций) → AES-256-GCM (тег 128 бит).
/// Формат: "LIFEOS1" | salt(16) | iv(12) | ciphertext+tag.
public enum BackupCrypto {
    public static let magic = Data("LIFEOS1".utf8)
    public static let iterations = 120_000

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case notBackup, wrongPassword
        public var description: String {
            switch self {
            case .notBackup: "Это не резервная копия LIFE OS"
            case .wrongPassword: "Неверный пароль или повреждённый файл"
            }
        }
    }

    public static func deriveKey(password: String, salt: Data, iterations: Int = iterations) -> SymmetricKey {
        let pw = Data(password.utf8)
        #if canImport(CommonCrypto)
        var out = [UInt8](repeating: 0, count: 32)
        let status = pw.withUnsafeBytes { p in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.baseAddress?.assumingMemoryBound(to: Int8.self), pw.count,
                                     s.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &out, 32)
            }
        }
        precondition(status == kCCSuccess, "PBKDF2 failed")
        return SymmetricKey(data: out)
        #else
        return SymmetricKey(data: pbkdf2SHA256(password: pw, salt: salt, iterations: iterations, length: 32))
        #endif
    }

    /// Переносимая реализация PBKDF2-HMAC-SHA256 (RFC 8018) для платформ без CommonCrypto.
    static func pbkdf2SHA256(password: Data, salt: Data, iterations: Int, length: Int) -> Data {
        let key = SymmetricKey(data: password)
        var out = Data()
        var block: UInt32 = 1
        while out.count < length {
            var s = salt
            withUnsafeBytes(of: block.bigEndian) { s.append(contentsOf: $0) }
            var u = Data(HMAC<SHA256>.authenticationCode(for: s, using: key))
            var t = [UInt8](u)
            if iterations > 1 {
                for _ in 1..<iterations {
                    u = Data(HMAC<SHA256>.authenticationCode(for: u, using: key))
                    let ub = [UInt8](u)
                    for i in 0..<t.count { t[i] ^= ub[i] }
                }
            }
            out.append(contentsOf: t)
            block += 1
        }
        return out.prefix(length)
    }

    public static func encrypt(_ plain: Data, password: String) throws -> Data {
        var salt = Data(count: 16), iv = Data(count: 12)
        salt.withUnsafeMutableBytes { fillRandom($0) }
        iv.withUnsafeMutableBytes { fillRandom($0) }
        return try encrypt(plain, password: password, salt: salt, iv: iv)
    }

    static func encrypt(_ plain: Data, password: String, salt: Data, iv: Data) throws -> Data {
        let box = try AES.GCM.seal(plain, using: deriveKey(password: password, salt: salt), nonce: AES.GCM.Nonce(data: iv))
        return magic + salt + iv + box.ciphertext + box.tag
    }

    public static func isBackup(_ data: Data) -> Bool {
        data.count > magic.count + 28 && data.prefix(magic.count) == magic
    }

    public static func decrypt(_ data: Data, password: String) throws -> Data {
        guard isBackup(data) else { throw Failure.notBackup }
        let d = Data(data) // нормализуем индексы
        let salt = d.subdata(in: 7..<23), iv = d.subdata(in: 23..<35), body = d.subdata(in: 35..<d.count)
        guard body.count >= 16 else { throw Failure.wrongPassword }
        do {
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv), ciphertext: body.prefix(body.count - 16), tag: body.suffix(16))
            return try AES.GCM.open(box, using: deriveKey(password: password, salt: salt))
        } catch {
            throw Failure.wrongPassword
        }
    }

    static func fillRandom(_ buf: UnsafeMutableRawBufferPointer) {
        var g = SystemRandomNumberGenerator()
        for i in 0..<buf.count { buf[i] = UInt8.random(in: 0...255, using: &g) }
    }
}

/// Шифрование записей в базе (AES-256-GCM). Ключ хранится в Keychain приложения.
public protocol FieldCipher: Sendable {
    func seal(_ plain: Data) throws -> Data
    func open(_ sealed: Data) throws -> Data
}

public struct AESGCMCipher: FieldCipher {
    private let keyData: Data
    public init(keyData: Data) { self.keyData = keyData }

    public static func randomKey() -> Data {
        var d = Data(count: 32)
        d.withUnsafeMutableBytes { BackupCrypto.fillRandom($0) }
        return d
    }

    public func seal(_ plain: Data) throws -> Data {
        guard let c = try AES.GCM.seal(plain, using: SymmetricKey(data: keyData)).combined else { throw CodecError("seal") }
        return c
    }
    public func open(_ sealed: Data) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: SymmetricKey(data: keyData))
    }
}
