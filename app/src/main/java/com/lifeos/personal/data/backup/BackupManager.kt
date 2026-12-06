package com.lifeos.personal.data.backup

import android.content.Context
import android.net.Uri
import androidx.room.withTransaction
import com.lifeos.personal.data.PhotoStore
import com.lifeos.personal.data.db.ChatMessage
import com.lifeos.personal.data.db.CheckIn
import com.lifeos.personal.data.db.Goal
import com.lifeos.personal.data.db.HealthMetric
import com.lifeos.personal.data.db.JournalEntry
import com.lifeos.personal.data.db.LifeDatabase
import com.lifeos.personal.data.db.MemoryItem
import com.lifeos.personal.data.db.PhotoEntry
import com.lifeos.personal.data.db.Recommendation
import com.lifeos.personal.data.db.RecoveryLog
import com.lifeos.personal.data.db.Summary
import com.lifeos.personal.data.db.TaskItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

data class BackupStats(val checkIns: Int, val tasks: Int, val journal: Int, val photos: Int, val memories: Int)

/** Ручной экспорт/импорт всей истории в один зашифрованный файл. */
class BackupManager(private val context: Context, private val db: LifeDatabase, private val photos: PhotoStore) {

    suspend fun export(uri: Uri, password: String, includePhotos: Boolean): BackupStats = withContext(Dispatchers.IO) {
        val root = JSONObject()
        root.put("format", 1).put("exportedAt", System.currentTimeMillis())
        val checkIns = db.checkIns().all()
        val tasks = db.tasks().all()
        val journal = db.journal().all()
        val mems = db.memories().all()
        val photoList = if (includePhotos) db.photos().all() else emptyList()
        root.put("checkins", JSONArray(checkIns.map { Codec.checkIn(it) }))
        root.put("tasks", JSONArray(tasks.map { Codec.task(it) }))
        root.put("journal", JSONArray(journal.map { Codec.journal(it) }))
        root.put("goals", JSONArray(db.goals().all().map { Codec.goal(it) }))
        root.put("recovery", JSONArray(db.recovery().all().map { Codec.recovery(it) }))
        root.put("memories", JSONArray(mems.map { Codec.memory(it) }))
        root.put("recommendations", JSONArray(db.recommendations().all().map { Codec.rec(it) }))
        root.put("summaries", JSONArray(db.summaries().all().map { Codec.summary(it) }))
        root.put("health", JSONArray(db.health().all().map { Codec.health(it) }))
        root.put("chat", JSONArray(db.chat().all().map { Codec.chat(it) }))
        root.put("photos", JSONArray(photoList.map { Codec.photo(it) }))

        val bos = ByteArrayOutputStream()
        ZipOutputStream(bos).use { zip ->
            zip.putNextEntry(ZipEntry("data.json"))
            zip.write(root.toString().toByteArray(Charsets.UTF_8))
            zip.closeEntry()
            photoList.forEach { p ->
                val bytes = photos.loadBytes(p.fileName) ?: return@forEach
                zip.putNextEntry(ZipEntry("photos/${p.fileName}.jpg"))
                zip.write(bytes)
                zip.closeEntry()
            }
        }
        val encrypted = BackupCrypto.encrypt(bos.toByteArray(), password)
        context.contentResolver.openOutputStream(uri, "wt")?.use { it.write(encrypted) }
            ?: throw IllegalStateException("Не удалось открыть файл для записи")
        BackupStats(checkIns.size, tasks.size, journal.size, photoList.size, mems.size)
    }

