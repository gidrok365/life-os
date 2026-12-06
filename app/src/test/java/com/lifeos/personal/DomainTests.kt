package com.lifeos.personal

import com.lifeos.personal.ai.AiMessage
import com.lifeos.personal.ai.AiProtocol
import com.lifeos.personal.data.backup.BackupCrypto
import com.lifeos.personal.data.db.CheckIn
import com.lifeos.personal.data.db.MemoryItem
import com.lifeos.personal.data.db.TaskItem
import com.lifeos.personal.data.prefs.DataCategory
import com.lifeos.personal.domain.BlockKind
import com.lifeos.personal.domain.ContextBuilder
import com.lifeos.personal.domain.ContextData
import com.lifeos.personal.domain.DayContext
import com.lifeos.personal.domain.DayMode
import com.lifeos.personal.domain.LocalEngine
import com.lifeos.personal.domain.PlanBuilder
import com.lifeos.personal.domain.Safety
import com.lifeos.personal.domain.SafetyLevel
import com.lifeos.personal.domain.VoiceParser
import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.time.LocalDate

class VoiceParserTest {
    @Test
    fun specExamplePhrase() {
        val p = VoiceParser.parse("Сегодня плохо спал, настроение четыре из десяти, нужно отправить коммерческое предложение и позвонить клиенту")
        assertEquals(3, p.sleepQuality)
        assertEquals(4, p.mood)
        assertEquals(listOf("Отправить коммерческое предложение", "Позвонить клиенту"), p.tasks)
    }

    @Test
    fun digitsAndScales() {
        val p = VoiceParser.parse("спал 6 часов, энергия 7, стресс 8 из 10, настроение 3 из 5")
        assertEquals(6f, p.sleepHours!!, 0.01f)
        assertEquals(7, p.energy)
        assertEquals(8, p.stress)
        assertEquals(6, p.mood) // 3 из 5 → 6 из 10
    }

    @Test
    fun nonVerbFragmentsAreMergedIntoPreviousTask() {
        val tasks = VoiceParser.extractTasks("Надо подготовить отчёт и презентацию, потом позвонить маме")
        assertEquals(listOf("Подготовить отчёт и презентацию", "Позвонить маме"), tasks)
    }

    @Test
    fun noTriggerNoTasks() {
        assertTrue(VoiceParser.parse("Отличный день, всё хорошо").tasks.isEmpty())
        assertFalse(VoiceParser.parse("Отличный день").hasMetrics)
    }
}

class LocalEngineTest {
    @Test
    fun readinessIsNullWithoutData() {
        assertNull(LocalEngine.readiness(null))
        assertNull(LocalEngine.readiness(CheckIn(date = "2026-01-01")))
    }

    @Test
    fun readinessRangesAndModes() {
        val good = CheckIn(date = "d", sleepHours = 8f, sleepQuality = 9, energy = 9, mood = 9, stress = 2)
        val bad = CheckIn(date = "d", sleepHours = 4.5f, sleepQuality = 2, energy = 2, mood = 3, stress = 9)
        val g = LocalEngine.readiness(good)!!
        val b = LocalEngine.readiness(bad)!!
        assertTrue("good=$g", g >= 75)
        assertTrue("bad=$b", b < 50)
        assertEquals(DayMode.PEAK, LocalEngine.mode(g))
        assertEquals(DayMode.GENTLE, LocalEngine.mode(b))
    }

    @Test
    fun healthSleepUsedWhenSurveyMissing() {
        assertNotNull(LocalEngine.readiness(null, mapOf("SLEEP_HOURS" to 7.0)))
    }

    @Test
    fun pearsonPerfectCorrelation() {
        val r = LocalEngine.pearson(listOf(1.0, 2.0, 3.0, 4.0, 5.0), listOf(2.0, 4.0, 6.0, 8.0, 10.0))!!
        assertEquals(1.0, r, 1e-9)
    }

    @Test
    fun patternsDetectSleepMoodLink() {
        val start = LocalDate.of(2026, 1, 5)
        val history = (0 until 14).map { i ->
            val sleep = if (i % 2 == 0) 5f else 8f
            CheckIn(date = start.plusDays(i.toLong()).toString(), sleepHours = sleep, mood = if (sleep < 6) 4 else 8, stress = 5, energy = 5)
        }
        val p = LocalEngine.patterns(history, emptyList())
        assertTrue(p.joinToString(), p.any { it.contains("Сон и настроение") })
    }

    @Test
    fun recommendationsAskForSurveyFirst() {
        val recs = LocalEngine.recommendations(DayContext(checkIn = null))
        assertTrue(recs.first().contains("утреннего опроса"))
    }

