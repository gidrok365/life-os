package com.lifeos.personal.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.lifeos.personal.data.db.Goal
import com.lifeos.personal.data.db.TaskItem
import com.lifeos.personal.domain.BlockKind
import com.lifeos.personal.domain.Days
import com.lifeos.personal.domain.LocalEngine
import com.lifeos.personal.domain.PlanBuilder
import com.lifeos.personal.ui.LifeViewModel
import com.lifeos.personal.ui.components.GhostButton
import com.lifeos.personal.ui.components.LifeCard
import com.lifeos.personal.ui.components.Muted
import com.lifeos.personal.ui.components.Overline
import com.lifeos.personal.ui.components.PrimaryButton
import com.lifeos.personal.ui.components.minutesLabel
import com.lifeos.personal.ui.theme.LocalLifeColors
import kotlin.math.roundToInt

@Composable
fun PlanScreen(vm: LifeViewModel, nav: NavHostController, openAdd: Boolean = false) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<TaskItem?>(null) }
    var showEditor by rememberSaveable { mutableStateOf(openAdd) }

    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize()) {
            Text("План", style = MaterialTheme.typography.headlineMedium, modifier = Modifier.padding(start = 20.dp, top = 48.dp, bottom = 8.dp))
            TabRow(selectedTabIndex = tab, containerColor = MaterialTheme.colorScheme.background) {
                Tab(selected = tab == 0, onClick = { tab = 0 }, text = { Text("День") })
                Tab(selected = tab == 1, onClick = { tab = 1 }, text = { Text("Задачи") })
            }
            if (tab == 0) DayPlanTab(vm, onEdit = { editing = it; showEditor = true })
            else AllTasksTab(vm, onEdit = { editing = it; showEditor = true })
        }
        FloatingActionButton(
            onClick = { editing = null; showEditor = true },
            containerColor = MaterialTheme.colorScheme.secondary,
            modifier = Modifier.align(Alignment.BottomEnd).padding(20.dp),
        ) { Icon(Icons.Filled.Add, "Добавить задачу") }
    }
    if (showEditor) TaskEditorDialog(vm, editing) { showEditor = false; editing = null }
}

