package com.lifeos.personal.ui.screens

import android.content.Intent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.lifeos.personal.data.db.Goal
import com.lifeos.personal.data.db.RecoveryLog
import com.lifeos.personal.data.db.TaskItem
import com.lifeos.personal.domain.Days
import com.lifeos.personal.domain.Safety
import com.lifeos.personal.ui.LifeViewModel
import com.lifeos.personal.ui.components.BarChart
import com.lifeos.personal.ui.components.ChartSeries
import com.lifeos.personal.ui.components.GhostButton
import com.lifeos.personal.ui.components.LifeCard
import com.lifeos.personal.ui.components.LifeTopBar
import com.lifeos.personal.ui.components.LineChart
import com.lifeos.personal.ui.components.Muted
import com.lifeos.personal.ui.components.Overline
import com.lifeos.personal.ui.components.PrimaryButton
import com.lifeos.personal.ui.components.SafetyBanner
import com.lifeos.personal.ui.components.ScaleSlider
import com.lifeos.personal.ui.components.StatTile
import com.lifeos.personal.ui.theme.LocalLifeColors
import java.time.LocalDate
import java.time.temporal.ChronoUnit

@Composable
fun AnalyticsScreen(vm: LifeViewModel, nav: NavHostController) {
    var days by rememberSaveable { mutableIntStateOf(7) }
    val from = Days.daysAgo((days - 1).toLong())
    val checkIns by vm.repo.checkInsSince(from).collectAsStateWithLifecycle(emptyList())
    val summaries by vm.repo.summaries().collectAsStateWithLifecycle(emptyList())
    val tasks by produceState(emptyList<TaskItem>(), days, checkIns) { value = vm.repo.db.tasks().since(from) }
    val patterns by produceState(emptyList<String>(), checkIns) { value = vm.repo.patterns() }
    val ctx = LocalContext.current
    val c = LocalLifeColors.current

    LaunchedEffect(Unit) {
        // Сводка прошлой недели и прошлого месяца формируются автоматически, если их ещё нет.
        val prevWeek = Days.weekStart().minusWeeks(1)
        if (vm.repo.db.summaries().find("WEEK", prevWeek.toString()) == null && vm.repo.db.checkIns().since(prevWeek.toString()).isNotEmpty())
            vm.repo.generateSummary("WEEK", prevWeek)
        val prevMonth = Days.monthStart().minusMonths(1)
        if (vm.repo.db.summaries().find("MONTH", prevMonth.toString()) == null && vm.repo.db.checkIns().since(prevMonth.toString()).isNotEmpty())
            vm.repo.generateSummary("MONTH", prevMonth)
    }

    val dates = (0 until days).map { LocalDate.now().minusDays((days - 1 - it).toLong()).toString() }
    val byDate = checkIns.associateBy { it.date }
    val labels = dates.map { Days.short(it) }

    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Аналитика", onBack = { nav.popBackStack() })
        ScreenColumn {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf(7, 30, 90).forEach { d -> FilterChip(days == d, { days = d }, { Text("$d дн") }) }
            }
            if (checkIns.isEmpty()) Muted("За выбранный период нет опросов. Графики строятся только по реальным данным.")
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                fun avg(v: List<Number>) = if (v.isEmpty()) "—" else "%.1f".format(v.map { it.toDouble() }.average())
                StatTile("Сон", avg(checkIns.mapNotNull { it.sleepHours }), Modifier.weight(1f))
                StatTile("Настроение", avg(checkIns.mapNotNull { it.mood }), Modifier.weight(1f), MaterialTheme.colorScheme.secondary)
                StatTile("Стресс", avg(checkIns.mapNotNull { it.stress }), Modifier.weight(1f), c.warning)
            }
            LifeCard {
                Overline("Самочувствие (1–10)")
                Spacer(Modifier.height(10.dp))
                LineChart(
                    series = listOf(
                        ChartSeries("Энергия", MaterialTheme.colorScheme.primary, dates.map { byDate[it]?.energy?.toFloat() }),
                        ChartSeries("Настроение", MaterialTheme.colorScheme.secondary, dates.map { byDate[it]?.mood?.toFloat() }),
                        ChartSeries("Стресс", c.warning, dates.map { byDate[it]?.stress?.toFloat() }),
                    ),
                    labels = labels, minY = 1f, maxY = 10f,
                )
            }
            LifeCard {
                Overline("Сон, часов")
                Spacer(Modifier.height(10.dp))
                LineChart(
                    series = listOf(ChartSeries("Сон", MaterialTheme.colorScheme.primary, dates.map { byDate[it]?.sleepHours })),
                    labels = labels, minY = 3f, maxY = 11f, height = 140.dp,
                )
            }
            LifeCard {
                val planned = tasks.filter { it.date != null }
                Overline("Задачи: выполнено ${planned.count { it.done }} из ${planned.size}")
                Spacer(Modifier.height(10.dp))
                if (days == 7) {
                    BarChart(
                        values = dates.map { d -> tasks.count { it.date == d && it.done }.toFloat() },
                        labels = dates.map { Days.parse(it).dayOfWeek.getDisplayName(java.time.format.TextStyle.SHORT, Days.RU) },
                        color = MaterialTheme.colorScheme.primary,
                    )
                } else {
                    val weeks = dates.chunked(7)
                    BarChart(
                        values = weeks.map { w -> tasks.count { it.date in w && it.done }.toFloat() },
                        labels = weeks.map { Days.short(it.first()) },
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
            }
            LifeCard {
                Overline("Закономерности")
                Spacer(Modifier.height(6.dp))
                if (patterns.isEmpty()) Muted("Нужно минимум 7 дней опросов, чтобы найти устойчивые связи.")
                patterns.forEach { Text("•  $it", modifier = Modifier.padding(vertical = 3.dp)) }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                GhostButton("Итоги недели", Modifier.weight(1f)) { vm.launch { vm.repo.generateSummary("WEEK", Days.weekStart()); vm.toast("Сводка недели обновлена") } }
                GhostButton("Итоги месяца", Modifier.weight(1f)) { vm.launch { vm.repo.generateSummary("MONTH", Days.monthStart()); vm.toast("Сводка месяца обновлена") } }
            }
            summaries.take(8).forEach { s ->
                LifeCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Overline(if (s.period == "WEEK") "Неделя" else "Месяц", modifier = Modifier.weight(1f))
                        IconButton(onClick = {
                            val send = Intent(Intent.ACTION_SEND).apply { type = "text/plain"; putExtra(Intent.EXTRA_TEXT, s.text) }
                            ctx.startActivity(Intent.createChooser(send, "Поделиться сводкой"))
                        }) { Icon(Icons.Filled.Share, "Поделиться", tint = c.muted) }
                    }
                    Text(s.text, style = MaterialTheme.typography.bodyMedium)
                }
            }
        }
    }
}

