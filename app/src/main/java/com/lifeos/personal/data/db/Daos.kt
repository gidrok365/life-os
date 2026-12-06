package com.lifeos.personal.data.db

import androidx.room.Dao
import androidx.room.Delete
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

@Dao
interface CheckInDao {
    @Query("SELECT * FROM checkins WHERE date = :date")
    fun observe(date: String): Flow<CheckIn?>

    @Query("SELECT * FROM checkins WHERE date = :date")
    suspend fun get(date: String): CheckIn?

    @Query("SELECT * FROM checkins WHERE date >= :from ORDER BY date ASC")
    fun observeSince(from: String): Flow<List<CheckIn>>

    @Query("SELECT * FROM checkins WHERE date >= :from ORDER BY date ASC")
    suspend fun since(from: String): List<CheckIn>

    @Query("SELECT * FROM checkins ORDER BY date ASC")
    suspend fun all(): List<CheckIn>

    @Upsert
    suspend fun upsert(item: CheckIn)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<CheckIn>)

    @Query("DELETE FROM checkins")
    suspend fun clear()
}

@Dao
interface TaskDao {
    @Query("SELECT * FROM tasks WHERE date = :date ORDER BY done ASC, startMin IS NULL, startMin ASC, priority DESC, id ASC")
    fun observeForDate(date: String): Flow<List<TaskItem>>

    @Query("SELECT * FROM tasks WHERE date = :date")
    suspend fun forDate(date: String): List<TaskItem>

    @Query("SELECT * FROM tasks ORDER BY done ASC, date IS NULL, date ASC, priority DESC, id DESC")
    fun observeAll(): Flow<List<TaskItem>>

    @Query("SELECT * FROM tasks WHERE (date IS NULL OR date < :today) AND done = 0 ORDER BY priority DESC")
    suspend fun overdueOrBacklog(today: String): List<TaskItem>

    @Query("SELECT * FROM tasks WHERE date >= :from")
    suspend fun since(from: String): List<TaskItem>

    @Query("SELECT * FROM tasks WHERE id = :id")
    suspend fun get(id: Long): TaskItem?

    @Query("SELECT * FROM tasks")
    suspend fun all(): List<TaskItem>

    @Query("SELECT * FROM tasks WHERE title LIKE '%' || :q || '%' OR notes LIKE '%' || :q || '%' ORDER BY createdAt DESC LIMIT 50")
    suspend fun search(q: String): List<TaskItem>

    @Insert
    suspend fun insert(item: TaskItem): Long

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<TaskItem>)

    @Upsert
    suspend fun upsert(item: TaskItem)

    @Delete
    suspend fun delete(item: TaskItem)

    @Query("DELETE FROM tasks")
    suspend fun clear()
}

@Dao
interface JournalDao {
    @Query("SELECT * FROM journal ORDER BY createdAt DESC")
    fun observeAll(): Flow<List<JournalEntry>>

    @Query("SELECT * FROM journal WHERE text LIKE '%' || :q || '%' OR tags LIKE '%' || :q || '%' ORDER BY createdAt DESC LIMIT 100")
    suspend fun search(q: String): List<JournalEntry>

    @Query("SELECT * FROM journal WHERE date >= :from ORDER BY createdAt ASC")
    suspend fun since(from: String): List<JournalEntry>

    @Query("SELECT * FROM journal ORDER BY createdAt DESC LIMIT :limit")
    suspend fun recent(limit: Int): List<JournalEntry>

    @Query("SELECT * FROM journal")
    suspend fun all(): List<JournalEntry>

    @Insert
    suspend fun insert(item: JournalEntry): Long

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<JournalEntry>)

    @Upsert
    suspend fun upsert(item: JournalEntry)

    @Delete
    suspend fun delete(item: JournalEntry)

    @Query("DELETE FROM journal")
    suspend fun clear()
}

@Dao
interface GoalDao {
    @Query("SELECT * FROM goals ORDER BY archived ASC, createdAt DESC")
    fun observeAll(): Flow<List<Goal>>

    @Query("SELECT * FROM goals WHERE archived = 0")
    suspend fun active(): List<Goal>

    @Query("SELECT * FROM goals")
    suspend fun all(): List<Goal>

    @Upsert
    suspend fun upsert(item: Goal)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<Goal>)

    @Delete
    suspend fun delete(item: Goal)

    @Query("DELETE FROM goals")
    suspend fun clear()
}

@Dao
interface RecoveryDao {
    @Query("SELECT * FROM recovery_logs WHERE date = :date")
    fun observe(date: String): Flow<RecoveryLog?>

    @Query("SELECT * FROM recovery_logs ORDER BY date ASC")
    fun observeAll(): Flow<List<RecoveryLog>>

