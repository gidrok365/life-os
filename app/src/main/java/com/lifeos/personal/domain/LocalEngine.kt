package com.lifeos.personal.domain

import com.lifeos.personal.data.db.CheckIn
import com.lifeos.personal.data.db.RecoveryLog
import com.lifeos.personal.data.db.TaskItem
import java.time.LocalDate
import java.time.format.TextStyle
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sqrt

enum class DayMode(val title: String, val factor: Double, val hint: String) {
    PEAK("Пиковый режим", 1.0, "Ресурс высокий — ставьте сложное на утро"),
    NORMAL("Обычный режим", 0.85, "Ровный день: главные задачи до обеда, перерывы по расписанию"),
    GENTLE("Бережный режим", 0.6, "Ресурс снижен — меньше задач, больше пауз и сна"),
}

data class DayContext(
    val checkIn: CheckIn?,
    val health: Map<String, Double> = emptyMap(),
    val recovery: RecoveryLog? = null,
    val recoveryEnabled: Boolean = false,
    val tasksToday: List<TaskItem> = emptyList(),
    val daysSinceJournal: Int? = null,
    val nowMin: Int = 12 * 60,
)

/**
 * Локальный алгоритм LIFE OS: работает полностью офлайн, без внешних API.
 * Использует только правила и простую статистику — никаких выдуманных данных.
 */
object LocalEngine {

    /** Индекс готовности 0..100 или null, если данных нет вообще. */
    fun readiness(c: CheckIn?, health: Map<String, Double> = emptyMap()): Int? {
        val parts = mutableListOf<Pair<Double, Double>>() // value 0..1 to weight
        val sleepH = c?.sleepHours?.toDouble() ?: health["SLEEP_HOURS"]
        sleepH?.let { parts += ((it - 4.0) / 4.0).coerceIn(0.0, 1.0) to 25.0 }
        c?.sleepQuality?.let { parts += ((it - 1) / 9.0).coerceIn(0.0, 1.0) to 15.0 }
        c?.energy?.let { parts += ((it - 1) / 9.0).coerceIn(0.0, 1.0) to 25.0 }
        c?.mood?.let { parts += ((it - 1) / 9.0).coerceIn(0.0, 1.0) to 15.0 }
        c?.stress?.let { parts += ((10 - it) / 9.0).coerceIn(0.0, 1.0) to 20.0 }
        if (parts.isEmpty()) return null
        val score = parts.sumOf { it.first * it.second } / parts.sumOf { it.second } * 100
        return score.roundToInt().coerceIn(0, 100)
    }

    fun mode(score: Int?): DayMode = when {
        score == null -> DayMode.NORMAL
        score >= 75 -> DayMode.PEAK
        score >= 50 -> DayMode.NORMAL
        else -> DayMode.GENTLE
    }

    fun readinessLabel(score: Int?): String = when {
        score == null -> "Нет данных — пройдите утренний опрос"
        score >= 75 -> "Высокая готовность"
        score >= 50 -> "Средняя готовность"
        else -> "Низкая готовность"
    }

    fun recommendations(ctx: DayContext): List<String> {
        val out = mutableListOf<String>()
        val c = ctx.checkIn
        val sleep = c?.sleepHours?.toDouble() ?: ctx.health["SLEEP_HOURS"]
        val score = readiness(c, ctx.health)
        val open = ctx.tasksToday.filter { !it.done }
        val load = open.sumOf { it.estimateMin }

        if (c == null || !c.morningDone) out += "Начните с утреннего опроса — без него план строится по средним значениям."
        if (sleep != null && sleep < 6.0) out += "Сон меньше 6 часов: сложные задачи — в первые 3 часа после подъёма, вечером — ранний отбой, без кофеина после 14:00."
        if ((c?.stress ?: 0) >= 7) out += "Стресс высокий: 5 минут медленного дыхания (вдох 4 с, выдох 6 с) перед первой задачей и короткая прогулка после обеда."
        if ((c?.energy ?: 10) <= 4) out += "Энергия низкая: начните с одной лёгкой задачи на 15 минут, чтобы запустить день."
        if (score != null && score < 50 && open.size > 3) out += "Бережный режим: оставьте 3 главные задачи, остальное перенесите на завтра."
        if (load > 6 * 60) out += "На сегодня запланировано ${load / 60} ч работы — это больше реальной ёмкости дня. Перенесите часть задач."
        if (open.none { it.priority == 3 } && open.isNotEmpty()) out += "Отметьте одну задачу как главную (высокий приоритет) — план поставит её на пик энергии."
        if (ctx.recoveryEnabled && (ctx.recovery?.craving ?: 0) >= 6) out += "Тяга высокая: заранее решите, что сделаете в момент пика (вода, прогулка, звонок близкому). Пик обычно проходит за 15–30 минут."
        if ((ctx.daysSinceJournal ?: 0) >= 3) out += "Вы не писали в дневник ${ctx.daysSinceJournal} дн. Две строки вечером помогают замечать закономерности."
        val steps = ctx.health["STEPS"]
        if (steps != null && steps < 4000 && ctx.nowMin > 15 * 60) out += "Сегодня ${steps.toInt()} шагов — 20 минут ходьбы до вечера заметно улучшат сон."
        if (out.isEmpty()) out += "Показатели ровные. Держите ритм: главная задача до обеда, перерыв каждые 90 минут."
        return out.take(5)
    }

