package com.lifeos.personal.ui.screens

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AssistChip
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.lifeos.personal.R
import com.lifeos.personal.ai.AiProvider
import com.lifeos.personal.data.LifeRepository
import com.lifeos.personal.data.db.MemoryItem
import com.lifeos.personal.domain.Days
import com.lifeos.personal.domain.ParsedInput
import com.lifeos.personal.domain.Safety
import com.lifeos.personal.domain.SafetyAlert
import com.lifeos.personal.domain.VoiceParser
import com.lifeos.personal.ui.LifeViewModel
import com.lifeos.personal.ui.components.GhostButton
import com.lifeos.personal.ui.components.LifeCard
import com.lifeos.personal.ui.components.LifeTopBar
import com.lifeos.personal.ui.components.Muted
import com.lifeos.personal.ui.components.Overline
import com.lifeos.personal.ui.components.PrimaryButton
import com.lifeos.personal.ui.components.SafetyBanner
import com.lifeos.personal.ui.theme.LocalLifeColors

@Composable
fun AssistantScreen(vm: LifeViewModel, nav: NavHostController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val messages by vm.repo.chat().collectAsStateWithLifecycle(emptyList())
    var input by rememberSaveable { mutableStateOf("") }
    var thinking by remember { mutableStateOf(false) }
    var alert by remember { mutableStateOf<SafetyAlert?>(null) }
    val suggestions = remember { mutableStateListOf<String>() }
    var confirmClear by remember { mutableStateOf(false) }
    val listState = rememberLazyListState()
    val c = LocalLifeColors.current
    val provider = settings?.let { s -> AiProvider.entries.firstOrNull { it.name == s.aiProvider } } ?: AiProvider.LOCAL
    val model = settings?.aiModel?.ifBlank { provider.defaultModel } ?: ""

    LaunchedEffect(messages.size) { if (messages.isNotEmpty()) listState.animateScrollToItem(messages.size - 1) }

    fun send(text: String) {
        val q = text.trim()
        if (q.isEmpty() || thinking) return
        input = ""
        alert = Safety.checkText(q)
        thinking = true
        vm.launch {
            val r = vm.repo.ask(q)
            suggestions.clear(); suggestions.addAll(r.memorySuggestions)
            thinking = false
        }
    }

    Column(Modifier.fillMaxSize().imePadding()) {
        LifeTopBar("ИИ-ассистент", onBack = { nav.popBackStack() }) {
            IconButton(onClick = { confirmClear = true }) { Icon(Icons.Filled.Delete, "Очистить диалог") }
        }
        Surface(color = c.surface2, shape = RoundedCornerShape(12.dp), modifier = Modifier.padding(horizontal = 20.dp).clickable { nav.navigate("settings") }) {
            Text(
                if (provider == AiProvider.LOCAL) "Локальный алгоритм · офлайн · данные не покидают телефон"
                else "${provider.title} · $model · отправляются только разрешённые категории",
                style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
            )
        }
        alert?.let { Box(Modifier.padding(horizontal = 20.dp, vertical = 8.dp)) { SafetyBanner(it) } }
        LazyColumn(
            state = listState,
            modifier = Modifier.weight(1f).fillMaxWidth().padding(horizontal = 20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            item { Spacer(Modifier.height(8.dp)) }
            if (messages.isEmpty()) item {
                Muted("Спросите о плане, состоянии, закономерностях или попросите совет. Чтобы сохранить факт о себе: «запомни, что …».")
            }
            items(messages, key = { it.id }) { m ->
                val mine = m.role == "user"
                Column(Modifier.fillMaxWidth(), horizontalAlignment = if (mine) Alignment.End else Alignment.Start) {
                    Surface(
                        color = if (mine) MaterialTheme.colorScheme.primary.copy(alpha = 0.18f) else MaterialTheme.colorScheme.surface,
                        shape = RoundedCornerShape(18.dp),
                        modifier = Modifier.widthIn(max = 320.dp),
                    ) { Text(m.text, modifier = Modifier.padding(12.dp)) }
                    if (!mine) {
                        val who = if (m.provider == "LOCAL") "локальный алгоритм" else (AiProvider.entries.firstOrNull { it.name == m.provider }?.title ?: m.provider)
                        Text(who, style = MaterialTheme.typography.bodySmall, color = c.muted, modifier = Modifier.padding(top = 2.dp, start = 6.dp))
                        if (m.notice.isNotBlank()) Text(m.notice, style = MaterialTheme.typography.bodySmall, color = c.warning, modifier = Modifier.padding(start = 6.dp))
                    }
                }
            }
            if (thinking) item { Muted("Думаю…") }
            item { Spacer(Modifier.height(8.dp)) }
        }
        if (suggestions.isNotEmpty()) Column(Modifier.padding(horizontal = 20.dp)) {
            Overline("ИИ предлагает запомнить")
            suggestions.toList().forEach { sug ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(sug, modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                    TextButton(onClick = { vm.launch { vm.repo.saveMemory(MemoryItem(content = sug, source = "AI")) }; suggestions.remove(sug) }) { Text("Да") }
                    TextButton(onClick = { suggestions.remove(sug) }) { Text("Нет") }
                }
            }
        }
        Row(Modifier.padding(horizontal = 20.dp).horizontalScrollRow(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("План на сегодня", "Как я?", "Дай совет", "Закономерности", "Итоги недели").forEach { p ->
                AssistChip(onClick = { send(p) }, label = { Text(p) })
            }
        }
        Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = input, onValueChange = { input = it }, modifier = Modifier.weight(1f),
                placeholder = { Text("Сообщение") }, maxLines = 4, shape = RoundedCornerShape(18.dp),
            )
            IconButton(onClick = { send(input) }, enabled = input.isNotBlank() && !thinking) {
                Icon(Icons.AutoMirrored.Filled.Send, "Отправить", tint = MaterialTheme.colorScheme.primary)
            }
        }
    }
    if (confirmClear) AlertDialog(
        onDismissRequest = { confirmClear = false },
        title = { Text("Очистить диалог?") },
        text = { Text("История переписки будет удалена. Память и записи не затрагиваются.") },
        confirmButton = { TextButton(onClick = { vm.launch { vm.repo.clearChat() }; confirmClear = false }) { Text("Очистить") } },
        dismissButton = { TextButton(onClick = { confirmClear = false }) { Text("Отмена") } },
    )
}

