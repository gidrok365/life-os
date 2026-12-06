package com.lifeos.personal.data

import android.content.Context
import androidx.room.withTransaction
import com.lifeos.personal.ai.AiEngine
import com.lifeos.personal.ai.AiMessage
import com.lifeos.personal.ai.AiProvider
import com.lifeos.personal.ai.AiResult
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
import com.lifeos.personal.data.prefs.SettingsStore
import com.lifeos.personal.domain.ContextBuilder
import com.lifeos.personal.domain.ContextData
import com.lifeos.personal.domain.DayContext
import com.lifeos.personal.domain.Days
import com.lifeos.personal.domain.LocalEngine
import com.lifeos.personal.domain.ParsedInput
import com.lifeos.personal.widget.WidgetUpdater
import kotlinx.coroutines.flow.Flow
import java.time.LocalDate
import java.time.temporal.ChronoUnit

class LifeRepository(
    private val context: Context,
    val db: LifeDatabase,
    val settings: SettingsStore,
    val ai: AiEngine,
    val photos: PhotoStore,
) {
    // ---------- наблюдение ----------
    fun checkIn(date: String): Flow<CheckIn?> = db.checkIns().observe(date)
    fun checkInsSince(from: String): Flow<List<CheckIn>> = db.checkIns().observeSince(from)
    fun tasksFor(date: String): Flow<List<TaskItem>> = db.tasks().observeForDate(date)
    fun allTasks(): Flow<List<TaskItem>> = db.tasks().observeAll()
    fun journal(): Flow<List<JournalEntry>> = db.journal().observeAll()
    fun goals(): Flow<List<Goal>> = db.goals().observeAll()
    fun memories(): Flow<List<MemoryItem>> = db.memories().observeAll()
    fun recommendations(date: String): Flow<List<Recommendation>> = db.recommendations().observeForDate(date)
    fun summaries(): Flow<List<Summary>> = db.summaries().observeAll()
    fun healthFor(date: String): Flow<List<HealthMetric>> = db.health().observeForDate(date)
    fun recoveryLog(date: String): Flow<RecoveryLog?> = db.recovery().observe(date)
    fun recoveryLogs(): Flow<List<RecoveryLog>> = db.recovery().observeAll()
    fun photoList(): Flow<List<PhotoEntry>> = db.photos().observeAll()
    fun chat(): Flow<List<ChatMessage>> = db.chat().observeAll()

    // ---------- опросы ----------
    suspend fun saveCheckIn(c: CheckIn) {
        db.checkIns().upsert(c.copy(updatedAt = System.currentTimeMillis()))
        WidgetUpdater.updateAll(context)
    }

    suspend fun getCheckIn(date: String) = db.checkIns().get(date)

    // ---------- задачи ----------
    suspend fun addTask(t: TaskItem): Long {
        val id = db.tasks().insert(t)
        WidgetUpdater.updateAll(context)
        return id
    }

    suspend fun saveTask(t: TaskItem) {
        db.tasks().upsert(t)
        WidgetUpdater.updateAll(context)
    }

    suspend fun toggleTask(t: TaskItem) = saveTask(
        t.copy(done = !t.done, completedAt = if (!t.done) System.currentTimeMillis() else null)
    )

    suspend fun deleteTask(t: TaskItem) {
        db.tasks().delete(t)
        WidgetUpdater.updateAll(context)
    }

    suspend fun moveToDate(tasks: List<TaskItem>, date: String?) {
        tasks.forEach { db.tasks().upsert(it.copy(date = date, startMin = null)) }
        WidgetUpdater.updateAll(context)
    }

    suspend fun tasksForDate(date: String) = db.tasks().forDate(date)

    suspend fun applySchedule(starts: Map<Long, Int>) {
        db.withTransaction {
            starts.forEach { (id, start) -> db.tasks().get(id)?.let { db.tasks().upsert(it.copy(startMin = start)) } }
        }
        WidgetUpdater.updateAll(context)
    }

    // ---------- дневник ----------
    suspend fun addJournal(text: String, mood: Int? = null, source: String = "TEXT", date: String = Days.today()): Long =
        db.journal().insert(JournalEntry(date = date, text = text.trim(), mood = mood, source = source))

    suspend fun saveJournal(e: JournalEntry) = db.journal().upsert(e)
    suspend fun deleteJournal(e: JournalEntry) = db.journal().delete(e)

    // ---------- цели ----------
    suspend fun saveGoal(g: Goal) = db.goals().upsert(g)
    suspend fun deleteGoal(g: Goal) = db.goals().delete(g)

    // ---------- восстановление ----------
    suspend fun saveRecovery(r: RecoveryLog) = db.recovery().upsert(r.copy(updatedAt = System.currentTimeMillis()))

    // ---------- память ----------
    suspend fun saveMemory(m: MemoryItem) = db.memories().upsert(m.copy(updatedAt = System.currentTimeMillis()))
    suspend fun deleteMemory(m: MemoryItem) = db.memories().delete(m)

    // ---------- здоровье ----------
    suspend fun saveMetric(m: HealthMetric) = db.health().upsert(m)
    suspend fun deleteMetric(date: String, type: String) = db.health().delete(date, type)

    // ---------- рекомендации ----------
    suspend fun reactToRecommendation(r: Recommendation, reaction: String?) =
        db.recommendations().upsert(r.copy(reaction = reaction))

    // ---------- поиск по истории ----------
    data class SearchResults(val journal: List<JournalEntry>, val tasks: List<TaskItem>, val memories: List<MemoryItem>)

    suspend fun search(q: String): SearchResults {
        val query = q.trim()
        if (query.length < 2) return SearchResults(emptyList(), emptyList(), emptyList())
        return SearchResults(db.journal().search(query), db.tasks().search(query), db.memories().search(query))
    }

    // ---------- состояние дня ----------
    suspend fun dayContext(date: String = Days.today()): DayContext {
        val s = settings.current()
        val lastJournal = db.journal().recent(1).firstOrNull()
        val since = lastJournal?.let { ChronoUnit.DAYS.between(LocalDate.parse(it.date), LocalDate.now()).toInt() }
        return DayContext(
            checkIn = db.checkIns().get(date),
            health = db.health().forDate(date).associate { it.type to it.value },
            recovery = db.recovery().since(date).firstOrNull { it.date == date },
            recoveryEnabled = s.recoveryEnabled,
            tasksToday = db.tasks().forDate(date),
            daysSinceJournal = since,
            nowMin = Days.nowMin(),
        )
    }

    suspend fun patterns(): List<String> =
        LocalEngine.patterns(db.checkIns().since(Days.daysAgo(90)), db.tasks().since(Days.daysAgo(90)))

    suspend fun buildContext(question: String): String {
        val s = settings.current()
        val data = ContextData(
            userName = s.userName,
            checkIns = db.checkIns().since(Days.daysAgo(7)),
            tasksToday = db.tasks().forDate(Days.today()),
            goals = db.goals().active(),
            memories = db.memories().all(),
            summaries = db.summaries().recent(3),
            recommendations = db.recommendations().recent(20),
            journal = db.journal().recent(5),
            health = db.health().since(Days.daysAgo(5)),
            recovery = if (s.recoveryEnabled) db.recovery().since(Days.daysAgo(7)) else emptyList(),
            recoveryLabel = s.recoveryLabel,
            patterns = patterns(),
        )
        return ContextBuilder.build(data, ai.effectiveCategories(s), question, Days.today())
    }

    /** Рекомендации на день: ИИ (если настроен) или локальный алгоритм. */
    suspend fun generateRecommendations(): AiResult {
        val ctx = dayContext()
        val local = LocalEngine.recommendations(ctx)
        val s = settings.current()
        val provider = ai.provider(s)
        var notice = ""
        var lines = local
        var source = "LOCAL"
        if (provider != AiProvider.LOCAL) {
            val question = "Дай 3–5 конкретных рекомендаций на сегодня с учётом состояния, плана и истории реакций на прошлые советы."
            val prompt = buildContext(question) + "\n\nЗапрос: " + question
            val (reply, reason) = ai.complete(ContextBuilder.SYSTEM_PROMPT, listOf(AiMessage("user", prompt)))
            if (reply != null) {
                val clean = ContextBuilder.extractMemorySuggestions(reply.text).first
                val parsed = ContextBuilder.splitRecommendations(clean)
                lines = parsed.ifEmpty { listOf(clean) }
                source = provider.name
            } else notice = "ИИ недоступен: $reason. Показаны рекомендации локального алгоритма."
        }
        val today = Days.today()
        db.recommendations().clearUnratedForDate(today)
        lines.forEach { db.recommendations().insert(Recommendation(date = today, text = it, source = source)) }
        return AiResult(lines.joinToString("\n"), if (source == "LOCAL") AiProvider.LOCAL else provider, notice)
    }

    /** Сообщение ассистенту с автоматическим откатом на локальный алгоритм. */
    suspend fun ask(question: String): AiResult {
        db.chat().insert(ChatMessage(role = "user", text = question))
        val s = settings.current()
        val provider = ai.provider(s)

        val remember = Regex("^\\s*запомни[,:]?\\s+(.+)", RegexOption.IGNORE_CASE).find(question)
        if (remember != null) {
            val fact = remember.groupValues[1].trim()
            db.memories().upsert(MemoryItem(content = fact, source = "USER"))
            val text = "Сохранено в память: «$fact». Посмотреть и изменить — раздел «Память»."
            db.chat().insert(ChatMessage(role = "assistant", text = text, provider = "LOCAL"))
            return AiResult(text, AiProvider.LOCAL)
        }

        val ctx = dayContext()
        val lastSummary = db.summaries().recent(1).firstOrNull()?.text
        val pats = patterns()
        val localAnswer = { LocalEngine.chatReply(question, ctx, pats, lastSummary) }

        if (provider == AiProvider.LOCAL) {
            val text = localAnswer()
            db.chat().insert(ChatMessage(role = "assistant", text = text, provider = "LOCAL"))
            return AiResult(text, AiProvider.LOCAL)
        }

        val history = db.chat().recent(9).reversed().dropLast(1)
            .map { AiMessage(it.role, it.text.take(1500)) }
            .dropWhile { it.role != "user" }
        val prompt = "Контекст пользователя:\n" + buildContext(question) + "\n\nСообщение пользователя: " + question
        val (reply, reason) = ai.complete(ContextBuilder.SYSTEM_PROMPT, history + AiMessage("user", prompt))
        return if (reply != null) {
            val (clean, mems) = ContextBuilder.extractMemorySuggestions(reply.text)
            db.chat().insert(ChatMessage(role = "assistant", text = clean, provider = provider.name))
            AiResult(clean, provider, memorySuggestions = mems)
        } else {
            val notice = "ИИ недоступен: $reason. Ответил локальный алгоритм."
            val text = localAnswer()
            db.chat().insert(ChatMessage(role = "assistant", text = text, provider = "LOCAL", notice = notice))
            AiResult(text, AiProvider.LOCAL, notice)
        }
    }

    suspend fun clearChat() = db.chat().clear()

    // ---------- сводки ----------
    suspend fun generateSummary(period: String, start: LocalDate): Summary {
        val end = if (period == "WEEK") start.plusDays(6) else start.plusMonths(1).minusDays(1)
        val from = start.toString(); val to = end.toString()
        val checkIns = db.checkIns().since(from).filter { it.date <= to }
        val tasks = db.tasks().since(from).filter { (it.date ?: "") <= to }
        val journal = db.journal().since(from).filter { it.date <= to }
        val recovery = db.recovery().since(from).filter { it.date <= to }
        val title = if (period == "WEEK") "Неделя ${Days.short(from)}–${Days.short(to)}" else "Месяц с ${Days.short(from)}"
        val text = LocalEngine.summary(title, checkIns, tasks, journal.size, recovery, settings.current().recoveryEnabled)
        val existing = db.summaries().find(period, from)
        val summary = Summary(id = existing?.id ?: 0, period = period, periodStart = from, text = text)
        db.summaries().upsert(summary)
        return summary
    }

    // ---------- голосовой / быстрый ввод ----------
    suspend fun applyParsed(p: ParsedInput, acceptedTasks: List<String>, saveJournal: Boolean) {
        val today = Days.today()
        if (p.hasMetrics) {
            val c = db.checkIns().get(today) ?: CheckIn(date = today)
            db.checkIns().upsert(c.copy(
                sleepHours = p.sleepHours ?: c.sleepHours,
                sleepQuality = p.sleepQuality ?: c.sleepQuality,
                mood = p.mood ?: c.mood,
                energy = p.energy ?: c.energy,
                stress = p.stress ?: c.stress,
                focus = p.focus ?: c.focus,
                updatedAt = System.currentTimeMillis(),
            ))
            if (p.craving != null && settings.current().recoveryEnabled) {
                val r = db.recovery().since(today).firstOrNull { it.date == today } ?: RecoveryLog(date = today)
                db.recovery().upsert(r.copy(craving = p.craving))
            }
        }
        acceptedTasks.forEach { db.tasks().insert(TaskItem(title = it, date = today)) }
        if (saveJournal && p.raw.isNotBlank()) db.journal().insert(JournalEntry(date = today, text = p.raw, mood = p.mood, source = "VOICE"))
        WidgetUpdater.updateAll(context)
    }

    // ---------- удаление ----------
    suspend fun wipeEverything() {
        kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { db.clearAllTables() }
        photos.deleteAll()
        settings.clearAll()
        com.lifeos.personal.security.KeyManager.clearSecrets(context)
        WidgetUpdater.updateAll(context)
    }
}