@Composable
private fun DayPlanTab(vm: LifeViewModel, onEdit: (TaskItem) -> Unit) {
    val today = remember { Days.today() }
    val settings by vm.settings.collectAsStateWithLifecycle()
    val tasks by vm.repo.tasksFor(today).collectAsStateWithLifecycle(emptyList())
    val checkIn by vm.repo.checkIn(today).collectAsStateWithLifecycle(null)
    val health by vm.repo.healthFor(today).collectAsStateWithLifecycle(emptyList())
    var nowMin by remember { mutableIntStateOf(Days.nowMin()) }
    val s = settings ?: return
    val score = LocalEngine.readiness(checkIn, health.associate { it.type to it.value })
    val mode = LocalEngine.mode(score)
    val plan = remember(tasks, mode, nowMin, s.dayStartMin, s.dayEndMin, s.lunchMin) {
        PlanBuilder.build(tasks, mode, s.dayStartMin, s.dayEndMin, s.lunchMin, nowMin)
    }
    val c = LocalLifeColors.current

    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        LifeCard {
            Overline(mode.title, MaterialTheme.colorScheme.secondary)
            Spacer(Modifier.height(4.dp))
            Text(mode.hint)
            Spacer(Modifier.height(8.dp))
            Muted("Ёмкость дня: ${minutesLabel(plan.capacityMin)} · запланировано ${minutesLabel(plan.plannedMin)}" +
                if (score == null) "\nИндекс готовности неизвестен — пройдите утренний опрос." else "")
        }
        if (tasks.isEmpty()) {
            Muted("На сегодня задач нет. Нажмите «+», чтобы добавить, или скажите голосом: «нужно…».")
        }
        plan.blocks.forEach { b ->
            val task = tasks.firstOrNull { it.id == b.taskId }
            val color = when (b.kind) {
                BlockKind.TASK -> if ((task?.priority ?: 2) == 3) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.secondary
                BlockKind.LUNCH -> c.warning
                BlockKind.WALK -> c.warning.copy(alpha = 0.7f)
                BlockKind.BREAK -> c.muted
            }
            Row(Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min)) {
                Column(Modifier.width(56.dp)) {
                    Text(Days.hm(b.start), fontWeight = FontWeight.SemiBold)
                    Text(Days.hm(b.end), style = MaterialTheme.typography.bodySmall, color = c.muted)
                }
                Box(Modifier.width(4.dp).fillMaxHeight().clip(RoundedCornerShape(2.dp)).background(color))
                Spacer(Modifier.width(12.dp))
                if (task != null) {
                    Column(Modifier.weight(1f).clickable { onEdit(task) }) {
                        TaskRow(task, onToggle = { vm.launch { vm.repo.toggleTask(task) } })
                    }
                } else {
                    Text(b.title, color = c.muted, modifier = Modifier.padding(vertical = 10.dp))
                }
            }
        }
        val done = tasks.filter { it.done }
        if (done.isNotEmpty()) {
            Overline("Выполнено")
            done.forEach { t -> TaskRow(t, onToggle = { vm.launch { vm.repo.toggleTask(t) } }, onClick = { onEdit(t) }) }
        }
        if (plan.overflow.isNotEmpty()) LifeCard {
            Overline("Не помещается в сегодняшний день", c.warning)
            Spacer(Modifier.height(4.dp))
            plan.overflow.forEach { Text("•  ${it.title} (~${it.estimateMin} мин)", modifier = Modifier.padding(vertical = 2.dp)) }
            Spacer(Modifier.height(8.dp))
            GhostButton("Перенести на завтра") {
                vm.launch { vm.repo.moveToDate(plan.overflow, Days.tomorrow()); vm.toast("Перенесено на завтра: ${plan.overflow.size}") }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            GhostButton("Перестроить от текущего времени", Modifier.weight(1f)) { nowMin = Days.nowMin() }
        }
        PrimaryButton("Принять план и включить напоминания", enabled = plan.blocks.any { it.kind == BlockKind.TASK }) {
            vm.launch {
                vm.repo.applySchedule(plan.blocks.filter { it.kind == BlockKind.TASK && it.taskId != null }.associate { it.taskId!! to it.start })
                vm.reminders.scheduleTaskStarts()
                vm.toast("План принят. Напоминания о начале задач включены.")
            }
        }
        Spacer(Modifier.height(80.dp))
    }
}

@Composable
private fun AllTasksTab(vm: LifeViewModel, onEdit: (TaskItem) -> Unit) {
    val all by vm.repo.allTasks().collectAsStateWithLifecycle(emptyList())
    var filter by rememberSaveable { mutableStateOf("OPEN") }
    val today = Days.today(); val tomorrow = Days.tomorrow()
    val list = when (filter) {
        "TODAY" -> all.filter { it.date == today }
        "TOMORROW" -> all.filter { it.date == tomorrow }
        "BACKLOG" -> all.filter { it.date == null && !it.done }
        "DONE" -> all.filter { it.done }.sortedByDescending { it.completedAt ?: 0 }
        else -> all.filter { !it.done }
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.horizontalScrollRow()) {
            listOf("OPEN" to "Открытые", "TODAY" to "Сегодня", "TOMORROW" to "Завтра", "BACKLOG" to "Без даты", "DONE" to "Готово").forEach { (k, l) ->
                FilterChip(selected = filter == k, onClick = { filter = k }, label = { Text(l) })
            }
        }
        Spacer(Modifier.height(8.dp))
        if (list.isEmpty()) Muted("Пусто.")
        list.forEach { t ->
            Column {
                TaskRow(t, onToggle = { vm.launch { vm.repo.toggleTask(t) } }, onClick = { onEdit(t) })
                Text(
                    when (t.date) { null -> "без даты"; today -> "сегодня"; tomorrow -> "завтра"; else -> Days.short(t.date) },
                    style = MaterialTheme.typography.bodySmall, color = LocalLifeColors.current.muted, modifier = Modifier.padding(start = 48.dp),
                )
            }
        }
        Spacer(Modifier.height(80.dp))
    }
}