    @Test
    fun localChatNeverPlansOverSafety() {
        val reply = LocalEngine.chatReply("не хочу жить, какой план на сегодня", DayContext(null), emptyList(), null)
        assertTrue(reply.contains("112") || reply.contains("116"))
    }
}

class PlanBuilderTest {
    private fun t(id: Long, est: Int, pr: Int = 2, en: Int = 2) = TaskItem(id = id, title = "T$id", estimateMin = est, priority = pr, energy = en, date = "d")

    @Test
    fun placesLunchBreaksAndRespectsCapacity() {
        val tasks = listOf(t(1, 60, 3, 3), t(2, 60), t(3, 60), t(4, 60), t(5, 60), t(6, 60), t(7, 60), t(8, 60), t(9, 60), t(10, 60))
        val plan = PlanBuilder.build(tasks, DayMode.NORMAL, 9 * 60, 19 * 60, 13 * 60, 8 * 60)
        assertEquals(1L, plan.blocks.first { it.kind == BlockKind.TASK }.taskId) // главная и тяжёлая — первой
        assertTrue(plan.blocks.any { it.kind == BlockKind.LUNCH })
        assertTrue(plan.blocks.any { it.kind == BlockKind.BREAK })
        assertTrue(plan.overflow.isNotEmpty())
        assertTrue(plan.plannedMin <= plan.capacityMin)
        // блоки не пересекаются и идут по порядку
        plan.blocks.zipWithNext().forEach { (a, b) -> assertTrue(a.end <= b.start) }
        assertTrue(plan.blocks.last().end <= 19 * 60)
    }

    @Test
    fun gentleModeHasLessCapacity() {
        val tasks = (1L..12L).map { t(it, 45) }
        val normal = PlanBuilder.build(tasks, DayMode.NORMAL, 9 * 60, 19 * 60, 13 * 60, 9 * 60)
        val gentle = PlanBuilder.build(tasks, DayMode.GENTLE, 9 * 60, 19 * 60, 13 * 60, 9 * 60)
        assertTrue(gentle.plannedMin < normal.plannedMin)
    }

    @Test
    fun startsFromNowAndSkipsDoneTasks() {
        val tasks = listOf(t(1, 30), t(2, 30).copy(done = true))
        val plan = PlanBuilder.build(tasks, DayMode.NORMAL, 9 * 60, 19 * 60, 13 * 60, 15 * 60 + 2)
        val first = plan.blocks.first()
        assertEquals(15 * 60 + 5, first.start)
        assertEquals(1, plan.blocks.count { it.kind == BlockKind.TASK })
    }
}

class SafetyTest {
    @Test
    fun dangerSymptomsTriggerMedicalAlert() {
        assertEquals(SafetyLevel.MEDICAL, Safety.checkSymptoms(listOf("SEIZURE"))!!.level)
        assertEquals(SafetyLevel.CRISIS, Safety.checkSymptoms(listOf("SELF_HARM"))!!.level)
        assertNull(Safety.checkSymptoms(listOf("HEADACHE", "INSOMNIA")))
    }

    @Test
    fun textDetection() {
        assertEquals(SafetyLevel.MEDICAL, Safety.checkText("со вчера сильные судороги")!!.level)
        assertEquals(SafetyLevel.CRISIS, Safety.checkText("Иногда думаю, что не хочу жить")!!.level)
        assertNull(Safety.checkText("Нужно отправить предложение клиенту"))
    }
}

class ContextBuilderTest {
    @Test
    fun respectsCategoriesAndNeverSendsDisallowedData() {
        val data = ContextData(
            checkIns = listOf(CheckIn(date = "2026-01-01", mood = 5)),
            journal = listOf(com.lifeos.personal.data.db.JournalEntry(date = "2026-01-01", text = "СЕКРЕТНАЯ ЗАПИСЬ")),
            memories = listOf(MemoryItem(content = "Любит работать утром"), MemoryItem(content = "ЛИЧНЫЙ ФАКТ", sensitive = true)),
        )
        val ctx = ContextBuilder.build(data, setOf(DataCategory.CHECKINS, DataCategory.MEMORY), "как работать утром", "2026-01-01")
        assertTrue(ctx.contains("настроение 5"))
        assertTrue(ctx.contains("Любит работать утром"))
        assertFalse(ctx.contains("СЕКРЕТНАЯ ЗАПИСЬ"))
        assertFalse(ctx.contains("ЛИЧНЫЙ ФАКТ"))
    }

    @Test
    fun contextIsBounded() {
        val many = (1..500).map { MemoryItem(id = it.toLong(), content = "факт номер $it ".repeat(20)) }
        val ctx = ContextBuilder.build(ContextData(memories = many), DataCategory.entries.toSet(), "факт", "2026-01-01")
        assertTrue(ctx.length <= ContextBuilder.MAX_CHARS + 50)
    }

