package com.lifeos.personal.notify

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.lifeos.personal.R
import com.lifeos.personal.data.db.LifeDatabase
import com.lifeos.personal.data.prefs.AppSettings
import com.lifeos.personal.data.prefs.ReminderType
import com.lifeos.personal.data.prefs.SettingsStore
import com.lifeos.personal.di.entryPoint
import com.lifeos.personal.domain.Days
import com.lifeos.personal.ui.MainActivity
import java.time.DayOfWeek
import java.time.Duration
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.temporal.TemporalAdjusters

object Notifier {
    const val CHANNEL = "lifeos_reminders"

    fun createChannel(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        val ch = NotificationChannel(CHANNEL, "Напоминания LIFE OS", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "Опросы, план дня, перерывы и отчёты"
            lockscreenVisibility = android.app.Notification.VISIBILITY_PRIVATE
        }
        nm.createNotificationChannel(ch)
    }

    fun canNotify(context: Context): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    /**
     * Текст уведомления не раскрывает личные данные на заблокированном экране:
     * там показывается только нейтральная публичная версия.
     */
    fun show(context: Context, id: Int, title: String, text: String, route: String) {
        if (!canNotify(context)) return
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_ROUTE, route)
        }
        val pi = PendingIntent.getActivity(context, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val public = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle("LIFE OS")
            .setContentText("Новое напоминание")
            .build()
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
            .setContentIntent(pi)
            .setAutoCancel(true)
            .setColor(0xFF79E5AE.toInt())
            .build()
        try {
            NotificationManagerCompat.from(context).notify(id, n)
        } catch (_: SecurityException) {
        }
    }
}

fun inQuietHours(s: AppSettings, minute: Int): Boolean {
    val a = s.quietStartMin; val b = s.quietEndMin
    return if (a == b) false else if (a < b) minute in a until b else minute >= a || minute < b
}

/**
 * Планирование через WorkManager. Android не гарантирует точное время фоновой работы
 * (Doze, экономия батареи) — напоминание может прийти с задержкой в несколько минут.
 */
class ReminderScheduler(private val context: Context, private val settings: SettingsStore, private val db: LifeDatabase) {
    private val wm get() = WorkManager.getInstance(context)

    suspend fun rescheduleAll() {
        val s = settings.current()
        ReminderType.entries.filter { it != ReminderType.TASK_START }.forEach { t ->
            if (s.reminderOn[t] == true) schedule(t, s.reminderTime[t] ?: t.defaultMin)
            else wm.cancelUniqueWork(workName(t))
        }
        scheduleTaskStarts()
    }

    private fun workName(t: ReminderType) = "reminder_${t.name}"

    fun schedule(t: ReminderType, minuteOfDay: Int) {
        val now = LocalDateTime.now()
        var next = LocalDate.now().atTime(minuteOfDay / 60, minuteOfDay % 60)
        if (t == ReminderType.WEEKLY) {
            next = LocalDate.now().with(TemporalAdjusters.nextOrSame(DayOfWeek.SUNDAY)).atTime(minuteOfDay / 60, minuteOfDay % 60)
            if (!next.isAfter(now)) next = next.plusWeeks(1)
        } else if (!next.isAfter(now)) next = next.plusDays(1)
        val delay = Duration.between(now, next).toMillis().coerceAtLeast(1000)
        val req = OneTimeWorkRequestBuilder<ReminderWorker>()
            .setInitialDelay(delay, java.util.concurrent.TimeUnit.MILLISECONDS)
            .setInputData(Data.Builder().putString("type", t.name).build())
            .build()
        wm.enqueueUniqueWork(workName(t), ExistingWorkPolicy.REPLACE, req)
    }

    /** Напоминания о начале задач, для которых в принятом плане указано время. */
    suspend fun scheduleTaskStarts() {
        val s = settings.current()
        val tasks = db.tasks().forDate(Days.today())
        val now = Days.nowMin()
        tasks.forEach { t ->
            val name = "task_${t.id}"
            val start = t.startMin
            if (s.reminderOn[ReminderType.TASK_START] == true && !t.done && start != null && start > now) {
                val req = OneTimeWorkRequestBuilder<ReminderWorker>()
                    .setInitialDelay((start - now).toLong(), java.util.concurrent.TimeUnit.MINUTES)
                    .setInputData(Data.Builder().putString("type", ReminderType.TASK_START.name).putLong("taskId", t.id).build())
                    .build()
                wm.enqueueUniqueWork(name, ExistingWorkPolicy.REPLACE, req)
            } else wm.cancelUniqueWork(name)
        }
    }
}

class ReminderWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val ep = applicationContext.entryPoint()
        val s = ep.settings().current()
        val type = ReminderType.entries.firstOrNull { it.name == inputData.getString("type") } ?: return Result.success()
        val repo = ep.repository()
        val quiet = inQuietHours(s, Days.nowMin())

        when (type) {
            ReminderType.TASK_START -> {
                val task = repo.db.tasks().get(inputData.getLong("taskId", -1))
                if (task != null && !task.done && !quiet) {
                    Notifier.show(applicationContext, 5000 + (task.id % 1000).toInt(), "Пора начать", task.title, "plan")
                }
                return Result.success()
            }
            ReminderType.WEEKLY -> {
                runCatching {
                    val ws = Days.weekStart()
                    repo.generateSummary("WEEK", ws)
                    if (LocalDate.now().plusDays(1).dayOfMonth == 1) repo.generateSummary("MONTH", Days.monthStart())
                }
                if (!quiet) Notifier.show(applicationContext, 1007, "Итоги недели готовы", "Посмотрите, что получилось и что изменить.", "analytics")
            }
            else -> if (!quiet) {
                val today = repo.getCheckIn(Days.today())
                val (title, text, route) = when (type) {
                    ReminderType.MORNING -> Triple("Утренний опрос", "Минута, чтобы настроить план под ваше состояние.", "morning")
                    ReminderType.BREAK -> Triple("Перерыв", "Встаньте, разомнитесь, отведите взгляд от экрана на 5 минут.", "today")
                    ReminderType.MEAL -> Triple("Время поесть", "Нормальный приём пищи держит энергию ровной до вечера.", "today")
                    ReminderType.WALK -> Triple("Прогулка", "10–20 минут на улице — лучший перезапуск во второй половине дня.", "today")
                    ReminderType.EVENING -> Triple("Вечерний отчёт", "Подведите итоги дня — 2 минуты.", "evening")
                    ReminderType.SLEEP_PREP -> Triple("Подготовка ко сну", "Приглушите свет и уберите экраны за 30–60 минут до сна.", "today")
                    else -> Triple("LIFE OS", "Напоминание", "today")
                }
                val skip = (type == ReminderType.MORNING && today?.morningDone == true) ||
                    (type == ReminderType.EVENING && today?.eveningDone == true)
                if (!skip) Notifier.show(applicationContext, 1000 + type.ordinal, title, text, route)
            }
        }
        // Переназначаем следующее срабатывание.
        if (s.reminderOn[type] == true) ep.reminders().schedule(type, s.reminderTime[type] ?: type.defaultMin)
        return Result.success()
    }
}
