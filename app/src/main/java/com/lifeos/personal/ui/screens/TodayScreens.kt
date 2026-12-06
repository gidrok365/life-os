package com.lifeos.personal.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Face
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.lifeos.personal.data.db.CheckIn
import com.lifeos.personal.data.db.MemoryItem
import com.lifeos.personal.data.db.RecoveryLog
import com.lifeos.personal.data.db.TaskItem
import com.lifeos.personal.domain.Days
import com.lifeos.personal.domain.LocalEngine
import com.lifeos.personal.domain.Safety
import com.lifeos.personal.health.MetricTypes
import com.lifeos.personal.ui.LifeViewModel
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
import com.lifeos.personal.ui.components.ScoreRing
import com.lifeos.personal.ui.components.SectionTitle
import com.lifeos.personal.ui.components.StatTile
import com.lifeos.personal.ui.theme.LocalLifeColors
import kotlin.math.roundToInt

@Composable
fun ScreenColumn(content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        content()
        Spacer(Modifier.height(24.dp))
    }
}

@Composable
fun TodayScreen(vm: LifeViewModel, nav: NavHostController) {
    val today = remember { Days.today() }
    val settings by vm.settings.collectAsStateWithLifecycle()
    val checkIn by vm.repo.checkIn(today).collectAsStateWithLifecycle(null)
    val tasks by vm.repo.tasksFor(today).collectAsStateWithLifecycle(emptyList())
    val recs by vm.repo.recommendations(today).collectAsStateWithLifecycle(emptyList())
    val recovery by vm.repo.recoveryLog(today).collectAsStateWithLifecycle(null)
    val health by vm.repo.healthFor(today).collectAsStateWithLifecycle(emptyList())
    val healthMap = health.associate { it.type to it.value }
    val score = LocalEngine.readiness(checkIn, healthMap)
    val mode = LocalEngine.mode(score)
    val c = LocalLifeColors.current
    val nowMin = Days.nowMin()
    var notice by remember { mutableStateOf("") }
    val localRecs by produceState(initialValue = emptyList<String>(), checkIn, tasks, recovery) {
        value = runCatching { LocalEngine.recommendations(vm.repo.dayContext()) }.getOrDefault(emptyList())
    }
    val safety = Safety.checkSymptoms(recovery?.symptoms?.split(",")?.filter { it.isNotBlank() } ?: emptyList())
        ?: Safety.checkText(checkIn?.morningIntention.orEmpty())

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                val name = settings?.userName.orEmpty()
                Text(Days.greeting(nowMin) + if (name.isNotBlank()) ", $name" else "", style = MaterialTheme.typography.headlineSmall)
                Muted(Days.pretty(today))
            }
            IconButton(onClick = { nav.navigate("assistant") }) { Icon(Icons.Filled.Face, "ИИ-ассистент") }
            IconButton(onClick = { nav.navigate("settings") }) { Icon(Icons.Filled.Settings, "Настройки") }
        }
        ScreenColumn {
            if (safety != null) SafetyBanner(safety)

            LifeCard(onClick = { nav.navigate("state") }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ScoreRing(score, size = 112.dp, stroke = 10.dp)
                    Spacer(Modifier.width(16.dp))
                    Column(Modifier.weight(1f)) {
                        Overline("Состояние")
                        Spacer(Modifier.height(4.dp))
                        Text(
                            if (score == null) "Нет данных" else LocalEngine.readinessLabel(score),
                            style = MaterialTheme.typography.titleMedium,
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(mode.title, color = MaterialTheme.colorScheme.secondary, style = MaterialTheme.typography.bodyMedium)
                    }
                }
                Spacer(Modifier.height(10.dp))
                Muted(if (score == null) "Пройдите утренний опрос — план подстроится под ваше состояние." else mode.hint)
            }

            when {
                checkIn?.morningDone != true -> PrimaryButton("Утренний опрос · 1 минута") { nav.navigate("morning") }
                nowMin >= 18 * 60 && checkIn?.eveningDone != true -> PrimaryButton("Вечерний отчёт") { nav.navigate("evening") }
                else -> {}
            }

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                val sleep = checkIn?.sleepHours?.toDouble() ?: healthMap["SLEEP_HOURS"]
                StatTile("Сон", sleep?.let { "%.1f ч".format(it) } ?: "—", Modifier.weight(1f))
                StatTile("Энергия", checkIn?.energy?.toString() ?: "—", Modifier.weight(1f), MaterialTheme.colorScheme.primary)
                StatTile("Настроение", checkIn?.mood?.toString() ?: "—", Modifier.weight(1f), MaterialTheme.colorScheme.secondary)
            }

            val open = tasks.filter { !it.done }
            LifeCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Overline("Главное сегодня", modifier = Modifier.weight(1f))
                    Muted("${tasks.count { it.done }}/${tasks.size}")
                }
                Spacer(Modifier.height(8.dp))
                if (open.isEmpty()) {
                    Muted(if (tasks.isEmpty()) "Задач нет. Добавьте 1–3 главные — план подстроится под ваше состояние." else "Все задачи выполнены.")
                } else open.sortedWith(compareBy({ it.startMin ?: Int.MAX_VALUE }, { -it.priority })).take(3).forEach { t ->
                    TaskRow(t, onToggle = { vm.launch { vm.repo.toggleTask(t) } })
                }
                Spacer(Modifier.height(6.dp))
                TextButton(onClick = { nav.navigate("plan") }) { Text("Открыть план дня →") }
            }

            LifeCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Overline("Рекомендации", modifier = Modifier.weight(1f))
                    IconButton(onClick = {
                        vm.launch {
                            vm.busy = true
                            val r = vm.repo.generateRecommendations()
                            notice = r.notice
                            vm.busy = false
                        }
                    }) { Icon(Icons.Filled.Refresh, "Обновить рекомендации") }
                }
                if (notice.isNotBlank()) Text(notice, color = c.warning, style = MaterialTheme.typography.bodySmall)
                if (vm.busy) Muted("Анализирую…")
                if (recs.isEmpty()) {
                    localRecs.forEach { Text("•  $it", modifier = Modifier.padding(vertical = 4.dp)) }
                    Muted("Локальный алгоритм · обновите, чтобы сохранить и оценить")
                } else recs.forEach { r ->
                    Column(Modifier.padding(vertical = 4.dp)) {
                        Text(r.text, color = if (r.reaction == "USELESS") c.muted else MaterialTheme.colorScheme.onSurface)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Muted(if (r.source == "LOCAL") "локально" else "ИИ", Modifier.weight(1f))
                            ReactionButton(Icons.Filled.ThumbUp, "Полезно", r.reaction == "HELPFUL") {
                                vm.launch { vm.repo.reactToRecommendation(r, if (r.reaction == "HELPFUL") null else "HELPFUL") }
                            }
                            ReactionButton(Icons.Filled.Check, "Сделал", r.reaction == "DONE") {
                                vm.launch { vm.repo.reactToRecommendation(r, if (r.reaction == "DONE") null else "DONE") }
                            }
                            ReactionButton(Icons.Filled.Close, "Не подходит", r.reaction == "USELESS") {
                                vm.launch { vm.repo.reactToRecommendation(r, if (r.reaction == "USELESS") null else "USELESS") }
                            }
                        }
                    }
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                GhostButton("Запись", Modifier.weight(1f)) { nav.navigate("journal_new") }
                GhostButton("Фото", Modifier.weight(1f)) { nav.navigate("camera") }
                GhostButton("Ассистент", Modifier.weight(1f)) { nav.navigate("assistant") }
            }
            if (settings?.recoveryEnabled == true) {
                GhostButton("Трекер восстановления", Modifier.fillMaxWidth()) { nav.navigate("recovery") }
            }
        }
    }
}