    @Query("SELECT * FROM recovery_logs WHERE date >= :from ORDER BY date ASC")
    suspend fun since(from: String): List<RecoveryLog>

    @Query("SELECT * FROM recovery_logs")
    suspend fun all(): List<RecoveryLog>

    @Upsert
    suspend fun upsert(item: RecoveryLog)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<RecoveryLog>)

    @Query("DELETE FROM recovery_logs")
    suspend fun clear()
}

@Dao
interface MemoryDao {
    @Query("SELECT * FROM memories ORDER BY pinned DESC, updatedAt DESC")
    fun observeAll(): Flow<List<MemoryItem>>

    @Query("SELECT * FROM memories ORDER BY pinned DESC, updatedAt DESC")
    suspend fun all(): List<MemoryItem>

    @Query("SELECT * FROM memories WHERE content LIKE '%' || :q || '%' ORDER BY updatedAt DESC LIMIT 50")
    suspend fun search(q: String): List<MemoryItem>

    @Upsert
    suspend fun upsert(item: MemoryItem)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<MemoryItem>)

    @Delete
    suspend fun delete(item: MemoryItem)

    @Query("DELETE FROM memories")
    suspend fun clear()
}

@Dao
interface RecommendationDao {
    @Query("SELECT * FROM recommendations WHERE date = :date ORDER BY createdAt DESC")
    fun observeForDate(date: String): Flow<List<Recommendation>>

    @Query("SELECT * FROM recommendations ORDER BY createdAt DESC LIMIT :limit")
    suspend fun recent(limit: Int): List<Recommendation>

    @Query("SELECT * FROM recommendations")
    suspend fun all(): List<Recommendation>

    @Query("DELETE FROM recommendations WHERE date = :date AND reaction IS NULL")
    suspend fun clearUnratedForDate(date: String)

    @Insert
    suspend fun insert(item: Recommendation): Long

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<Recommendation>)

    @Upsert
    suspend fun upsert(item: Recommendation)

    @Query("DELETE FROM recommendations")
    suspend fun clear()
}

@Dao
interface SummaryDao {
    @Query("SELECT * FROM summaries ORDER BY periodStart DESC")
    fun observeAll(): Flow<List<Summary>>

    @Query("SELECT * FROM summaries ORDER BY periodStart DESC LIMIT :limit")
    suspend fun recent(limit: Int): List<Summary>

    @Query("SELECT * FROM summaries")
    suspend fun all(): List<Summary>

    @Query("SELECT * FROM summaries WHERE period = :period AND periodStart = :start")
    suspend fun find(period: String, start: String): Summary?

    @Upsert
    suspend fun upsert(item: Summary)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<Summary>)

    @Query("DELETE FROM summaries")
    suspend fun clear()
}

@Dao
interface HealthDao {
    @Query("SELECT * FROM health_metrics WHERE date = :date")
    fun observeForDate(date: String): Flow<List<HealthMetric>>

    @Query("SELECT * FROM health_metrics WHERE date = :date")
    suspend fun forDate(date: String): List<HealthMetric>

    @Query("SELECT * FROM health_metrics WHERE date >= :from ORDER BY date ASC")
    suspend fun since(from: String): List<HealthMetric>

    @Query("SELECT * FROM health_metrics")
    suspend fun all(): List<HealthMetric>

    @Upsert
    suspend fun upsert(item: HealthMetric)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<HealthMetric>)

    @Query("DELETE FROM health_metrics WHERE date = :date AND type = :type")
    suspend fun delete(date: String, type: String)

    @Query("DELETE FROM health_metrics")
    suspend fun clear()
}

@Dao
interface PhotoDao {
    @Query("SELECT * FROM photos ORDER BY createdAt DESC")
    fun observeAll(): Flow<List<PhotoEntry>>

    @Query("SELECT * FROM photos WHERE id = :id")
    suspend fun get(id: Long): PhotoEntry?

    @Query("SELECT * FROM photos")
    suspend fun all(): List<PhotoEntry>

    @Insert
    suspend fun insert(item: PhotoEntry): Long

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<PhotoEntry>)

    @Delete
    suspend fun delete(item: PhotoEntry)

    @Query("DELETE FROM photos")
    suspend fun clear()
}

@Dao
interface ChatDao {
    @Query("SELECT * FROM chat_messages ORDER BY createdAt ASC")
    fun observeAll(): Flow<List<ChatMessage>>

    @Query("SELECT * FROM chat_messages ORDER BY createdAt DESC LIMIT :limit")
    suspend fun recent(limit: Int): List<ChatMessage>

    @Query("SELECT * FROM chat_messages")
    suspend fun all(): List<ChatMessage>

    @Insert
    suspend fun insert(item: ChatMessage): Long

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertAll(items: List<ChatMessage>)

    @Query("DELETE FROM chat_messages")
    suspend fun clear()
}
