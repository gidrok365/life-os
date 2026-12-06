package com.lifeos.personal.data.db

import androidx.room.Entity
import androidx.room.Index
import androidx.room.PrimaryKey

/** Утренний опрос + вечерний отчёт за один день. Ключ — дата yyyy-MM-dd. */
@Entity(tableName = "checkins")
data class CheckIn(
    @PrimaryKey val date: String,
    val sleepHours: Float? = null,
    val sleepQuality: Int? = null,
    val energy: Int? = null,
    val mood: Int? = null,
    val stress: Int? = null,
    val focus: Int? = null,
    val morningIntention: String = "",
    val morningDone: Boolean = false,
    val eveningMood: Int? = null,
    val eveningEnergy: Int? = null,
    val dayRating: Int? = null,
    val wins: String = "",
    val lessons: String = "",
    val gratitude: String = "",
    val tomorrowFocus: String = "",
    val eveningDone: Boolean = false,
    val updatedAt: Long = System.currentTimeMillis(),
)

@Entity(tableName = "tasks", indices = [Index("date"), Index("done")])
data class TaskItem(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val title: String,
    val notes: String = "",
    /** yyyy-MM-dd или null (бэклог) */
    val date: String? = null,
    /** 1 — низкий, 2 — средний, 3 — высокий */
    val priority: Int = 2,
    val estimateMin: Int = 30,
    /** Требуемая энергия: 1 — лёгкая, 2 — средняя, 3 — тяжёлая */
    val energy: Int = 2,
    /** Время начала в минутах от полуночи (после принятия плана) */
    val startMin: Int? = null,
    val done: Boolean = false,
    val goalId: Long? = null,
    val createdAt: Long = System.currentTimeMillis(),
    val completedAt: Long? = null,
)

@Entity(tableName = "journal", indices = [Index("date")])
data class JournalEntry(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val createdAt: Long = System.currentTimeMillis(),
    val date: String,
    val text: String,
    val mood: Int? = null,
    val tags: String = "",
    /** TEXT, VOICE, SHARE, EVENING */
    val source: String = "TEXT",
)

@Entity(tableName = "goals")
data class Goal(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val title: String,
    val description: String = "",
    /** WEEK, MONTH, QUARTER, YEAR, LIFE */
    val horizon: String = "MONTH",
    val progress: Int = 0,
    val targetDate: String? = null,
    val archived: Boolean = false,
    val createdAt: Long = System.currentTimeMillis(),
)

@Entity(tableName = "recovery_logs")
data class RecoveryLog(
    @PrimaryKey val date: String,
    val craving: Int? = null,
    val lapse: Boolean = false,
    val triggers: String = "",
    /** коды симптомов через запятую */
    val symptoms: String = "",
    val note: String = "",
    val updatedAt: Long = System.currentTimeMillis(),
)

@Entity(tableName = "memories")
data class MemoryItem(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    /** FACT, PREFERENCE, PATTERN, GOAL, PERSON, HEALTH, LESSON */
    val category: String = "FACT",
    val content: String,
    /** USER, EVENING, AI, LOCAL */
    val source: String = "USER",
    val sensitive: Boolean = false,
    val pinned: Boolean = false,
    val createdAt: Long = System.currentTimeMillis(),
    val updatedAt: Long = System.currentTimeMillis(),
)

@Entity(tableName = "recommendations", indices = [Index("date")])
data class Recommendation(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val createdAt: Long = System.currentTimeMillis(),
    val date: String,
    val text: String,
    /** LOCAL или имя провайдера ИИ */
    val source: String = "LOCAL",
    /** null, HELPFUL, USELESS, DONE */
    val reaction: String? = null,
)

@Entity(tableName = "summaries", indices = [Index(value = ["period", "periodStart"], unique = true)])
data class Summary(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    /** WEEK или MONTH */
    val period: String,
    val periodStart: String,
    val text: String,
    val createdAt: Long = System.currentTimeMillis(),
)

@Entity(tableName = "health_metrics", primaryKeys = ["date", "type"])
data class HealthMetric(
    val date: String,
    /** STEPS, SLEEP_HOURS, HR_AVG, HR_REST, HRV, WEIGHT, EXERCISE_MIN, ACTIVE_KCAL, TOTAL_KCAL */
    val type: String,
    val value: Double,
    /** MANUAL или HEALTH_CONNECT */
    val source: String = "MANUAL",
    val updatedAt: Long = System.currentTimeMillis(),
)

@Entity(tableName = "photos", indices = [Index("date")])
data class PhotoEntry(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val createdAt: Long = System.currentTimeMillis(),
    val date: String,
    /** имя зашифрованного файла во внутреннем хранилище */
    val fileName: String,
    val caption: String = "",
)

@Entity(tableName = "chat_messages")
data class ChatMessage(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val createdAt: Long = System.currentTimeMillis(),
    /** user / assistant */
    val role: String,
    val text: String,
    val provider: String = "LOCAL",
    val notice: String = "",
)