    @Test
    fun relevantMemoriesPreferOverlapAndPinned() {
        val m = listOf(
            MemoryItem(id = 1, content = "Любит плавание", updatedAt = 1),
            MemoryItem(id = 2, content = "Работает над коммерческими предложениями", updatedAt = 1),
            MemoryItem(id = 3, content = "Важно: не звонить после 21:00", pinned = true, updatedAt = 1),
        )
        val r = ContextBuilder.relevantMemories(m, "как подготовить коммерческое предложение", 2)
        assertEquals(setOf(2L, 3L), r.map { it.id }.toSet())
    }

    @Test
    fun memorySuggestionsAreExtracted() {
        val (clean, mems) = ContextBuilder.extractMemorySuggestions("Совет.\n[[ЗАПОМНИТЬ: предпочитает утренние тренировки]]")
        assertEquals("Совет.", clean)
        assertEquals(listOf("предпочитает утренние тренировки"), mems)
    }

    @Test
    fun recommendationSplit() {
        val r = ContextBuilder.splitRecommendations("Вот:\n- Первое\n2. **Второе**\nтекст")
        assertEquals(listOf("Первое", "Второе"), r)
    }
}

class AiProtocolTest {
    private val msgs = listOf(AiMessage("user", "привет"), AiMessage("assistant", "ок"), AiMessage("user", "план?"))

    @Test
    fun anthropicRoundTrip() {
        val body = JSONObject(AiProtocol.anthropicBody("m", "sys", msgs))
        assertEquals("sys", body.getString("system"))
        assertEquals(3, body.getJSONArray("messages").length())
        val r = AiProtocol.parseAnthropic("""{"content":[{"type":"text","text":"Ответ"}],"usage":{"input_tokens":10,"output_tokens":5}}""")
        assertEquals("Ответ", r.text); assertEquals(15, r.inputTokens + r.outputTokens)
    }

    @Test
    fun openAiRoundTrip() {
        val body = JSONObject(AiProtocol.openAiBody("m", "sys", msgs))
        assertEquals("system", body.getJSONArray("messages").getJSONObject(0).getString("role"))
        val r = AiProtocol.parseOpenAi("""{"choices":[{"message":{"content":"Да"}}],"usage":{"prompt_tokens":3,"completion_tokens":1}}""")
        assertEquals("Да", r.text)
    }

    @Test
    fun geminiRoundTrip() {
        val body = JSONObject(AiProtocol.geminiBody("sys", msgs))
        assertEquals("model", body.getJSONArray("contents").getJSONObject(1).getString("role"))
        val r = AiProtocol.parseGemini("""{"candidates":[{"content":{"parts":[{"text":"Привет"}]}}],"usageMetadata":{"promptTokenCount":4,"candidatesTokenCount":2}}""")
        assertEquals("Привет", r.text)
    }

    @Test
    fun cleartextOnlyForLocalNetwork() {
        assertTrue(AiProtocol.isAllowedBaseUrl("http://192.168.1.10:11434/v1"))
        assertTrue(AiProtocol.isAllowedBaseUrl("http://localhost:1234/v1"))
        assertTrue(AiProtocol.isAllowedBaseUrl("https://my-proxy.example.com/v1"))
        assertFalse(AiProtocol.isAllowedBaseUrl("http://example.com/v1"))
        assertFalse(AiProtocol.isAllowedBaseUrl("http://172.40.0.1/v1"))
        assertFalse(AiProtocol.isAllowedBaseUrl("ftp://192.168.1.1"))
    }
}

class BackupCryptoTest {
    @Test
    fun roundTrip() {
        val data = "Дневник: тест ✓".repeat(1000).toByteArray()
        val enc = BackupCrypto.encrypt(data, "пароль-123")
        assertTrue(BackupCrypto.isBackup(enc))
        assertArrayEquals(data, BackupCrypto.decrypt(enc, "пароль-123"))
    }

    @Test
    fun wrongPasswordRejected() {
        val enc = BackupCrypto.encrypt("x".toByteArray(), "correct-pass")
        try {
            BackupCrypto.decrypt(enc, "wrong-pass")
            fail("должно было упасть")
        } catch (e: BackupCrypto.WrongPasswordException) {
        }
    }

    @Test
    fun ciphertextDoesNotContainPlaintext() {
        val enc = BackupCrypto.encrypt("SECRET_MARKER_12345".toByteArray(), "pass-pass")
        assertFalse(String(enc, Charsets.ISO_8859_1).contains("SECRET_MARKER"))
    }
}