@Composable
fun RecoveryScreen(vm: LifeViewModel, nav: NavHostController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val s = settings ?: return
    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Восстановление", onBack = { nav.popBackStack() })
        if (!s.recoveryEnabled) RecoverySetup(vm) else RecoveryTracker(vm, s.recoveryLabel, s.recoveryStart)
    }
}

@Composable
private fun RecoverySetup(vm: LifeViewModel) {
    var label by rememberSaveable { mutableStateOf("Алкоголь") }
    var daysAgo by rememberSaveable { mutableStateOf("0") }
    ScreenColumn {
        Text("Трекер восстановления", style = MaterialTheme.typography.titleLarge)
        Muted("Отмечайте тягу, триггеры и самочувствие каждый день. Это видно только вам; в ИИ эти данные уходят лишь при отдельном разрешении.")
        OutlinedTextField(label, { label = it }, label = { Text("От чего восстанавливаетесь") }, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(daysAgo, { daysAgo = it.filter { ch -> ch.isDigit() }.take(4) }, label = { Text("Сколько дней уже без этого (0 — начинаю сегодня)") }, modifier = Modifier.fillMaxWidth())
        LifeCard {
            Overline("Важно", LocalLifeColors.current.warning)
            Spacer(Modifier.height(4.dp))
            Text("Резкий отказ от алкоголя после длительного ежедневного употребления может быть опасен (судороги, делирий). Обсудите план с врачом. При опасных симптомах — сразу 112.")
        }
        PrimaryButton("Включить трекер", enabled = label.isNotBlank()) {
            val start = LocalDate.now().minusDays((daysAgo.toLongOrNull() ?: 0L)).toString()
            vm.updateSettings { it.copy(recoveryEnabled = true, recoveryLabel = label.trim(), recoveryStart = start) }
        }
    }
}

@Composable
private fun RecoveryTracker(vm: LifeViewModel, label: String, start: String) {
    val today = remember { Days.today() }
    val logs by vm.repo.recoveryLogs().collectAsStateWithLifecycle(emptyList())
    val todayLog = logs.firstOrNull { it.date == today }
    var craving by remember(todayLog) { mutableStateOf(todayLog?.craving) }
    var lapse by remember(todayLog) { mutableStateOf(todayLog?.lapse ?: false) }
    var triggers by remember(todayLog) { mutableStateOf(todayLog?.triggers ?: "") }
    var note by remember(todayLog) { mutableStateOf(todayLog?.note ?: "") }
    val symptoms = remember(todayLog) { mutableStateListOf<String>().apply { addAll(todayLog?.symptoms?.split(",")?.filter { it.isNotBlank() } ?: emptyList()) } }
    var confirmOff by remember { mutableStateOf(false) }
    val c = LocalLifeColors.current

    val lastLapse = logs.filter { it.lapse && it.date != today || (it.lapse && it.date == today && lapse) }.maxOfOrNull { it.date }
    val streakStart = listOfNotNull(start.ifBlank { null }, lastLapse?.let { LocalDate.parse(it).plusDays(1).toString() }).maxOrNull() ?: today
    val streak = ChronoUnit.DAYS.between(LocalDate.parse(streakStart), LocalDate.now()).coerceAtLeast(0)
    val alert = Safety.checkSymptoms(symptoms)

    ScreenColumn {
        if (alert != null) SafetyBanner(alert)
        LifeCard {
            Overline(label)
            Text("$streak", style = MaterialTheme.typography.displayLarge, color = MaterialTheme.colorScheme.primary)
            Muted(if (streak == 1L) "день подряд" else "дней подряд · с ${Days.short(streakStart)}")
        }
        LifeCard {
            Overline("Сегодня")
            ScaleSlider("Тяга", craving, { craving = it }, range = 0..10, lowHint = "нет", highHint = "очень сильная", inverted = true)
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text("Был срыв", modifier = Modifier.weight(1f))
                Switch(checked = lapse, onCheckedChange = { lapse = it })
            }
            if (lapse) Muted("Срыв — это данные, а не приговор. Запишите, что ему предшествовало: это главный материал для следующей попытки.")
            OutlinedTextField(triggers, { triggers = it }, label = { Text("Триггеры (ситуации, люди, эмоции)") }, modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(8.dp))
            Overline("Самочувствие")
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Safety.SYMPTOMS.forEach { sym ->
                    CheckRow(sym.title + if (sym.danger) "  ⚠" else "", sym.code in symptoms) { on -> if (on) symptoms.add(sym.code) else symptoms.remove(sym.code) }
                }
            }
            OutlinedTextField(note, { note = it }, label = { Text("Заметка") }, modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(8.dp))
            PrimaryButton("Сохранить") {
                vm.launch {
                    vm.repo.saveRecovery(RecoveryLog(date = today, craving = craving, lapse = lapse, triggers = triggers.trim(), symptoms = symptoms.joinToString(","), note = note.trim()))
                    vm.toast("Сохранено")
                }
            }
        }
        val last30 = (0 until 30).map { LocalDate.now().minusDays((29 - it).toLong()).toString() }
        val byDate = logs.associateBy { it.date }
        if (logs.size >= 2) LifeCard {
            Overline("Тяга за 30 дней")
            Spacer(Modifier.height(8.dp))
            LineChart(listOf(ChartSeries("Тяга", c.warning, last30.map { byDate[it]?.craving?.toFloat() })), last30.map { Days.short(it) }, minY = 0f, maxY = 10f, height = 140.dp)
            Muted("Срывов за 30 дней: ${last30.count { byDate[it]?.lapse == true }}")
        }
        LifeCard {
            Overline("Когда тяга на пике")
            Text("• Отложите решение на 20 минут — пик обычно проходит.\n• Вода, еда, движение, смена места.\n• Напишите или позвоните человеку, которому доверяете.\n• Запишите триггер здесь — так он становится видимым.")
        }
        TextButton(onClick = { confirmOff = true }) { Text("Выключить трекер", color = c.muted) }
    }
    if (confirmOff) AlertDialog(
        onDismissRequest = { confirmOff = false },
        title = { Text("Выключить трекер?") },
        text = { Text("История записей сохранится, её можно будет снова увидеть после включения.") },
        confirmButton = { TextButton(onClick = { vm.updateSettings { it.copy(recoveryEnabled = false) }; confirmOff = false }) { Text("Выключить") } },
        dismissButton = { TextButton(onClick = { confirmOff = false }) { Text("Отмена") } },
    )
}