@Composable
private fun ReactionButton(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, active: Boolean, onClick: () -> Unit) {
    IconButton(onClick = onClick, modifier = Modifier.size(36.dp)) {
        Icon(icon, label, tint = if (active) MaterialTheme.colorScheme.primary else LocalLifeColors.current.muted, modifier = Modifier.size(18.dp))
    }
}

@Composable
fun TaskRow(t: TaskItem, onToggle: () -> Unit, onClick: (() -> Unit)? = null) {
    val c = LocalLifeColors.current
    Row(
        Modifier.fillMaxWidth().let { if (onClick != null) it.clickable(onClick = onClick) else it }.padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Checkbox(
            checked = t.done, onCheckedChange = { onToggle() },
            colors = CheckboxDefaults.colors(checkedColor = MaterialTheme.colorScheme.primary),
        )
        Column(Modifier.weight(1f)) {
            Text(
                t.title,
                textDecoration = if (t.done) TextDecoration.LineThrough else null,
                color = if (t.done) c.muted else MaterialTheme.colorScheme.onSurface,
                fontWeight = if (t.priority == 3 && !t.done) FontWeight.SemiBold else FontWeight.Normal,
            )
            val meta = buildList {
                t.startMin?.let { add(Days.hm(it)) }
                add("~${t.estimateMin} мин")
                if (t.priority == 3) add("главная")
                when (t.energy) { 1 -> add("лёгкая"); 3 -> add("тяжёлая") }
            }
            Text(meta.joinToString(" · "), style = MaterialTheme.typography.bodySmall, color = c.muted)
        }
    }
}