    suspend fun import(uri: Uri, password: String): BackupStats = withContext(Dispatchers.IO) {
        val data = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            ?: throw IllegalStateException("Не удалось прочитать файл")
        val zipBytes = BackupCrypto.decrypt(data, password)
        var json: JSONObject? = null
        val photoBytes = mutableMapOf<String, ByteArray>()
        ZipInputStream(ByteArrayInputStream(zipBytes)).use { zip ->
            var e = zip.nextEntry
            while (e != null) {
                val bytes = zip.readBytes()
                when {
                    e.name == "data.json" -> json = JSONObject(String(bytes, Charsets.UTF_8))
                    e.name.startsWith("photos/") -> photoBytes[e.name.removePrefix("photos/").removeSuffix(".jpg")] = bytes
                }
                e = zip.nextEntry
            }
        }
        val root = json ?: throw IllegalStateException("В копии нет данных")
        fun arr(name: String): List<JSONObject> {
            val a = root.optJSONArray(name) ?: return emptyList()
            return (0 until a.length()).map { a.getJSONObject(it) }
        }
        val checkIns = arr("checkins").map { Codec.checkIn(it) }
        val tasks = arr("tasks").map { Codec.task(it) }
        val journal = arr("journal").map { Codec.journal(it) }
        val mems = arr("memories").map { Codec.memory(it) }
        // Фото пере-шифровываются ключом этого устройства.
        val newPhotos = arr("photos").mapNotNull { o ->
            val p = Codec.photo(o)
            val bytes = photoBytes[p.fileName] ?: return@mapNotNull null
            p.copy(fileName = photos.saveJpegBytes(bytes))
        }
        db.withTransaction {
            listOf<suspend () -> Unit>(
                { db.checkIns().clear() }, { db.tasks().clear() }, { db.journal().clear() }, { db.goals().clear() },
                { db.recovery().clear() }, { db.memories().clear() }, { db.recommendations().clear() },
                { db.summaries().clear() }, { db.health().clear() }, { db.chat().clear() }, { db.photos().clear() },
            ).forEach { it() }
            db.checkIns().insertAll(checkIns)
            db.tasks().insertAll(tasks)
            db.journal().insertAll(journal)
            db.goals().insertAll(arr("goals").map { Codec.goal(it) })
            db.recovery().insertAll(arr("recovery").map { Codec.recovery(it) })
            db.memories().insertAll(mems)
            db.recommendations().insertAll(arr("recommendations").map { Codec.rec(it) })
            db.summaries().insertAll(arr("summaries").map { Codec.summary(it) })
            db.health().insertAll(arr("health").map { Codec.health(it) })
            db.chat().insertAll(arr("chat").map { Codec.chat(it) })
            db.photos().insertAll(newPhotos)
        }
        BackupStats(checkIns.size, tasks.size, journal.size, newPhotos.size, mems.size)
    }

    /** Читаемый текстовый экспорт дневника и опросов (без шифрования — пользователь решает, куда его отправить). */
    suspend fun plainTextExport(): String = withContext(Dispatchers.IO) {
        val sb = StringBuilder("LIFE OS — экспорт дневника\n\n")
        val byDate = db.journal().all().groupBy { it.date }
        val checkIns = db.checkIns().all().associateBy { it.date }
        (byDate.keys + checkIns.keys).toSortedSet().reversed().forEach { d ->
            sb.append("=== ").append(d).append(" ===\n")
            checkIns[d]?.let { c ->
                sb.append("Сон: ${c.sleepHours ?: "—"} ч, энергия ${c.energy ?: "—"}, настроение ${c.mood ?: "—"}, стресс ${c.stress ?: "—"}\n")
                if (c.wins.isNotBlank()) sb.append("Победы: ${c.wins}\n")
                if (c.lessons.isNotBlank()) sb.append("Уроки: ${c.lessons}\n")
                if (c.gratitude.isNotBlank()) sb.append("Благодарность: ${c.gratitude}\n")
            }
            byDate[d]?.sortedBy { it.createdAt }?.forEach { sb.append("— ").append(it.text).append('\n') }
            sb.append('\n')
        }
        sb.toString()
    }
}

