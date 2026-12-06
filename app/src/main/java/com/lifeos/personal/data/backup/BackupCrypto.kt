package com.lifeos.personal.data.backup

import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * Шифрование файла резервной копии паролем пользователя:
 * PBKDF2-HMAC-SHA256 (120 000 итераций) → AES-256-GCM.
 * Формат: "LIFEOS1" | salt(16) | iv(12) | ciphertext+tag.
 * Не зависит от Android Keystore — копию можно восстановить на новом телефоне.
 */
object BackupCrypto {
    private val MAGIC = "LIFEOS1".toByteArray(Charsets.US_ASCII)
    private const val ITER = 120_000

    class WrongPasswordException : Exception("Неверный пароль или повреждённый файл")

    private fun derive(password: CharArray, salt: ByteArray): SecretKeySpec {
        val f = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
        val bytes = f.generateSecret(PBEKeySpec(password, salt, ITER, 256)).encoded
        return SecretKeySpec(bytes, "AES")
    }

    fun encrypt(plain: ByteArray, password: String): ByteArray {
        val rnd = SecureRandom()
        val salt = ByteArray(16).also { rnd.nextBytes(it) }
        val iv = ByteArray(12).also { rnd.nextBytes(it) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, derive(password.toCharArray(), salt), GCMParameterSpec(128, iv))
        return MAGIC + salt + iv + c.doFinal(plain)
    }

    fun isBackup(data: ByteArray): Boolean =
        data.size > MAGIC.size + 28 && data.copyOfRange(0, MAGIC.size).contentEquals(MAGIC)

    fun decrypt(data: ByteArray, password: String): ByteArray {
        if (!isBackup(data)) throw IllegalArgumentException("Это не резервная копия LIFE OS")
        var p = MAGIC.size
        val salt = data.copyOfRange(p, p + 16); p += 16
        val iv = data.copyOfRange(p, p + 12); p += 12
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, derive(password.toCharArray(), salt), GCMParameterSpec(128, iv))
        return try { c.doFinal(data, p, data.size - p) } catch (e: javax.crypto.AEADBadTagException) { throw WrongPasswordException() }
    }
}