private val memoryCategories = linkedMapOf(
    "FACT" to "Факт", "PREFERENCE" to "Предпочтение", "GOAL" to "Цель", "PERSON" to "Люди",
    "PATTERN" to "Закономерность", "LESSON" to "Урок", "HEALTH" to "Здоровье",
)

@Composable
fun MemoryScreen(vm: LifeViewModel, nav: NavHostController) {
    val memories by vm.repo.memories().collectAsStateWithLifecycle(emptyList())
    var filter by rememberSaveable { mutableStateOf<String?>(null) }
    var query by rememberSaveable { mutableStateOf("") }
    var editing by remember { mutableStateOf<MemoryItem?>(null) }
    var show by remember { mutableStateOf(false) }
    val list = memories.filter { (filter == null || it.category == filter) && (query.isBlank() || it.content.contains(query, ignoreCase = true)) }
    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Память", onBack = { nav.popBackStack() }) {
            IconButton(onClick = { editing = null; show = true }) { Icon(Icons.Filled.Add, "Добавить") }
        }
        ScreenColumn {
            Muted("Это всё, что LIFE OS «знает» о вас. Ассистент берёт отсюда только подходящие к вопросу пункты. Можно редактировать и удалять.")
            OutlinedTextField(query, { query = it }, label = { Text("Поиск в памяти") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
            Row(Modifier.horizontalScrollRow(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(filter == null, { filter = null }, { Text("Все (${memories.size})") })
                memoryCategories.forEach { (k, v) -> FilterChip(filter == k, { filter = k }, { Text(v) }) }
            }
            if (list.isEmpty()) Muted("Пусто. Добавьте факт вручную, в чате («запомни, что …») или через урок в вечернем отчёте.")
            list.forEach { m ->
                LifeCard(onClick = { editing = m; show = true }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Overline(memoryCategories[m.category] ?: m.category, modifier = Modifier.weight(1f))
                        if (m.sensitive) Text("личное", style = MaterialTheme.typography.bodySmall, color = LocalLifeColors.current.warning)
                        if (m.pinned) Icon(Icons.Filled.Star, "Закреплено", tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(16.dp))
                    }
                    Text(m.content)
                    Muted(when (m.source) { "AI" -> "предложено ИИ"; "EVENING" -> "из вечернего отчёта"; else -> "добавлено вами" })
                }
            }
            GhostButton("Поиск по всей истории", Modifier.fillMaxWidth()) { nav.navigate("search") }
        }
    }
    if (show) MemoryDialog(vm, editing) { show = false }
}

