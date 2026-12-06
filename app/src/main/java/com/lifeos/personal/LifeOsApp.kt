package com.lifeos.personal

import android.app.Application
import com.lifeos.personal.notify.Notifier
import com.lifeos.personal.notify.ReminderScheduler
import dagger.hilt.android.HiltAndroidApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltAndroidApp
class LifeOsApp : Application() {
    @Inject lateinit var reminders: ReminderScheduler

    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun onCreate() {
        super.onCreate()
        Notifier.createChannel(this)
        appScope.launch { runCatching { reminders.rescheduleAll() } }
    }
}