/** JSON-кодек для резервных копий (явный, без рефлексии). */
object Codec {
    private fun JSONObject.optIntOrNull(k: String): Int? = if (isNull(k) || !has(k)) null else optInt(k)
    private fun JSONObject.optLongOrNull(k: String): Long? = if (isNull(k) || !has(k)) null else optLong(k)
    private fun JSONObject.optFloatOrNull(k: String): Float? = if (isNull(k) || !has(k)) null else optDouble(k).toFloat()
    private fun JSONObject.optStrOrNull(k: String): String? = if (isNull(k) || !has(k)) null else optString(k)
    private fun JSONObject.putN(k: String, v: Any?): JSONObject = put(k, v ?: JSONObject.NULL)

    fun checkIn(c: CheckIn) = JSONObject().put("date", c.date).putN("sleepHours", c.sleepHours?.toDouble())
        .putN("sleepQuality", c.sleepQuality).putN("energy", c.energy).putN("mood", c.mood).putN("stress", c.stress)
        .putN("focus", c.focus).put("morningIntention", c.morningIntention).put("morningDone", c.morningDone)
        .putN("eveningMood", c.eveningMood).putN("eveningEnergy", c.eveningEnergy).putN("dayRating", c.dayRating)
        .put("wins", c.wins).put("lessons", c.lessons).put("gratitude", c.gratitude).put("tomorrowFocus", c.tomorrowFocus)
        .put("eveningDone", c.eveningDone).put("updatedAt", c.updatedAt)

    fun checkIn(o: JSONObject) = CheckIn(
        date = o.getString("date"), sleepHours = o.optFloatOrNull("sleepHours"), sleepQuality = o.optIntOrNull("sleepQuality"),
        energy = o.optIntOrNull("energy"), mood = o.optIntOrNull("mood"), stress = o.optIntOrNull("stress"),
        focus = o.optIntOrNull("focus"), morningIntention = o.optString("morningIntention"), morningDone = o.optBoolean("morningDone"),
        eveningMood = o.optIntOrNull("eveningMood"), eveningEnergy = o.optIntOrNull("eveningEnergy"), dayRating = o.optIntOrNull("dayRating"),
        wins = o.optString("wins"), lessons = o.optString("lessons"), gratitude = o.optString("gratitude"),
        tomorrowFocus = o.optString("tomorrowFocus"), eveningDone = o.optBoolean("eveningDone"), updatedAt = o.optLong("updatedAt"),
    )

    fun task(t: TaskItem) = JSONObject().put("id", t.id).put("title", t.title).put("notes", t.notes).putN("date", t.date)
        .put("priority", t.priority).put("estimateMin", t.estimateMin).put("energy", t.energy).putN("startMin", t.startMin)
        .put("done", t.done).putN("goalId", t.goalId).put("createdAt", t.createdAt).putN("completedAt", t.completedAt)

    fun task(o: JSONObject) = TaskItem(
        id = o.optLong("id"), title = o.getString("title"), notes = o.optString("notes"), date = o.optStrOrNull("date"),
        priority = o.optInt("priority", 2), estimateMin = o.optInt("estimateMin", 30), energy = o.optInt("energy", 2),
        startMin = o.optIntOrNull("startMin"), done = o.optBoolean("done"), goalId = o.optLongOrNull("goalId"),
        createdAt = o.optLong("createdAt"), completedAt = o.optLongOrNull("completedAt"),
    )

    fun journal(e: JournalEntry) = JSONObject().put("id", e.id).put("createdAt", e.createdAt).put("date", e.date)
        .put("text", e.text).putN("mood", e.mood).put("tags", e.tags).put("source", e.source)

    fun journal(o: JSONObject) = JournalEntry(
        id = o.optLong("id"), createdAt = o.optLong("createdAt"), date = o.getString("date"), text = o.optString("text"),
        mood = o.optIntOrNull("mood"), tags = o.optString("tags"), source = o.optString("source", "TEXT"),
    )

    fun goal(g: Goal) = JSONObject().put("id", g.id).put("title", g.title).put("description", g.description)
        .put("horizon", g.horizon).put("progress", g.progress).putN("targetDate", g.targetDate)
        .put("archived", g.archived).put("createdAt", g.createdAt)