@Composable
fun MorningScreen(vm: LifeViewModel, nav: NavHostController) {
    val today = remember { Days.today() }
    val settings by vm.settings.collectAsStateWithLifecycle()
    var loaded by remember { mutableStateOf(false) }
    var base by remember { mutableStateOf(CheckIn(date = today)) }
    var sleepHours by rememberSaveable { mutableStateOf<Float?>(null) }
    var sleepQ by rememberSaveable { mutableStateOf<Int?>(null) }
    var energy by rememberSaveable { mutableStateOf<Int?>(null) }
    var mood by rememberSaveable { mutableStateOf<Int?>(null) }
    var stress by rememberSaveable { mutableStateOf<Int?>(null) }
    var focus by rememberSaveable { mutableStateOf<Int?>(null) }
    var intention by rememberSaveable { mutableStateOf("") }
    var craving by rememberSaveable { mutableStateOf<Int?>(null) }
    var healthSleep by remember { mutableStateOf<Double?>(null) }

    LaunchedEffect(Unit) {
        val c = vm.repo.getCheckIn(today)
        healthSleep = vm.repo.db.health().forDate(today).firstOrNull { it.type == "SLEEP_HOURS" }?.value
        if (c != null && !loaded) {
            base = c
            sleepHours = c.sleepHours; sleepQ = c.sleepQuality; energy = c.energy; mood = c.mood
            stress = c.stress; focus = c.focus; intention = c.morningIntention
        }
        if (sleepHours == null && healthSleep != null) sleepHours = ((healthSleep!! * 2).roundToInt() / 2.0).toFloat()
        loaded = true
    }

    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Утренний опрос", onBack = { nav.popBackStack() })
        ScreenColumn {
            LifeCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Сон", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                    Text(sleepHours?.let { "%.1f ч".format(it) } ?: "—", style = MaterialTheme.typography.headlineSmall, color = MaterialTheme.colorScheme.primary)
                }
                Slider(
                    value = sleepHours ?: 7f, onValueChange = { sleepHours = (it * 2).roundToInt() / 2f },
                    valueRange = 2f..12f, steps = 19,
                )
                if (healthSleep != null) Muted("Health Connect: %.1f ч".format(healthSleep))
                ScaleSlider("Качество сна", sleepQ, { sleepQ = it }, lowHint = "ужасно", highHint = "отлично")
            }
            LifeCard {
                ScaleSlider("Энергия", energy, { energy = it }, lowHint = "пусто", highHint = "полон сил")
                ScaleSlider("Настроение", mood, { mood = it }, lowHint = "плохо", highHint = "отлично")
                ScaleSlider("Стресс", stress, { stress = it }, lowHint = "спокойно", highHint = "на пределе", inverted = true)
                ScaleSlider("Фокус", focus, { focus = it }, lowHint = "рассеян", highHint = "собран")
            }
            if (settings?.recoveryEnabled == true) LifeCard {
                ScaleSlider("Тяга (${settings?.recoveryLabel.orEmpty().lowercase()})", craving, { craving = it }, range = 0..10, lowHint = "нет", highHint = "сильная", inverted = true)
            }
            OutlinedTextField(
                value = intention, onValueChange = { intention = it },
                label = { Text("Главное намерение на день") }, modifier = Modifier.fillMaxWidth(), minLines = 2,
            )
            Muted("Незаполненные шкалы не учитываются — приложение не подставляет значения за вас.")
            PrimaryButton("Сохранить и построить план") {
                vm.launch {
                    vm.repo.saveCheckIn(base.copy(
                        sleepHours = sleepHours, sleepQuality = sleepQ, energy = energy, mood = mood,
                        stress = stress, focus = focus, morningIntention = intention.trim(), morningDone = true,
                    ))
                    if (craving != null) {
                        val r = vm.repo.db.recovery().since(today).firstOrNull { it.date == today } ?: RecoveryLog(date = today)
                        vm.repo.saveRecovery(r.copy(craving = craving))
                    }
                    nav.navigate("plan") { popUpTo("today") }
                }
            }
        }
    }
}

