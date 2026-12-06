package com.lifeos.personal.di

import android.content.Context
import com.lifeos.personal.ai.AiEngine
import com.lifeos.personal.data.LifeRepository
import com.lifeos.personal.data.PhotoStore
import com.lifeos.personal.data.backup.BackupManager
import com.lifeos.personal.data.db.LifeDatabase
import com.lifeos.personal.data.prefs.SettingsStore
import com.lifeos.personal.health.HealthConnectManager
import com.lifeos.personal.notify.ReminderScheduler
import dagger.Module
import dagger.Provides
import dagger.hilt.EntryPoint
import dagger.hilt.InstallIn
import dagger.hilt.android.EntryPointAccessors
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import javax.inject.Singleton

@Module
@InstallIn(SingletonComponent::class)
object AppModule {
    @Provides @Singleton
    fun settings(@ApplicationContext c: Context) = SettingsStore(c)

    @Provides @Singleton
    fun database(@ApplicationContext c: Context): LifeDatabase = LifeDatabase.get(c)

    @Provides @Singleton
    fun photos(@ApplicationContext c: Context) = PhotoStore(c)

    @Provides @Singleton
    fun ai(@ApplicationContext c: Context, s: SettingsStore) = AiEngine(c, s)

    @Provides @Singleton
    fun repository(@ApplicationContext c: Context, db: LifeDatabase, s: SettingsStore, ai: AiEngine, p: PhotoStore) =
        LifeRepository(c, db, s, ai, p)

    @Provides @Singleton
    fun backup(@ApplicationContext c: Context, db: LifeDatabase, p: PhotoStore) = BackupManager(c, db, p)

    @Provides @Singleton
    fun health(@ApplicationContext c: Context, db: LifeDatabase) = HealthConnectManager(c, db)

    @Provides @Singleton
    fun reminders(@ApplicationContext c: Context, s: SettingsStore, db: LifeDatabase) = ReminderScheduler(c, s, db)
}

/** Доступ к графу из WorkManager-воркеров и виджетов (они создаются системой). */
@EntryPoint
@InstallIn(SingletonComponent::class)
interface AppEntryPoint {
    fun repository(): LifeRepository
    fun settings(): SettingsStore
    fun reminders(): ReminderScheduler
    fun health(): HealthConnectManager
}

fun Context.entryPoint(): AppEntryPoint =
    EntryPointAccessors.fromApplication(applicationContext, AppEntryPoint::class.java)