    fun goal(o: JSONObject) = Goal(
        id = o.optLong("id"), title = o.getString("title"), description = o.optString("description"),
        horizon = o.optString("horizon", "MONTH"), progress = o.optInt("progress"), targetDate = o.optStrOrNull("targetDate"),
        archived = o.optBoolean("archived"), createdAt = o.optLong("createdAt"),
    )

    fun recovery(r: RecoveryLog) = JSONObject().put("date", r.date).putN("craving", r.craving).put("lapse", r.lapse)
        .put("triggers", r.triggers).put("symptoms", r.symptoms).put("note", r.note).put("updatedAt", r.updatedAt)

    fun recovery(o: JSONObject) = RecoveryLog(
        date = o.getString("date"), craving = o.optIntOrNull("craving"), lapse = o.optBoolean("lapse"),
        triggers = o.optString("triggers"), symptoms = o.optString("symptoms"), note = o.optString("note"), updatedAt = o.optLong("updatedAt"),
    )

    fun memory(m: MemoryItem) = JSONObject().put("id", m.id).put("category", m.category).put("content", m.content)
        .put("source", m.source).put("sensitive", m.sensitive).put("pinned", m.pinned)
        .put("createdAt", m.createdAt).put("updatedAt", m.updatedAt)

    fun memory(o: JSONObject) = MemoryItem(
        id = o.optLong("id"), category = o.optString("category", "FACT"), content = o.getString("content"),
        source = o.optString("source", "USER"), sensitive = o.optBoolean("sensitive"), pinned = o.optBoolean("pinned"),
        createdAt = o.optLong("createdAt"), updatedAt = o.optLong("updatedAt"),
    )

    fun rec(r: Recommendation) = JSONObject().put("id", r.id).put("createdAt", r.createdAt).put("date", r.date)
        .put("text", r.text).put("source", r.source).putN("reaction", r.reaction)

    fun rec(o: JSONObject) = Recommendation(
        id = o.optLong("id"), createdAt = o.optLong("createdAt"), date = o.getString("date"), text = o.optString("text"),
        source = o.optString("source", "LOCAL"), reaction = o.optStrOrNull("reaction"),
    )

    fun summary(s: Summary) = JSONObject().put("id", s.id).put("period", s.period).put("periodStart", s.periodStart)
        .put("text", s.text).put("createdAt", s.createdAt)

    fun summary(o: JSONObject) = Summary(
        id = o.optLong("id"), period = o.getString("period"), periodStart = o.getString("periodStart"),
        text = o.optString("text"), createdAt = o.optLong("createdAt"),
    )

    fun health(h: HealthMetric) = JSONObject().put("date", h.date).put("type", h.type).put("value", h.value)
        .put("source", h.source).put("updatedAt", h.updatedAt)

    fun health(o: JSONObject) = HealthMetric(
        date = o.getString("date"), type = o.getString("type"), value = o.optDouble("value"),
        source = o.optString("source", "MANUAL"), updatedAt = o.optLong("updatedAt"),
    )

    fun chat(c: ChatMessage) = JSONObject().put("id", c.id).put("createdAt", c.createdAt).put("role", c.role)
        .put("text", c.text).put("provider", c.provider).put("notice", c.notice)

    fun chat(o: JSONObject) = ChatMessage(
        id = o.optLong("id"), createdAt = o.optLong("createdAt"), role = o.getString("role"), text = o.optString("text"),
        provider = o.optString("provider", "LOCAL"), notice = o.optString("notice"),
    )

    fun photo(p: PhotoEntry) = JSONObject().put("id", p.id).put("createdAt", p.createdAt).put("date", p.date)
        .put("fileName", p.fileName).put("caption", p.caption)

    fun photo(o: JSONObject) = PhotoEntry(
        id = o.optLong("id"), createdAt = o.optLong("createdAt"), date = o.getString("date"),
        fileName = o.getString("fileName"), caption = o.optString("caption"),
    )
}
