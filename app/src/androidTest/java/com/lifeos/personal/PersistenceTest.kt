package com.lifeos.personal

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.lifeos.personal.data.db.CheckIn
import com.lifeos.personal.data.db.JournalEntry
import com.lifeos.personal.data.db.LifeDatabase
import com.lifeos.personal.data.db.TaskItem
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * Запускается на эмуляторе в два этапа (см. ci/emulator-tests.sh):
 * seedData → переустановка APK поверх (обновление) → verifyDataAfterUpdate.
 * Работает с реальной зашифрованной базой приложения.
 */
@RunWith(AndroidJUnit4::class)
class PersistenceTest {
    private val ctx get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val marker = "CI-MARKER-PERSISTENCE"

    @Test
    fun seedData() = runBlocking {
        val db = LifeDatabase.get(ctx)
        db.journal().insert(JournalEntry(date = "2026-01-01", text = "$marker запись дневника"))
        db.tasks().insert(TaskItem(title = "$marker задача", date = "2026-01-01", priority = 3))
        db.checkIns().upsert(CheckIn(date = "2026-01-01", mood = 7, energy = 6, morningDone = true))
        assertTrue(db.journal().search(marker).isNotEmpty())
        assertEquals(7, db.checkIns().get("2026-01-01")?.mood)
    }

    @Test
    fun verifyDataAfterUpdate() = runBlocking {
        val db = LifeDatabase.get(ctx)
        assertTrue("Запись дневника потеряна после обновления", db.journal().search(marker).isNotEmpty())
        assertTrue("Задача потеряна после обновления", db.tasks().search(marker).isNotEmpty())
        assertEquals(7, db.checkIns().get("2026-01-01")?.mood)
        // База на диске зашифрована: заголовка открытого SQLite там нет.
        val file: File = ctx.getDatabasePath(LifeDatabase.NAME)
        val head = file.inputStream().use { s -> ByteArray(16).also { s.read(it) } }
        assertFalse("База не зашифрована", String(head, Charsets.US_ASCII).startsWith("SQLite format 3"))
        assertFalse("Маркер виден в файле в открытом виде", file.readBytes().toString(Charsets.ISO_8859_1).contains(marker))
    }
}