@Composable
private fun MemoryDialog(vm: LifeViewModel, item: MemoryItem?, onDismiss: () -> Unit) {
    var content by remember { mutableStateOf(item?.content ?: "") }
    var category by remember { mutableStateOf(item?.category ?: "FACT") }
    var sensitive by remember { mutableStateOf(item?.sensitive ?: false) }
    var pinned by remember { mutableStateOf(item?.pinned ?: false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (item == null) "Новое воспоминание" else "Воспоминание") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(content, { content = it }, label = { Text("Факт о себе") }, modifier = Modifier.fillMaxWidth(), minLines = 2)
                Row(Modifier.horizontalScrollRow(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    memoryCategories.forEach { (k, v) -> FilterChip(category == k, { category = k }, { Text(v) }) }
                }
                CheckRow("Личное (не отправлять в ИИ без разрешения на дневник)", sensitive) { sensitive = it }
                CheckRow("Закрепить (всегда в контексте)", pinned) { pinned = it }
            }
        },
        confirmButton = {
            TextButton(enabled = content.isNotBlank(), onClick = {
                vm.launch {
                    vm.repo.saveMemory((item ?: MemoryItem(content = content)).copy(
                        content = content.trim(), category = category, sensitive = sensitive || category == "HEALTH", pinned = pinned,
                    ))
                }
                onDismiss()
            }) { Text("Сохранить") }
        },
        dismissButton = {
            Row {
                if (item != null) TextButton(onClick = { vm.launch { vm.repo.deleteMemory(item) }; onDismiss() }) { Text("Удалить", color = LocalLifeColors.current.danger) }
                TextButton(onClick = onDismiss) { Text("Отмена") }
            }
        },
    )
}

