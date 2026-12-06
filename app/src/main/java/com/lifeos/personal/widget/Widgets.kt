package com.lifeos.personal.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import com.lifeos.personal.R
import com.lifeos.personal.di.entryPoint
import com.lifeos.personal.domain.Days
import com.lifeos.personal.domain.LocalEngine
import com.lifeos.personal.ui.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

object WidgetUpdater {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun updateAll(context: Context) {
        val app = context.applicationContext
        val mgr = AppWidgetManager.getInstance(app)
        val planIds = mgr.getAppWidgetIds(ComponentName(app, PlanWidget::class.java))
        val nextIds = mgr.getAppWidgetIds(ComponentName(app, NextTaskWidget::class.java))
        if (planIds.isEmpty() && nextIds.isEmpty()) return
        scope.launch { render(app, mgr, planIds, nextIds) }
    }

    private fun openIntent(context: Context, route: String): PendingIntent {
        val i = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_ROUTE, route)
        }
        return PendingIntent.getActivity(context, route.hashCode(), i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    suspend fun render(context: Context, mgr: AppWidgetManager, planIds: IntArray, nextIds: IntArray) {
        val ep = context.entryPoint()
        val s = ep.settings().current()
        val repo = ep.repository()
        val today = Days.today()
        val tasks = runCatching { repo.tasksForDate(today) }.getOrDefault(emptyList())
        val open = tasks.filter { !it.done }.sortedWith(compareBy({ it.startMin ?: Int.MAX_VALUE }, { -it.priority }))
        val score = runCatching { LocalEngine.readiness(repo.getCheckIn(today)) }.getOrNull()

        val body = when {
            !s.widgetShowTasks -> "Задач на сегодня: ${open.size}. Откройте приложение."
            open.isEmpty() && tasks.isNotEmpty() -> "Все задачи выполнены ✓"
            open.isEmpty() -> "План пуст. Нажмите, чтобы добавить задачи."
            else -> open.take(5).joinToString("\n") { t -> (t.startMin?.let { Days.hm(it) + "  " } ?: "•  ") + t.title }
        }
        planIds.forEach { id ->
            val v = RemoteViews(context.packageName, R.layout.widget_plan)
            v.setTextViewText(R.id.widget_title, "План · ${Days.short(today)}  ${tasks.count { it.done }}/${tasks.size}")
            v.setTextViewText(R.id.widget_score, score?.let { "Готовность $it" } ?: "")
            v.setTextViewText(R.id.widget_body, body)
            v.setOnClickPendingIntent(R.id.widget_root, openIntent(context, "plan"))
            mgr.updateAppWidget(id, v)
        }
        val next = open.firstOrNull()
        nextIds.forEach { id ->
            val v = RemoteViews(context.packageName, R.layout.widget_next)
            v.setTextViewText(R.id.widget_label, next?.startMin?.let { "Следующая · ${Days.hm(it)}" } ?: "Следующая задача")
            v.setTextViewText(R.id.widget_task, when {
                next == null -> "Нет открытых задач"
                !s.widgetShowTasks -> "Есть задача — откройте приложение"
                else -> next.title
            })
            v.setOnClickPendingIntent(R.id.widget_root, openIntent(context, "plan"))
            mgr.updateAppWidget(id, v)
        }
    }
}

class PlanWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetUpdater.updateAll(context)
    }
}

class NextTaskWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetUpdater.updateAll(context)
    }
}
