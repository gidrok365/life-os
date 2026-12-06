package com.lifeos.personal.domain

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale

object Days {
    val RU: Locale = Locale.forLanguageTag("ru-RU")
    fun today(): String = LocalDate.now().toString()
    fun tomorrow(): String = LocalDate.now().plusDays(1).toString()
    fun daysAgo(n: Long): String = LocalDate.now().minusDays(n).toString()
    fun parse(s: String): LocalDate = LocalDate.parse(s)
    fun nowMin(): Int = LocalTime.now().let { it.hour * 60 + it.minute }
    fun hm(min: Int): String = "%02d:%02d".format((min / 60).coerceIn(0, 23), min % 60)
    fun weekStart(d: LocalDate = LocalDate.now()): LocalDate = d.with(DayOfWeek.MONDAY)
    fun monthStart(d: LocalDate = LocalDate.now()): LocalDate = d.withDayOfMonth(1)

    private val longFmt = DateTimeFormatter.ofPattern("d MMMM", RU)
    fun pretty(date: String): String = runCatching {
        val d = parse(date)
        val dow = d.dayOfWeek.getDisplayName(TextStyle.FULL, RU)
        "${d.format(longFmt)}, $dow"
    }.getOrDefault(date)

    fun short(date: String): String = runCatching {
        val d = parse(date); "%02d.%02d".format(d.dayOfMonth, d.monthValue)
    }.getOrDefault(date)

    fun greeting(nowMin: Int = nowMin()): String = when (nowMin) {
        in 4 * 60 until 12 * 60 -> "Доброе утро"
        in 12 * 60 until 17 * 60 -> "Добрый день"
        in 17 * 60 until 23 * 60 -> "Добрый вечер"
        else -> "Доброй ночи"
    }
}
