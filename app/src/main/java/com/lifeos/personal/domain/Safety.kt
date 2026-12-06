package com.lifeos.personal.domain

enum class SafetyLevel { MEDICAL, CRISIS }

data class SafetyAlert(val level: SafetyLevel, val title: String, val message: String)

data class Symptom(val code: String, val title: String, val danger: Boolean)

/**
 * Приложение не является медицинским инструментом. Эти правила нужны только для одного:
 * при признаках опасного состояния медицинская помощь ставится выше планирования.
 */
object Safety {
    val SYMPTOMS = listOf(
        Symptom("TREMOR_MILD", "Лёгкая дрожь рук", false),
        Symptom("SWEATING", "Потливость", false),
        Symptom("ANXIETY", "Тревога, раздражительность", false),
        Symptom("INSOMNIA", "Бессонница", false),
        Symptom("NAUSEA", "Тошнота", false),
        Symptom("HEADACHE", "Головная боль", false),
        Symptom("SEVERE_TREMOR", "Сильная дрожь всего тела", true),
        Symptom("SEIZURE", "Судороги", true),
        Symptom("HALLUCINATIONS", "Галлюцинации (вижу/слышу то, чего нет)", true),
        Symptom("CONFUSION", "Спутанность сознания, дезориентация", true),
        Symptom("HIGH_FEVER", "Высокая температура", true),
        Symptom("CHEST_PAIN", "Боль в груди, сильное сердцебиение", true),
        Symptom("VOMITING", "Многократная рвота", true),
        Symptom("SELF_HARM", "Мысли о самоповреждении", true),
    )

    const val EMERGENCY = "112"
    const val CRISIS_PL = "116123"

    val medicalAlert = SafetyAlert(
        SafetyLevel.MEDICAL,
        "Сначала — медицинская помощь",
        "Отмеченные признаки могут быть опасны, в том числе при отмене алкоголя. " +
            "Позвоните 112 или обратитесь в скорую помощь и не оставайтесь в одиночестве. " +
            "Планы и задачи сейчас не важны — LIFE OS не заменяет врача.",
    )

    val crisisAlert = SafetyAlert(
        SafetyLevel.CRISIS,
        "Вы не обязаны справляться в одиночку",
        "Если есть мысли причинить себе вред — свяжитесь с кем-то прямо сейчас. " +
            "При непосредственной опасности: 112. В Польше: 116 123 — кризисная линия для взрослых. " +
            "Можно также написать или позвонить близкому человеку.",
    )

    private val crisisWords = listOf(
        "покончить с собой", "суицид", "не хочу жить", "убить себя", "самоповрежд",
        "порезать себя", "лучше бы меня не было", "свести сч", "хочу умереть",
    )
    private val medicalWords = listOf(
        "судорог", "галлюцин", "белая горячка", "боль в груди", "не могу дышать",
        "потерял сознание", "потеряла сознание", "спутанност", "теряю сознание",
    )

    fun checkText(text: String): SafetyAlert? {
        val t = text.lowercase()
        if (crisisWords.any { t.contains(it) }) return crisisAlert
        if (medicalWords.any { t.contains(it) }) return medicalAlert
        return null
    }

    fun checkSymptoms(codes: Collection<String>): SafetyAlert? {
        if ("SELF_HARM" in codes) return crisisAlert
        val danger = SYMPTOMS.filter { it.danger }.map { it.code }.toSet()
        return if (codes.any { it in danger }) medicalAlert else null
    }
}