@Composable
fun Modifier.horizontalScrollRow(): Modifier = this.horizontalScroll(rememberScrollState())

@Composable
fun TaskEditorDialog(vm: LifeViewModel, task: TaskItem?, onDismiss: () -> Unit) {
    val today = Days.today(); val tomorrow = Days.tomorrow()
    var title by remember { mutableStateOf(task?.title ?: "") }
    var notes by remember { mutableStateOf(task?.notes ?: "") }
    var priority by remember { mutableIntStateOf(task?.priority ?: 2) }
    var energy by remember { mutableIntStateOf(task?.energy ?: 2) }
    var estimate by remember { mutableIntStateOf(task?.estimateMin ?: 30) }
    var date by remember { mutableStateOf(if (task == null) today else task.date) }
    var goalId by remember { mutableStateOf(task?.goalId) }
    val goals by vm.repo.goals().collectAsStateWithLifecycle(emptyList<Goal>())

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (task == null) "Новая задача" else "Задача") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(title, { title = it }, label = { Text("Что сделать") }, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(notes, { notes = it }, label = { Text("Заметка") }, modifier = Modifier.fillMaxWidth())
                Overline("Когда")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(date == today, { date = today }, { Text("Сегодня") })
                    FilterChip(date == tomorrow, { date = tomorrow }, { Text("Завтра") })
                    FilterChip(date == null, { date = null }, { Text("Без даты") })
                }
                if (date != null && date != today && date != tomorrow) Muted("Дата: ${Days.short(date!!)}")
                Overline("Приоритет")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(priority == 1, { priority = 1 }, { Text("Низкий") })
                    FilterChip(priority == 2, { priority = 2 }, { Text("Обычный") })
                    FilterChip(priority == 3, { priority = 3 }, { Text("Главная") })
                }
                Overline("Нагрузка")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(energy == 1, { energy = 1 }, { Text("Лёгкая") })
                    FilterChip(energy == 2, { energy = 2 }, { Text("Средняя") })
                    FilterChip(energy == 3, { energy = 3 }, { Text("Тяжёлая") })
                }
                Overline("Длительность: ${minutesLabel(estimate)}")
                Slider(value = estimate.toFloat(), onValueChange = { estimate = ((it / 5).roundToInt() * 5).coerceAtLeast(5) }, valueRange = 5f..240f)
                val active = goals.filter { !it.archived }
                if (active.isNotEmpty()) {
                    Overline("Цель")
                    Row(Modifier.horizontalScrollRow(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterChip(goalId == null, { goalId = null }, { Text("—") })
                        active.forEach { g -> FilterChip(goalId == g.id, { goalId = g.id }, { Text(g.title.take(24)) }) }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(enabled = title.isNotBlank(), onClick = {
                vm.launch {
                    val base = task ?: TaskItem(title = title.trim())
                    val updated = base.copy(
                        title = title.trim(), notes = notes.trim(), priority = priority, energy = energy,
                        estimateMin = estimate, date = date, goalId = goalId,
                        startMin = if (task != null && task.date != date) null else base.startMin,
                    )
                    if (task == null) vm.repo.addTask(updated) else vm.repo.saveTask(updated)
                }
                onDismiss()
            }) { Text("Сохранить") }
        },
        dismissButton = {
            Row {
                if (task != null) IconButton(onClick = { vm.launch { vm.repo.deleteTask(task) }; onDismiss() }) {
                    Icon(Icons.Filled.Delete, "Удалить", tint = LocalLifeColors.current.danger)
                }
                TextButton(onClick = onDismiss) { Text("Отмена") }
            }
        },
    )
}