@Composable
fun EveningScreen(vm: LifeViewModel, nav: NavHostController) {
    val today = remember { Days.today() }
    var base by remember { mutableStateOf(CheckIn(date = today)) }
    var rating by rememberSaveable { mutableStateOf<Int?>(null) }
    var mood by rememberSaveable { mutableStateOf<Int?>(null) }
    var energy by rememberSaveable { mutableStateOf<Int?>(null) }
    var wins by rememberSaveable { mutableStateOf("") }
    var lessons by rememberSaveable { mutableStateOf("") }
    var gratitude by rememberSaveable { mutableStateOf("") }
    var tomorrow by rememberSaveable { mutableStateOf("") }
    var saveLesson by rememberSaveable { mutableStateOf(true) }
    var focusAsTask by rememberSaveable { mutableStateOf(true) }
    val tasks by vm.repo.tasksFor(today).collectAsStateWithLifecycle(emptyList())
    val moveIds = remember { mutableStateListOf<Long>() }
    var initialized by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        vm.repo.getCheckIn(today)?.let { c ->
            base = c; rating = c.dayRating; mood = c.eveningMood; energy = c.eveningEnergy
            wins = c.wins; lessons = c.lessons; gratitude = c.gratitude; tomorrow = c.tomorrowFocus
        }
    }
    LaunchedEffect(tasks) {
        if (!initialized && tasks.isNotEmpty()) {
            moveIds.addAll(tasks.filter { !it.done }.map { it.id }); initialized = true
        }
    }

    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Вечерний отчёт", onBack = { nav.popBackStack() })
        ScreenColumn {
            LifeCard {
                ScaleSlider("Оценка дня", rating, { rating = it }, lowHint = "тяжёлый", highHint = "отличный")
                ScaleSlider("Настроение вечером", mood, { mood = it })
                ScaleSlider("Энергия вечером", energy, { energy = it })
            }
            OutlinedTextField(wins, { wins = it }, label = { Text("Что получилось сегодня") }, modifier = Modifier.fillMaxWidth(), minLines = 2)
            OutlinedTextField(lessons, { lessons = it }, label = { Text("Чему научил день / что изменить") }, modifier = Modifier.fillMaxWidth(), minLines = 2)
            OutlinedTextField(gratitude, { gratitude = it }, label = { Text("За что благодарен") }, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(tomorrow, { tomorrow = it }, label = { Text("Главный фокус завтра") }, modifier = Modifier.fillMaxWidth())
            CheckRow("Сохранить урок в память", saveLesson) { saveLesson = it }
            CheckRow("Добавить фокус как главную задачу на завтра", focusAsTask) { focusAsTask = it }

            val open = tasks.filter { !it.done }
            if (open.isNotEmpty()) LifeCard {
                Overline("Не выполнено — перенести на завтра?")
                open.forEach { t ->
                    CheckRow(t.title, t.id in moveIds) { checked -> if (checked) moveIds.add(t.id) else moveIds.remove(t.id) }
                }
            }
            PrimaryButton("Завершить день") {
                vm.launch {
                    vm.repo.saveCheckIn(base.copy(
                        dayRating = rating, eveningMood = mood, eveningEnergy = energy, wins = wins.trim(),
                        lessons = lessons.trim(), gratitude = gratitude.trim(), tomorrowFocus = tomorrow.trim(), eveningDone = true,
                    ))
                    vm.repo.moveToDate(open.filter { it.id in moveIds }, Days.tomorrow())
                    if (saveLesson && lessons.isNotBlank()) vm.repo.saveMemory(MemoryItem(category = "LESSON", content = lessons.trim(), source = "EVENING"))
                    if (focusAsTask && tomorrow.isNotBlank()) vm.repo.addTask(TaskItem(title = tomorrow.trim(), date = Days.tomorrow(), priority = 3))
                    vm.toast("День сохранён. Хорошего отдыха.")
                    nav.popBackStack()
                }
            }
        }
    }
}

