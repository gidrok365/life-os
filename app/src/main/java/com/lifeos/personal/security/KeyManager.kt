package com.lifeos.personal.security

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Единая точка работы с ключами. Мастер-ключ AES-256 генерируется внутри Android Keystore
 * и не может быть извлечён. Им шифруются: пароль базы данных, фотографии, API-ключи.
 */
object KeyManager {
    private const val KEYSTORE = "AndroidKeyStore"
    private const val ALIAS = "lifeos_master_v1"
    private const val TRANSFORM = "AES/GCM/NoPadding"
    private const val PREFS = "lifeos_secure"
    private const val DB_PASS = "db_pass"

    @Synchronized
    private fun masterKey(): SecretKey {
        val ks = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        gen.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    fun encrypt(plain: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORM)
        cipher.init(Cipher.ENCRYPT_MODE, masterKey())
        val iv = cipher.iv
        val ct = cipher.doFinal(plain)
        return byteArrayOf(iv.size.toByte()) + iv + ct
    }

    fun decrypt(blob: ByteArray): ByteArray {
        val ivLen = blob[0].toInt()
        val iv = blob.copyOfRange(1, 1 + ivLen)
        val ct = blob.copyOfRange(1 + ivLen, blob.size)
        val cipher = Cipher.getInstance(TRANSFORM)
        cipher.init(Cipher.DECRYPT_MODE, masterKey(), GCMParameterSpec(128, iv))
        return cipher.doFinal(ct)
    }

    fun encryptString(value: String): String =
        Base64.encodeToString(encrypt(value.toByteArray(Charsets.UTF_8)), Base64.NO_WRAP)

    fun decryptString(value: String): String =
        String(decrypt(Base64.decode(value, Base64.NO_WRAP)), Charsets.UTF_8)

    @Synchronized
    fun databasePassphrase(context: Context): ByteArray {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val stored = prefs.getString(DB_PASS, null)
        if (stored != null) return decrypt(Base64.decode(stored, Base64.NO_WRAP))
        val raw = ByteArray(32).also { SecureRandom().nextBytes(it) }
        // SQLCipher принимает байты пароля; используем hex, чтобы исключить нулевые байты.
        val pass = raw.joinToString("") { "%02x".format(it) }.toByteArray(Charsets.UTF_8)
        prefs.edit().putString(DB_PASS, Base64.encodeToString(encrypt(pass), Base64.NO_WRAP)).commit()
        return pass
    }

    // ---- секреты (API-ключи) ----
    fun putSecret(context: Context, name: String, value: String?) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (value.isNullOrBlank()) prefs.edit().remove("secret_$name").apply()
        else prefs.edit().putString("secret_$name", encryptString(value.trim())).apply()
    }

    fun getSecret(context: Context, name: String): String? {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val v = prefs.getString("secret_$name", null) ?: return null
        return runCatching { decryptString(v) }.getOrNull()
    }

    fun hasSecret(context: Context, name: String): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).contains("secret_$name")

    fun clearSecrets(context: Context) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        prefs.all.keys.filter { it.startsWith("secret_") }.forEach { editor.remove(it) }
        editor.apply()
    }
}