    fun pearson(xs: List<Double>, ys: List<Double>): Double? {
        if (xs.size != ys.size || xs.size < 5) return null
        val mx = xs.average(); val my = ys.average()
        var num = 0.0; var dx = 0.0; var dy = 0.0
        for (i in xs.indices) {
            val a = xs[i] - mx; val b = ys[i] - my
            num += a * b; dx += a * a; dy += b * b
        }
        if (dx == 0.0 || dy == 0.0) return null
        return num / sqrt(dx * dy)
    }

    /** Закономерности по реальной истории. Нужна минимум неделя данных. */
    fun patterns(history: List<CheckIn>, tasks: List<TaskItem>): List<String> {
        val out = mutableListOf<String>()
        val withSleepMood = history.filter { it.sleepHours != null && it.mood != null }
        if (withSleepMood.size >= 7) {
            val r = pearson(withSleepMood.map { it.sleepHours!!.toDouble() }, withSleepMood.map { it.mood!!.toDouble() })
            if (r != null && abs(r) >= 0.3) {
                out += if (r > 0) "Сон и настроение связаны (r=%.2f): в дни с бо́льшим сном настроение выше.".format(r)
                else "Необычно: больше сна — ниже настроение (r=%.2f). Возможно, долгий сон бывает после тяжёлых дней.".format(r)
            }
            val short = withSleepMood.filter { it.sleepHours!! < 6.5f }.mapNotNull { it.mood }
            val long = withSleepMood.filter { it.sleepHours!! >= 6.5f }.mapNotNull { it.mood }
            if (short.size >= 2 && long.size >= 2) {
                out += "Среднее настроение: %.1f при сне < 6.5 ч и %.1f при сне ≥ 6.5 ч.".format(short.average(), long.average())
            }
        }
        val withStressEnergy = history.filter { it.stress != null && it.energy != null }
        if (withStressEnergy.size >= 7) {
            val r = pearson(withStressEnergy.map { it.stress!!.toDouble() }, withStressEnergy.map { it.energy!!.toDouble() })
            if (r != null && r <= -0.3) out += "Высокий стресс у вас забирает энергию (r=%.2f).".format(r)
        }
        val byDow = history.filter { it.mood != null }.groupBy { runCatching { LocalDate.parse(it.date).dayOfWeek }.getOrNull() }
            .filterKeys { it != null }
        if (byDow.size >= 5 && history.size >= 14) {
            val best = byDow.maxByOrNull { e -> e.value.mapNotNull { it.mood }.average() }
            val worst = byDow.minByOrNull { e -> e.value.mapNotNull { it.mood }.average() }
            if (best != null && worst != null && best.key != worst.key) {
                out += "Лучший день недели по настроению — ${best.key!!.getDisplayName(TextStyle.FULL, Days.RU)}, сложнее всего — ${worst.key!!.getDisplayName(TextStyle.FULL, Days.RU)}."
            }
        }
        val dated = tasks.filter { it.date != null }
        if (dated.size >= 10) {
            val rate = dated.count { it.done } * 100 / dated.size
            out += "Выполняется $rate% запланированных задач."
            val heavyDone = dated.filter { it.energy == 3 }
            if (heavyDone.size >= 4) {
                val hr = heavyDone.count { it.done } * 100 / heavyDone.size
                if (hr + 15 < rate) out += "Тяжёлые задачи выполняются реже ($hr%) — их стоит дробить на шаги по 30–45 минут."
            }
        }
        return out
    }

