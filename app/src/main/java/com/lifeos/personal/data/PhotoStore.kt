package com.lifeos.personal.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import com.lifeos.personal.security.KeyManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID

/** Фотографии хранятся только во внутренней памяти приложения и зашифрованы ключом из Keystore. */
class PhotoStore(private val context: Context) {
    private val dir: File get() = File(context.filesDir, "photos").apply { mkdirs() }

    suspend fun saveBitmap(bitmap: Bitmap, rotation: Int = 0): String = withContext(Dispatchers.IO) {
        val scaled = scaleDown(bitmap, 1600)
        val rotated = if (rotation != 0) {
            val m = Matrix().apply { postRotate(rotation.toFloat()) }
            Bitmap.createBitmap(scaled, 0, 0, scaled.width, scaled.height, m, true)
        } else scaled
        val bos = ByteArrayOutputStream()
        rotated.compress(Bitmap.CompressFormat.JPEG, 85, bos)
        saveJpegBytes(bos.toByteArray())
    }

    fun saveJpegBytes(bytes: ByteArray): String {
        val name = UUID.randomUUID().toString() + ".enc"
        File(dir, name).writeBytes(KeyManager.encrypt(bytes))
        return name
    }

    suspend fun saveFromUri(uri: Uri): String? = withContext(Dispatchers.IO) {
        val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@withContext null
        val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return@withContext null
        saveBitmap(bmp)
    }

    suspend fun loadBytes(fileName: String): ByteArray? = withContext(Dispatchers.IO) {
        val f = File(dir, fileName)
        if (!f.exists()) null else runCatching { KeyManager.decrypt(f.readBytes()) }.getOrNull()
    }

    suspend fun loadBitmap(fileName: String, maxSide: Int = 1600): Bitmap? {
        val bytes = loadBytes(fileName) ?: return null
        return withContext(Dispatchers.Default) {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
            var sample = 1
            while (opts.outWidth / sample > maxSide * 2 || opts.outHeight / sample > maxSide * 2) sample *= 2
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
        }
    }

    fun delete(fileName: String) { File(dir, fileName).delete() }

    fun deleteAll() { dir.listFiles()?.forEach { it.delete() } }

    private fun scaleDown(b: Bitmap, maxSide: Int): Bitmap {
        val side = maxOf(b.width, b.height)
        if (side <= maxSide) return b
        val k = maxSide.toFloat() / side
        return Bitmap.createScaledBitmap(b, (b.width * k).toInt(), (b.height * k).toInt(), true)
    }
}