@Composable
fun SearchScreen(vm: LifeViewModel, nav: NavHostController) {
    var query by rememberSaveable { mutableStateOf("") }
    var results by remember { mutableStateOf<LifeRepository.SearchResults?>(null) }
    LaunchedEffect(query) {
        kotlinx.coroutines.delay(250)
        results = vm.repo.search(query)
    }
    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Поиск по истории", onBack = { nav.popBackStack() })
        ScreenColumn {
            OutlinedTextField(query, { query = it }, label = { Text("Слово или фраза") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
            val r = results
            if (r == null || query.length < 2) Muted("Ищет по дневнику, задачам и памяти.")
            else if (r.journal.isEmpty() && r.tasks.isEmpty() && r.memories.isEmpty()) Muted("Ничего не найдено.")
            else {
                if (r.journal.isNotEmpty()) Overline("Дневник · ${r.journal.size}")
                r.journal.forEach { e -> LifeCard { Muted(Days.pretty(e.date)); Text(e.text) } }
                if (r.tasks.isNotEmpty()) Overline("Задачи · ${r.tasks.size}")
                r.tasks.forEach { t -> LifeCard { Text(t.title); Muted((t.date?.let { Days.short(it) } ?: "без даты") + if (t.done) " · выполнено" else "") } }
                if (r.memories.isNotEmpty()) Overline("Память · ${r.memories.size}")
                r.memories.forEach { m -> LifeCard { Text(m.content) } }
            }
        }
    }
}

@Composable
fun VoiceScreen(vm: LifeViewModel, nav: NavHostController) {
    var text by rememberSaveable { mutableStateOf("") }
    var parsed by remember { mutableStateOf<ParsedInput?>(null) }
    val accepted = remember { mutableStateListOf<String>() }
    var saveJournal by rememberSaveable { mutableStateOf(true) }
    var speechUnavailable by remember { mutableStateOf(false) }
    val c = LocalLifeColors.current

    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { res ->
        if (res.resultCode == Activity.RESULT_OK) {
            val heard = res.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull().orEmpty()
            if (heard.isNotBlank()) {
                text = if (text.isBlank()) heard else "$text $heard"
                val p = VoiceParser.parse(text)
                parsed = p; accepted.clear(); accepted.addAll(p.tasks)
            }
        }
    }
    fun listen() {
        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ru-RU")
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            putExtra(RecognizerIntent.EXTRA_PROMPT, "Расскажите о самочувствии и делах")
        }
        try { launcher.launch(i) } catch (e: ActivityNotFoundException) { speechUnavailable = true }
    }
    LaunchedEffect(Unit) { listen() }

    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Голосовой ввод", onBack = { nav.popBackStack() })
        ScreenColumn {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                Box(
                    Modifier.size(96.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primary).clickable { listen() },
                    contentAlignment = Alignment.Center,
                ) { Icon(painterResource(R.drawable.ic_mic), "Говорить", tint = MaterialTheme.colorScheme.onPrimary, modifier = Modifier.size(44.dp)) }
            }
            Muted(
                if (speechUnavailable) "Системное распознавание речи недоступно на этом телефоне — используйте текст."
                else "Например: «Сегодня плохо спал, настроение четыре из десяти, нужно отправить коммерческое предложение и позвонить клиенту».",
            )
            OutlinedTextField(
                value = text, onValueChange = { text = it; parsed = null },
                label = { Text("Текст (можно исправить или ввести вручную)") }, modifier = Modifier.fillMaxWidth(), minLines = 3,
            )
            Safety.checkText(text)?.let { SafetyBanner(it) }
            if (parsed == null) {
                PrimaryButton("Разобрать", enabled = text.isNotBlank()) {
                    val p = VoiceParser.parse(text); parsed = p; accepted.clear(); accepted.addAll(p.tasks)
                }
            }
            parsed?.let { p ->
                LifeCard {
                    Overline("Проверьте, что распознано")
                    Spacer(Modifier.height(6.dp))
                    val metrics = listOfNotNull(
                        p.sleepHours?.let { "Сон: %.1f ч".format(it) },
                        p.sleepQuality?.let { "Качество сна: $it/10" },
                        p.mood?.let { "Настроение: $it/10" },
                        p.energy?.let { "Энергия: $it/10" },
                        p.stress?.let { "Стресс: $it/10" },
                        p.focus?.let { "Фокус: $it/10" },
                        p.craving?.let { "Тяга: $it/10" },
                    )
                    if (metrics.isEmpty()) Muted("Показатели не найдены.") else metrics.forEach { Text("• $it") }
                    Spacer(Modifier.height(8.dp))
                    Overline("Задачи на сегодня")
                    if (p.tasks.isEmpty()) Muted("Задачи не найдены (используйте слова «нужно», «надо»).")
                    p.tasks.forEach { t -> CheckRow(t, t in accepted) { on -> if (on) accepted.add(t) else accepted.remove(t) } }
                    CheckRow("Сохранить текст в дневник", saveJournal) { saveJournal = it }
                    Text("Показатели запишутся в сегодняшний опрос.", style = MaterialTheme.typography.bodySmall, color = c.muted)
                }
                PrimaryButton("Подтвердить и сохранить") {
                    vm.launch {
                        vm.repo.applyParsed(p, accepted.toList(), saveJournal)
                        vm.toast("Сохранено. План обновлён с учётом новых данных.")
                        nav.navigate("plan") { popUpTo("today") }
                    }
                }
                GhostButton("Отменить", Modifier.fillMaxWidth()) { parsed = null }
            }
        }
    }
}
