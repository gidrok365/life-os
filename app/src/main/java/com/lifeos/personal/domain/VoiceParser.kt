package com.lifeos.personal.domain

data class ParsedInput(
    val raw: String,
    val sleepHours: Float? = null,
    val sleepQuality: Int? = null,
    val mood: Int? = null,
    val energy: Int? = null,
    val stress: Int? = null,
    val focus: Int? = null,
    val craving: Int? = null,
    val tasks: List<String> = emptyList(),
) {
    val hasMetrics: Boolean
        get() = listOf(sleepHours, sleepQuality, mood, energy, stress, focus, craving).any { it != null }
}

/** Локальный разбор фразы на русском: показатели самочувствия и задачи. Без сети. */
object VoiceParser {
    private val words = mapOf(
        "ноль" to 0, "один" to 1, "одна" to 1, "одну" to 1, "одного" to 1, "два" to 2, "две" to 2, "двух" to 2,
        "три" to 3, "трёх" to 3, "трех" to 3, "четыре" to 4, "четырёх" to 4, "четырех" to 4,
        "пять" to 5, "пяти" to 5, "шесть" to 6, "шести" to 6, "семь" to 7, "семи" to 7,
        "восемь" to 8, "восьми" to 8, "девять" to 9, "девяти" to 9, "десять" to 10, "десяти" to 10,
    )
    private val num = "(\\d+(?:[.,]\\d+)?|полтора|" + words.keys.joinToString("|") + ")"

    private fun toNumber(s: String?): Float? {
        if (s == null) return null
        if (s == "полтора") return 1.5f
        words[s]?.let { return it.toFloat() }
        return s.replace(',', '.').toFloatOrNull()
    }

    private fun metric(text: String, names: String): Int? {
        val re = Regex("(?:$names)\\s*(?:на|—|-|:|около|примерно)?\\s*$num(?:\\s*(?:из|/)\\s*$num)?")
        val m = re.find(text) ?: return null
        val v = toNumber(m.groupValues[1]) ?: return null
        val den = toNumber(m.groupValues.getOrNull(2)?.takeIf { it.isNotEmpty() })
        val scaled = if (den != null && den > 0 && den != 10f) v / den * 10f else v
        return Math.round(scaled).coerceIn(0, 10)
    }

    private val taskTrigger = Regex(
        "(?:нужно|надо|необходимо|не забыть|не забудь|планирую|запланировать|задачи?:?|сделать:)\\s+",
    )

    fun parse(input: String): ParsedInput {
        val text = input.lowercase().replace('ё', 'е').trim()
        val mood = metric(text, "настроени[еяю]")
        val energy = metric(text, "энерги[яию]|бодрость")
        val stress = metric(text, "стресс|напряжени[ея]|тревог[аи]")
        val focus = metric(text, "фокус|концентраци[яию]")
        val craving = metric(text, "тяга|желание выпить")

        var sleepHours: Float? = null
        Regex("спал[аи]?\\s*(?:около|примерно|всего|только|часов|часа)?\\s*$num\\s*час").find(text)?.let {
            sleepHours = toNumber(it.groupValues[1])
        }
        val sleepQuality = when {
            Regex("не выспал|плохо спал|бессонниц|почти не спал|мало спал|ужасно спал").containsMatchIn(text) -> 3
            Regex("отлично спал|прекрасно спал|отлично выспал").containsMatchIn(text) -> 9
            Regex("хорошо спал|выспал").containsMatchIn(text) -> 8
            Regex("нормально спал|неплохо спал").containsMatchIn(text) -> 6
            else -> null
        }

        return ParsedInput(
            raw = input.trim(),
            sleepHours = sleepHours?.coerceIn(0f, 16f),
            sleepQuality = sleepQuality,
            mood = mood, energy = energy, stress = stress, focus = focus, craving = craving,
            tasks = extractTasks(input),
        )
    }

    private fun isVerbStart(s: String): Boolean {
        val first = s.trim().split(Regex("\\s+")).firstOrNull()?.lowercase() ?: return false
        return first.endsWith("ть") || first.endsWith("ти") || first.endsWith("чь") ||
            first.endsWith("ться") || first.endsWith("тись")
    }

    fun extractTasks(input: String): List<String> {
        val lower = input.lowercase()
        val matches = taskTrigger.findAll(lower).toList()
        if (matches.isEmpty()) return emptyList()
        val result = mutableListOf<String>()
        matches.forEachIndexed { i, m ->
            val start = m.range.last + 1
            val nextTrigger = matches.getOrNull(i + 1)?.range?.first ?: input.length
            val sentenceEnd = Regex("[.!?\\n]").find(input, start)?.range?.first ?: input.length
            val end = minOf(nextTrigger, sentenceEnd)
            if (start >= end) return@forEachIndexed
            val chunk = input.substring(start, end)
            val pieces = chunk.split(Regex(",\\s*|;\\s*|\\s+и\\s+|\\s+а также\\s+|\\s+потом\\s+"))
                .map { it.trim().trimEnd(',', '.', ';') }
                .map { it.replace(Regex("^(?:(?:потом|затем|а также|также|ещё|еще|и|а)\\s+)+", RegexOption.IGNORE_CASE), "") }
                .filter { it.length >= 3 }
            val merged = mutableListOf<String>()
            pieces.forEach { p ->
                if (merged.isNotEmpty() && !isVerbStart(p)) merged[merged.lastIndex] = merged.last() + " и " + p
                else merged.add(p)
            }
            merged.forEach { t -> result.add(t.replaceFirstChar { it.uppercase() }) }
        }
        return result.distinct()
    }
}