    fun summary(
        title: String,
        checkIns: List<CheckIn>,
        tasks: List<TaskItem>,
        journalCount: Int,
        recovery: List<RecoveryLog>,
        recoveryEnabled: Boolean,
    ): String {
        val sb = StringBuilder(title).append('\n')
        fun avg(f: (CheckIn) -> Number?): String {
            val v = checkIns.mapNotNull { f(it)?.toDouble() }
            return if (v.isEmpty()) "—" else "%.1f".format(v.average())
        }
        sb.append("Опросов: ${checkIns.count { it.morningDone }} утренних, ${checkIns.count { it.eveningDone }} вечерних.\n")
        sb.append("Средние: сон ${avg { it.sleepHours }} ч, настроение ${avg { it.mood }}, энергия ${avg { it.energy }}, стресс ${avg { it.stress }}, оценка дня ${avg { it.dayRating }}.\n")
        val planned = tasks.filter { it.date != null }
        if (planned.isNotEmpty()) sb.append("Задачи: выполнено ${planned.count { it.done }} из ${planned.size}.\n")
        sb.append("Записей в дневнике: $journalCount.\n")
        if (recoveryEnabled && recovery.isNotEmpty()) {
            val cr = recovery.mapNotNull { it.craving }
            sb.append("Восстановление: срывов ${recovery.count { it.lapse }}, средняя тяга ${if (cr.isEmpty()) "—" else "%.1f".format(cr.average())}.\n")
        }
        val wins = checkIns.map { it.wins }.filter { it.isNotBlank() }.take(3)
        if (wins.isNotEmpty()) sb.append("Победы: ").append(wins.joinToString("; ")).append('\n')
        val lessons = checkIns.map { it.lessons }.filter { it.isNotBlank() }.take(3)
        if (lessons.isNotEmpty()) sb.append("Уроки: ").append(lessons.joinToString("; ")).append('\n')
        return sb.toString().trim()
    }

    /** Ответ ассистента без ИИ: распознаёт намерение по ключевым словам. */
    fun chatReply(question: String, ctx: DayContext, patterns: List<String>, lastSummary: String?): String {
        val q = question.lowercase()
        val score = readiness(ctx.checkIn, ctx.health)
        Safety.checkText(question)?.let { return it.title + ". " + it.message }
        return when {
            listOf("план", "задач", "что делать", "сегодня").any { q.contains(it) } -> {
                val open = ctx.tasksToday.filter { !it.done }.sortedByDescending { it.priority }
                if (open.isEmpty()) "На сегодня задач нет. Добавьте 1–3 главные задачи во вкладке «План» — я расставлю их по времени с учётом вашего состояния."
                else "Режим дня: ${mode(score).title}. ${mode(score).hint}.\nГлавное сейчас:\n" +
                    open.take(3).joinToString("\n") { "• ${it.title} (~${it.estimateMin} мин)" } +
                    if (open.size > 3) "\nЕщё ${open.size - 3} задач(и) — при нехватке времени перенесите их." else ""
            }
            listOf("как я", "состояни", "самочувств", "готовност").any { q.contains(it) } ->
                if (score == null) "Сегодняшних данных пока нет. Пройдите утренний опрос — это займёт минуту."
                else "Индекс готовности: $score/100 — ${readinessLabel(score).lowercase()}. ${mode(score).hint}."
            listOf("недел", "итог", "сводк", "месяц").any { q.contains(it) } ->
                lastSummary ?: "Сводок пока нет — они появляются после недели использования (раздел «Аналитика»)."
            listOf("закономер", "паттерн", "анализ").any { q.contains(it) } ->
                if (patterns.isEmpty()) "Для закономерностей нужно хотя бы 7 дней опросов. Продолжайте отмечаться утром и вечером."
                else patterns.joinToString("\n") { "• $it" }
            listOf("совет", "рекоменд", "что улучш", "помоги").any { q.contains(it) } ->
                recommendations(ctx).joinToString("\n") { "• $it" }
            else -> "Это локальный режим без ИИ: я отвечаю по вашим данным на устройстве. Спросите: «план на сегодня», «как я», «закономерности», «итоги недели», «совет». Чтобы сохранить факт о себе, начните сообщение со слова «запомни»."
        }
    }
}
