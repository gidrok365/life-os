package com.lifeos.personal.data.db

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase
import com.lifeos.personal.security.KeyManager
import net.zetetic.database.sqlcipher.SupportOpenHelperFactory

@Database(
    entities = [
        CheckIn::class, TaskItem::class, JournalEntry::class, Goal::class, RecoveryLog::class,
        MemoryItem::class, Recommendation::class, Summary::class, HealthMetric::class,
        PhotoEntry::class, ChatMessage::class,
    ],
    version = 1,
    exportSchema = true,
)
abstract class LifeDatabase : RoomDatabase() {
    abstract fun checkIns(): CheckInDao
    abstract fun tasks(): TaskDao
    abstract fun journal(): JournalDao
    abstract fun goals(): GoalDao
    abstract fun recovery(): RecoveryDao
    abstract fun memories(): MemoryDao
    abstract fun recommendations(): RecommendationDao
    abstract fun summaries(): SummaryDao
    abstract fun health(): HealthDao
    abstract fun photos(): PhotoDao
    abstract fun chat(): ChatDao

    companion object {
        const val NAME = "lifeos.db"

        @Volatile
        private var instance: LifeDatabase? = null

        /**
         * База зашифрована SQLCipher. Пароль — случайные 32 байта, которые хранятся
         * в зашифрованном виде; ключ шифрования лежит в Android Keystore и не покидает устройство.
         * Миграции добавляются явно — деструктивного пересоздания базы нет,
         * поэтому обновление приложения не удаляет историю.
         */
        fun get(context: Context): LifeDatabase = instance ?: synchronized(this) {
            instance ?: build(context.applicationContext).also { instance = it }
        }

        private fun build(context: Context): LifeDatabase {
            System.loadLibrary("sqlcipher")
            val passphrase = KeyManager.databasePassphrase(context)
            val factory = SupportOpenHelperFactory(passphrase)
            return Room.databaseBuilder(context, LifeDatabase::class.java, NAME)
                .openHelperFactory(factory)
                .addMigrations(*Migrations.ALL)
                .build()
        }
    }
}

object Migrations {
    /** Сюда добавляются Migration(1, 2) и т.д. при изменении схемы. */
    val ALL: Array<androidx.room.migration.Migration> = emptyArray()
}
