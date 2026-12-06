package com.lifeos.personal.domain

import com.lifeos.personal.data.db.CheckIn
import com.lifeos.personal.data.db.Goal
import com.lifeos.personal.data.db.HealthMetric
import com.lifeos.personal.data.db.JournalEntry
import com.lifeos.personal.data.db.MemoryItem
import com.lifeos.personal.data.db.Recommendation
import com.lifeos.personal.data.db.RecoveryLog
import com.lifeos.personal.data.db.Summary
import com.lifeos.personal.data.db.TaskItem
import com.lifeos.personal.data.prefs.DataCategory

data class ContextData(
    val userName: String = "",
    val checkIns: List<CheckIn> = emptyList(),
    val tasksToday: List<TaskItem> = emptyList(),
    val goals: List<Goal> = emptyList(),
    val memories: List<MemoryItem> = emptyList(),
    val summaries: List<Summary> = emptyList(),
    val recommendations: List<Recommendation> = emptyList(),
    val journal: List<JournalEntry> = emptyList(),
    val health: List<HealthMetric> = emptyList(),
    val recovery: List<RecoveryLog> = emptyList(),
    val recoveryLabel: String = "",
    val patterns: List<String> = emptyList(),
)

/**
 * Собирает компактный релевантный контекст для ИИ. Никогда не отправляет всю базу:
 * только последние записи, сводки и воспоминания, подходящие к вопросу,
 * и только из разрешённых пользователем категорий.
 */
object ContextBuilder {
    const val MAX_CHARS = 7000