@Composable
fun GoalsScreen(vm: LifeViewModel, nav: NavHostController) {
    val goals by vm.repo.goals().collectAsStateWithLifecycle(emptyList())
    val tasks by vm.repo.allTasks().collectAsStateWithLifecycle(emptyList())
    var editing by remember { mutableStateOf<Goal?>(null) }
    var show by remember { mutableStateOf(false) }
    val horizons = mapOf("WEEK" to "Неделя", "MONTH" to "Месяц", "QUARTER" to "Квартал", "YEAR" to "Год", "LIFE" to "Жизнь")
    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Цели", onBack = { nav.popBackStack() }) {
            IconButton(onClick = { editing = null; show = true }) { Icon(Icons.Filled.Add, "Новая цель") }
        }
        ScreenColumn {
            if (goals.isEmpty()) Muted("Целей пока нет. Хорошая цель — конкретная и с горизонтом: «запустить новый продукт до конца квартала».")
            goals.forEach { g ->
                val linked = tasks.filter { it.goalId == g.id }
                LifeCard(onClick = { editing = g; show = true }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Overline(horizons[g.horizon] ?: g.horizon, if (g.archived) LocalLifeColors.current.muted else MaterialTheme.colorScheme.secondary, Modifier.weight(1f))
                        Text("${g.progress}%", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                    }
                    Text(g.title, style = MaterialTheme.typography.titleMedium, color = if (g.archived) LocalLifeColors.current.muted else MaterialTheme.colorScheme.onSurface)
                    if (g.description.isNotBlank()) Muted(g.description)
                    Spacer(Modifier.height(8.dp))
                    LinearProgressIndicator(progress = { g.progress / 100f }, modifier = Modifier.fillMaxWidth())
                    if (linked.isNotEmpty()) {
                        Spacer(Modifier.height(6.dp))
                        Muted("Задач: ${linked.count { it.done }}/${linked.size} выполнено")
                    }
                }
            }
        }
    }
    if (show) GoalDialog(vm, editing, horizons) { show = false }
}

