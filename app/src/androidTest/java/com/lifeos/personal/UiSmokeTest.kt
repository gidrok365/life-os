package com.lifeos.personal

import android.graphics.Bitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.lifeos.personal.data.prefs.SettingsStore
import com.lifeos.personal.ui.MainActivity
import kotlinx.coroutines.runBlocking
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** Прокликивает основные экраны без сети и сохраняет скриншоты для проверки вёрстки. */
@RunWith(AndroidJUnit4::class)
class UiSmokeTest {
    @get:Rule
    val rule = createEmptyComposeRule()

    private val ctx get() = InstrumentationRegistry.getInstrumentation().targetContext

    private fun shot(name: String) {
        rule.waitForIdle()
        runCatching {
            val dir = File(ctx.getExternalFilesDir(null), "screens").apply { mkdirs() }
            val bmp = rule.onRoot().captureToImage().asAndroidBitmap()
            File(dir, "$name.png").outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
    }

    private fun has(text: String) = rule.onAllNodes(hasText(text, substring = true, ignoreCase = true)).fetchSemanticsNodes().isNotEmpty()

    private fun waitText(vararg texts: String, timeout: Long = 20_000) {
        try {
            rule.waitUntil(timeout) { texts.any { has(it) } }
        } catch (e: Throwable) {
            val tree = runCatching {
                rule.onAllNodes(isRoot()).fetchSemanticsNodes().joinToString("\n---\n") { root ->
                    fun walk(n: androidx.compose.ui.semantics.SemanticsNode, d: Int): String =
                        "  ".repeat(d) + n.config.toString().take(200) + "\n" + n.children.joinToString("") { walk(it, d + 1) }
                    walk(root, 0)
                }
            }.getOrElse { "tree unavailable: $it" }
            shot("zz_timeout_" + texts.first().take(12))
            throw AssertionError("Не дождались ${texts.toList()}. Дерево UI:\n" + tree.take(6000), e)
        }
    }

    private fun tap(text: String) {
        val node = rule.onAllNodesWithText(text, substring = true).onFirst()
        // Элемент может быть за краем экрана (например, под клавиатурой) — сначала прокручиваем к нему.
        runCatching { node.performScrollTo() }
        rule.waitForIdle()
        node.performClick()
        rule.waitForIdle()
    }

    @Test
    fun mainFlowWorksOffline() {
        // Скриншоты экрана разрешены только в тесте (в приложении по умолчанию запрещены).
        runBlocking { SettingsStore(ctx).update { it.copy(secureScreen = false) } }
        val scenario = ActivityScenario.launch(MainActivity::class.java)
        fun back() { scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }; rule.waitForIdle() }

        waitText("Начать", "Главное сегодня")
        if (has("Как к вам обращаться")) {
            shot("00_onboarding")
            rule.onNodeWithText("Как к вам обращаться").performTextInput("Кос")
            runCatching { rule.onNodeWithText("Как к вам обращаться").performImeAction() }
            tap("Понимаю")
            tap("Начать")
        }
        waitText("Главное сегодня")
        shot("01_today")

        tap("Утренний опрос")
        waitText("Качество сна")
        shot("02_morning")
        tap("Сохранить и построить план")
        waitText("Ёмкость дня")
        shot("03_plan")

        tap("Дневник")
        waitText("Новая запись")
        shot("04_journal")

        tap("Ещё")
        waitText("Аналитика")
        shot("05_menu")
        tap("Аналитика")
        waitText("Самочувствие")
        shot("06_analytics")
        back()

        waitText("ИИ-ассистент")
        tap("ИИ-ассистент")
        waitText("Локальный алгоритм")
        tap("Как я?")
        waitText("готовност", "утренний опрос")
        shot("07_assistant")
        back()

        waitText("Восстановление")
        tap("Восстановление")
        waitText("Трекер восстановления")
        shot("08_recovery")
        back()

        waitText("Профиль и настройки")
        tap("Профиль и настройки")
        waitText("Безопасность")
        shot("09_settings")
        scenario.close()
    }
}