    private fun stems(text: String): Set<String> =
        text.lowercase().split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length >= 4 }.map { it.take(5) }.toSet()

    fun relevantMemories(memories: List<MemoryItem>, question: String, limit: Int = 12): List<MemoryItem> {
        val q = stems(question)
        return memories.map { m ->
            val overlap = stems(m.content).count { it in q }
            val pin = if (m.pinned) 5 else 0
            val pref = if (m.category == "PREFERENCE") 1 else 0
            m to (overlap * 3 + pin + pref)
        }.sortedWith(compareByDescending<Pair<MemoryItem, Int>> { it.second }.thenByDescending { it.first.updatedAt })
            .take(limit).map { it.first }
    }

    fun build(data: ContextData, allowed: Set<DataCategory>, question: String, today: String): String {
        val sb = StringBuilder()
        sb.append("Сегодня: ").append(Days.pretty(today)).append('\n')
        if (data.userName.isNotBlank()) sb.append("Пользователь: ").append(data.userName).append('\n')

        if (DataCategory.CHECKINS in allowed && data.checkIns.isNotEmpty()) {
            sb.append("\n## Опросы за последние дни (сон ч / качество сна / энергия / настроение / стресс, шкала 1-10)\n")
            data.checkIns.takeLast(7).forEach { c ->
                sb.append("${c.date}: сон ${c.sleepHours ?: "—"}/${c.sleepQuality ?: "—"}, энергия ${c.energy ?: "—"}, настроение ${c.mood ?: "—"}, стресс ${c.stress ?: "—"}")
                if (c.dayRating != null) sb.append(", оценка дня ${c.dayRating}")
                if (c.morningIntention.isNotBlank()) sb.append(", намерение: ${c.morningIntention.take(80)}")
                sb.append('\n')
            }
            LocalEngine.readiness(data.checkIns.lastOrNull { it.date == today })?.let {
                sb.append("Индекс готовности сегодня: $it/100\n")
            }
        }
        if (DataCategory.TASKS_GOALS in allowed) {
            if (data.tasksToday.isNotEmpty()) {
                sb.append("\n## Задачи на сегодня\n")
                data.tasksToday.forEach { t ->
                    sb.append("- [${if (t.done) "x" else " "}] ${t.title} (приоритет ${t.priority}, ~${t.estimateMin} мин${t.startMin?.let { ", в ${Days.hm(it)}" } ?: ""})\n")
                }
            }
            val goals = data.goals.filter { !it.archived }
            if (goals.isNotEmpty()) {
                sb.append("\n## Цели\n")
                goals.take(8).forEach { sb.append("- ${it.title} [${it.horizon}] прогресс ${it.progress}%\n") }
            }
        }
        if (DataCategory.SUMMARIES in allowed) {
            if (data.summaries.isNotEmpty()) {
                sb.append("\n## Сводки\n")
                data.summaries.take(3).forEach { sb.append(it.text.take(600)).append('\n') }
            }
            if (data.patterns.isNotEmpty()) {
                sb.append("\n## Выявленные закономерности\n")
                data.patterns.forEach { sb.append("- ").append(it).append('\n') }
            }
            val rated = data.recommendations.filter { it.reaction != null }.take(6)
            if (rated.isNotEmpty()) {
                sb.append("\n## Реакция на прошлые рекомендации\n")
                rated.forEach {
                    val r = when (it.reaction) { "HELPFUL" -> "полезно"; "DONE" -> "выполнил"; else -> "не подошло" }
                    sb.append("- ${it.text.take(120)} → $r\n")
                }
            }
        }
        if (DataCategory.MEMORY in allowed) {
            val includeSensitive = DataCategory.JOURNAL in allowed
            val mems = relevantMemories(data.memories.filter { includeSensitive || !it.sensitive }, question)
            if (mems.isNotEmpty()) {
                sb.append("\n## Память о пользователе\n")
                mems.forEach { sb.append("- ").append(it.content.take(200)).append('\n') }
            }
        }
        if (DataCategory.HEALTH in allowed && data.health.isNotEmpty()) {
            sb.append("\n## Данные здоровья (реальные, из Health Connect или ручного ввода)\n")
            data.health.groupBy { it.date }.toSortedMap().entries.toList().takeLast(5).forEach { (d, list) ->
                sb.append(d).append(": ").append(list.joinToString(", ") { "${it.type}=${"%.1f".format(it.value)}" }).append('\n')
            }
        }
        if (DataCategory.RECOVERY in allowed && data.recovery.isNotEmpty()) {
            sb.append("\n## Восстановление (${data.recoveryLabel})\n")
            data.recovery.takeLast(7).forEach {
                sb.append("${it.date}: тяга ${it.craving ?: "—"}, срыв ${if (it.lapse) "да" else "нет"}")
                if (it.triggers.isNotBlank()) sb.append(", триггеры: ${it.triggers.take(80)}")
                sb.append('\n')
            }
        }
        if (DataCategory.JOURNAL in allowed && data.journal.isNotEmpty()) {
            sb.append("\n## Последние записи дневника\n")
            data.journal.take(5).forEach { sb.append("${it.date}: ${it.text.take(300)}\n") }
        }
        val s = sb.toString()
        return if (s.length > MAX_CHARS) s.take(MAX_CHARS) + "\n…(контекст сокращён)" else s
    }

    val SYSTEM_PROMPT = """
Ты — личный ассистент приложения LIFE OS. Отвечай по-русски, коротко и конкретно, без мотивационных клише.
Опирайся только на данные из контекста; если данных нет — так и скажи, ничего не выдумывай.
Ты не врач и не ставишь диагнозы. Если в данных есть признаки опасных симптомов, мыслей о самоповреждении
или тяжёлой абстиненции (судороги, галлюцинации, спутанность сознания, боль в груди) — первым делом
посоветуй немедленно обратиться за медицинской помощью (112), и только потом всё остальное.
Рекомендации давай списком из 2–5 пунктов, каждый — одно действие на сегодня.
Если ты узнал из сообщения пользователя устойчивый факт о нём (предпочтение, цель, важное обстоятельство),
добавь в самом конце отдельную строку в формате: [[ЗАПОМНИТЬ: короткий факт]]. Не более двух таких строк.
""".trimIndent()

    private val memoryTag = Regex("\\[\\[ЗАПОМНИТЬ:\\s*(.+?)]]")

    fun extractMemorySuggestions(reply: String): Pair<String, List<String>> {
        val found = memoryTag.findAll(reply).map { it.groupValues[1].trim() }.filter { it.isNotEmpty() }.toList()
        val clean = reply.replace(memoryTag, "").trim()
        return clean to found.take(2)
    }

    fun splitRecommendations(text: String): List<String> =
        text.lines().map { it.trim() }
            .filter { it.startsWith("-") || it.startsWith("•") || it.startsWith("*") || Regex("^\\d+[.)]").containsMatchIn(it) }
            .map { it.replace(Regex("^(?:[-•*]|\\d+[.)])\\s*"), "").replace("**", "").trim() }
            .filter { it.length > 3 }
            .take(5)
}