@Composable
private fun GoalDialog(vm: LifeViewModel, goal: Goal?, horizons: Map<String, String>, onDismiss: () -> Unit) {
    var title by remember { mutableStateOf(goal?.title ?: "") }
    var desc by remember { mutableStateOf(goal?.description ?: "") }
    var horizon by remember { mutableStateOf(goal?.horizon ?: "MONTH") }
    var progress by remember { mutableIntStateOf(goal?.progress ?: 0) }
    var archived by remember { mutableStateOf(goal?.archived ?: false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (goal == null) "Новая цель" else "Цель") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(title, { title = it }, label = { Text("Цель") }, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(desc, { desc = it }, label = { Text("Зачем и как пойму, что достиг") }, modifier = Modifier.fillMaxWidth())
                Row(Modifier.horizontalScrollRow(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    horizons.forEach { (k, v) -> FilterChip(horizon == k, { horizon = k }, { Text(v) }) }
                }
                Overline("Прогресс: $progress%")
                Slider(value = progress.toFloat(), onValueChange = { progress = (it / 5).toInt() * 5 }, valueRange = 0f..100f)
                if (goal != null) CheckRow("В архиве", archived) { archived = it }
            }
        },
        confirmButton = {
            TextButton(enabled = title.isNotBlank(), onClick = {
                vm.launch { vm.repo.saveGoal((goal ?: Goal(title = title)).copy(title = title.trim(), description = desc.trim(), horizon = horizon, progress = progress, archived = archived)) }
                onDismiss()
            }) { Text("Сохранить") }
        },
        dismissButton = {
            Row {
                if (goal != null) TextButton(onClick = { vm.launch { vm.repo.deleteGoal(goal) }; onDismiss() }) { Text("Удалить", color = LocalLifeColors.current.danger) }
                TextButton(onClick = onDismiss) { Text("Отмена") }
            }
        },
    )
}