@Composable
fun CheckRow(text: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable { onChange(!checked) }, verticalAlignment = Alignment.CenterVertically) {
        Checkbox(checked = checked, onCheckedChange = onChange)
        Text(text, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
fun StateScreen(vm: LifeViewModel, nav: NavHostController) {
    val today = remember { Days.today() }
    val checkIn by vm.repo.checkIn(today).collectAsStateWithLifecycle(null)
    val health by vm.repo.healthFor(today).collectAsStateWithLifecycle(emptyList())
    val week by vm.repo.checkInsSince(Days.daysAgo(13)).collectAsStateWithLifecycle(emptyList())
    val healthMap = health.associate { it.type to it.value }
    val score = LocalEngine.readiness(checkIn, healthMap)
    val mode = LocalEngine.mode(score)

    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Состояние", onBack = { nav.popBackStack() })
        ScreenColumn {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { ScoreRing(score, size = 190.dp) }
            Text(LocalEngine.readinessLabel(score), style = MaterialTheme.typography.titleLarge, modifier = Modifier.align(Alignment.CenterHorizontally))
            LifeCard {
                Overline(mode.title, MaterialTheme.colorScheme.secondary)
                Spacer(Modifier.height(4.dp))
                Text(mode.hint)
            }
            LifeCard {
                Overline("Составляющие (сегодня)")
                Spacer(Modifier.height(6.dp))
                MetricLine("Сон", checkIn?.sleepHours?.let { "%.1f ч".format(it) } ?: healthMap["SLEEP_HOURS"]?.let { "%.1f ч (HC)".format(it) })
                MetricLine("Качество сна", checkIn?.sleepQuality?.let { "$it/10" })
                MetricLine("Энергия", checkIn?.energy?.let { "$it/10" })
                MetricLine("Настроение", checkIn?.mood?.let { "$it/10" })
                MetricLine("Стресс", checkIn?.stress?.let { "$it/10" })
                MetricLine("Фокус", checkIn?.focus?.let { "$it/10" })
            }
            LifeCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Overline("Тело (Health Connect / вручную)", modifier = Modifier.weight(1f))
                    TextButton(onClick = { nav.navigate("health") }) { Text("Открыть") }
                }
                if (health.isEmpty()) Muted("Данных за сегодня нет. Подключите Health Connect или введите вручную.")
                health.forEach { m ->
                    MetricLine(MetricTypes.titles[m.type] ?: m.type,
                        (if (m.value >= 100) "%.0f" else "%.1f").format(m.value) + if (m.source == "MANUAL") " (вручную)" else "")
                }
            }
            if (week.size >= 2) LifeCard {
                Overline("Готовность за 2 недели")
                Spacer(Modifier.height(8.dp))
                LineChart(
                    series = listOf(ChartSeries("Готовность", MaterialTheme.colorScheme.primary, week.map { LocalEngine.readiness(it)?.toFloat() })),
                    labels = week.map { Days.short(it.date) }, minY = 0f, maxY = 100f,
                )
            }
            GhostButton("Изменить утренние данные", Modifier.fillMaxWidth()) { nav.navigate("morning") }
        }
    }
}

@Composable
fun MetricLine(label: String, value: String?) {
    Row(Modifier.fillMaxWidth().padding(vertical = 5.dp)) {
        Text(label, modifier = Modifier.weight(1f))
        Text(value ?: "—", fontWeight = FontWeight.SemiBold, color = if (value == null) LocalLifeColors.current.muted else MaterialTheme.colorScheme.onSurface)
    }
}

@Composable
fun SectionHeader(text: String) = SectionTitle(text)
