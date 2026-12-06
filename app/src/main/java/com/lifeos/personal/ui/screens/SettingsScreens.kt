package com.lifeos.personal.ui.screens

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.PermissionController
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.lifeos.personal.BuildConfig
import com.lifeos.personal.ai.AiMessage
import com.lifeos.personal.ai.AiProtocol
import com.lifeos.personal.ai.AiProvider
import com.lifeos.personal.data.db.HealthMetric
import com.lifeos.personal.data.prefs.AppSettings
import com.lifeos.personal.data.prefs.DataCategory
import com.lifeos.personal.data.prefs.ReminderType
import com.lifeos.personal.domain.Days
import com.lifeos.personal.health.HcStatus
import com.lifeos.personal.health.MetricTypes
import com.lifeos.personal.notify.Notifier
import com.lifeos.personal.security.KeyManager
import com.lifeos.personal.ui.LifeViewModel
import com.lifeos.personal.ui.components.GhostButton
import com.lifeos.personal.ui.components.LifeCard
import com.lifeos.personal.ui.components.LifeTopBar
import com.lifeos.personal.ui.components.Muted
import com.lifeos.personal.ui.components.Overline
import com.lifeos.personal.ui.components.PrimaryButton
import com.lifeos.personal.ui.theme.LocalLifeColors
import kotlinx.coroutines.launch
import java.time.LocalDate

@Composable
fun MenuScreen(vm: LifeViewModel, nav: NavHostController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val items = listOf(
        Triple("Состояние", "Готовность, сон, тело", "state"),
        Triple("Аналитика", "Графики, закономерности, сводки", "analytics"),
        Triple("Восстановление", if (settings?.recoveryEnabled == true) "Трекер включён" else "Трекер выключен", "recovery"),
        Triple("Цели", "Горизонты и прогресс", "goals"),
        Triple("ИИ-ассистент", "Вопросы, советы, анализ", "assistant"),
        Triple("Память", "Что приложение знает о вас", "memory"),
        Triple("Здоровье", "Health Connect и ручной ввод", "health"),
        Triple("Поиск", "По всей истории", "search"),
        Triple("Профиль и настройки", "ИИ, уведомления, безопасность, данные", "settings"),
    )
    Column(Modifier.fillMaxSize()) {
        Text("Ещё", style = MaterialTheme.typography.headlineMedium, modifier = Modifier.padding(start = 20.dp, top = 48.dp, bottom = 8.dp))
        ScreenColumn {
            items.forEach { (t, sub, route) ->
                LifeCard(onClick = { nav.navigate(route) }, padding = androidx.compose.foundation.layout.PaddingValues(horizontal = 18.dp, vertical = 14.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(t, style = MaterialTheme.typography.titleMedium)
                            Muted(sub)
                        }
                        Text("›", style = MaterialTheme.typography.headlineSmall, color = LocalLifeColors.current.muted)
                    }
                }
            }
        }
    }
}

@Composable
private fun SwitchRow(title: String, checked: Boolean, subtitle: String? = null, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title)
            if (subtitle != null) Muted(subtitle)
        }
        Switch(checked = checked, onCheckedChange = onChange, enabled = enabled)
    }
}

@Composable
private fun TimeStepper(label: String, minutes: Int, step: Int = 15, onChange: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, modifier = Modifier.weight(1f))
        TextButton(onClick = { onChange((minutes - step + 1440) % 1440) }) { Text("−") }
        Text(Days.hm(minutes), fontWeight = FontWeight.SemiBold)
        TextButton(onClick = { onChange((minutes + step) % 1440) }) { Text("+") }
    }
}

@Composable
fun SettingsScreen(vm: LifeViewModel, nav: NavHostController, canUseBiometric: () -> Boolean, onBiometricEnabled: () -> Unit) {
    val settingsState by vm.settings.collectAsStateWithLifecycle()
    val s = settingsState ?: return
    val ctx = LocalContext.current
    val c = LocalLifeColors.current
    fun update(reschedule: Boolean = false, t: (AppSettings) -> AppSettings) = vm.updateSettings(reschedule, t)

    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Профиль и настройки", onBack = { nav.popBackStack() })
        ScreenColumn {
            // ---- Профиль ----
            LifeCard {
                Overline("Профиль")
                var name by remember { mutableStateOf(s.userName) }
                OutlinedTextField(name, { name = it }, label = { Text("Имя") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                TextButton(enabled = name != s.userName, onClick = { update { it.copy(userName = name.trim()) } }) { Text("Сохранить имя") }
            }
            // ---- Вид ----
            LifeCard {
                Overline("Тема")
                Row(Modifier.horizontalScrollRow(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("DARK" to "Тёмная", "LIGHT" to "Светлая", "SYSTEM" to "Системная").forEach { (k, v) ->
                        FilterChip(s.theme == k, { update { it.copy(theme = k) } }, { Text(v) })
                    }
                }
                Muted("Размер шрифта следует системной настройке Android.")
            }
            // ---- Безопасность ----
            LifeCard {
                Overline("Безопасность")
                val bioAvailable = remember { canUseBiometric() }
                SwitchRow("Блокировка отпечатком / PIN", s.biometricLock,
                    if (bioAvailable) "Запрос при запуске и после 30 с в фоне" else "На телефоне не настроена блокировка экрана",
                    enabled = bioAvailable || s.biometricLock) { on ->
                    update { it.copy(biometricLock = on) }
                    if (on) onBiometricEnabled()
                }
                SwitchRow("Скрывать содержимое в списке приложений", s.secureScreen, "Также запрещает скриншоты экрана LIFE OS") { on -> update { it.copy(secureScreen = on) } }
            }
            // ---- День ----
            LifeCard {
                Overline("Рабочий день")
                TimeStepper("Начало", s.dayStartMin) { v -> update { it.copy(dayStartMin = v) } }
                TimeStepper("Конец", s.dayEndMin) { v -> update { it.copy(dayEndMin = v) } }
                TimeStepper("Обед", s.lunchMin) { v -> update { it.copy(lunchMin = v) } }
            }
            // ---- Уведомления ----
            LifeCard {
                Overline("Уведомления")
                if (!Notifier.canNotify(ctx)) {
                    Text("Уведомления запрещены в системе.", color = c.warning)
                    TextButton(onClick = {
                        ctx.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, ctx.packageName))
                    }) { Text("Открыть настройки уведомлений") }
                }
                ReminderType.entries.forEach { t ->
                    SwitchRow(t.title, s.reminderOn[t] == true) { on -> update(true) { it.copy(reminderOn = it.reminderOn + (t to on)) } }
                    if (s.reminderOn[t] == true && t != ReminderType.TASK_START) {
                        TimeStepper("   время", s.reminderTime[t] ?: t.defaultMin) { v -> update(true) { it.copy(reminderTime = it.reminderTime + (t to v)) } }
                    }
                }
                Spacer(Modifier.height(6.dp))
                Overline("Тихие часы")
                TimeStepper("С", s.quietStartMin) { v -> update { it.copy(quietStartMin = v) } }
                TimeStepper("До", s.quietEndMin) { v -> update { it.copy(quietEndMin = v) } }
                Muted("На заблокированном экране показывается только «LIFE OS — новое напоминание». Android может доставлять напоминания с задержкой из-за экономии батареи.")
            }
            AiSettingsCard(vm, s)
            // ---- Здоровье / виджеты / восстановление ----
            LifeCard {
                Overline("Интеграции")
                TextButton(onClick = { nav.navigate("health") }) { Text("Health Connect и ручной ввод →") }
                TextButton(onClick = { nav.navigate("recovery") }) { Text("Трекер восстановления →") }
                SwitchRow("Показывать названия задач в виджетах", s.widgetShowTasks, "Виджет виден на рабочем столе без разблокировки приложения") { on ->
                    update { it.copy(widgetShowTasks = on) }
                    com.lifeos.personal.widget.WidgetUpdater.updateAll(ctx)
                }
            }
            DataCard(vm)
            LifeCard {
                Overline("О приложении")
                Text("LIFE OS ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
                Muted("Не является медицинским диагностическим инструментом. Без рекламы и скрытой аналитики. Все данные — на устройстве.")
                TextButton(onClick = { nav.navigate("privacy") }) { Text("Политика конфиденциальности") }
            }
        }
    }
}

@Composable
private fun AiSettingsCard(vm: LifeViewModel, s: AppSettings) {
    val ctx = LocalContext.current
    val c = LocalLifeColors.current
    val scope = rememberCoroutineScope()
    val provider = AiProvider.entries.firstOrNull { it.name == s.aiProvider } ?: AiProvider.LOCAL
    var model by remember(s.aiProvider) { mutableStateOf(s.aiModel) }
    var baseUrl by remember(s.aiProvider) { mutableStateOf(s.aiBaseUrl) }
    var key by remember(s.aiProvider) { mutableStateOf("") }
    var hasKey by remember(s.aiProvider) { mutableStateOf(KeyManager.hasSecret(ctx, vm.repo.ai.keyName(provider))) }
    var budget by remember { mutableStateOf(s.monthlyBudgetEur.toString()) }
    var price by remember { mutableStateOf(s.pricePerMTokensEur.toString()) }
    var askConsent by remember { mutableStateOf(false) }
    var askSensitive by remember { mutableStateOf<DataCategory?>(null) }
    var testResult by remember { mutableStateOf("") }

    LifeCard {
        Overline("Искусственный интеллект")
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            AiProvider.entries.forEach { p ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    FilterChip(provider == p, { vm.updateSettings { it.copy(aiProvider = p.name, aiModel = "") } }, { Text(p.title) })
                }
            }
        }
        Muted(provider.note)
        if (provider != AiProvider.LOCAL) {
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(model, { model = it }, label = { Text("Модель (пусто — ${provider.defaultModel})") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            if (provider == AiProvider.COMPATIBLE) {
                OutlinedTextField(baseUrl, { baseUrl = it }, label = { Text("Адрес API, напр. http://192.168.1.10:11434/v1") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                if (baseUrl.isNotBlank() && !AiProtocol.isAllowedBaseUrl(baseUrl)) Text("http:// разрешён только для адресов домашней сети; для интернета нужен https://", color = c.warning)
            }
            OutlinedTextField(
                key, { key = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                label = { Text(if (hasKey) "API-ключ сохранён (введите новый, чтобы заменить)" else "Ваш API-ключ" + if (provider.needsKey) "" else " (необязательно)") },
                visualTransformation = PasswordVisualTransformation(),
            )
            Row {
                TextButton(onClick = {
                    if (key.isNotBlank()) { KeyManager.putSecret(ctx, vm.repo.ai.keyName(provider), key); key = ""; hasKey = true }
                    vm.updateSettings { it.copy(aiModel = model.trim(), aiBaseUrl = baseUrl.trim()) }
                    vm.toast("Настройки ИИ сохранены")
                }) { Text("Сохранить") }
                if (hasKey) TextButton(onClick = { KeyManager.putSecret(ctx, vm.repo.ai.keyName(provider), null); hasKey = false }) { Text("Удалить ключ") }
            }
            Muted("Ключ хранится только на телефоне, зашифрован ключом Android Keystore. В APK нет ключей разработчика.")
            Spacer(Modifier.height(8.dp))
            SwitchRow("Согласие на облачную обработку", s.cloudConsent, "Без него запросы не уходят в интернет") { on ->
                if (on) askConsent = true else vm.updateSettings { it.copy(cloudConsent = false) }
            }
            Overline("Какие данные можно отправлять")
            DataCategory.entries.forEach { cat ->
                CheckRow(cat.title + if (cat.sensitive) " · чувствительное" else "", cat in s.allowedCategories) { on ->
                    if (on && cat.sensitive) askSensitive = cat
                    else vm.updateSettings { it.copy(allowedCategories = if (on) it.allowedCategories + cat else it.allowedCategories - cat) }
                }
            }
            SwitchRow("Я использую бесплатный тариф", s.freeTier, "Тогда дневник, здоровье и восстановление не отправляются") { on -> vm.updateSettings { it.copy(freeTier = on) } }
            if (s.freeTier) SwitchRow("Всё равно разрешить личные записи на бесплатном тарифе", s.sensitiveOnFreeTierConsent, "Явное согласие; учитывайте условия провайдера") { on ->
                vm.updateSettings { it.copy(sensitiveOnFreeTierConsent = on) }
            }
            Spacer(Modifier.height(8.dp))
            Overline("Лимит расходов")
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(budget, { budget = it }, label = { Text("€ в месяц (0 — без лимита)") }, singleLine = true, modifier = Modifier.weight(1f),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
                OutlinedTextField(price, { price = it }, label = { Text("€ за 1 млн токенов") }, singleLine = true, modifier = Modifier.weight(1f),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
            }
            TextButton(onClick = {
                val b = budget.replace(',', '.').toFloatOrNull(); val p = price.replace(',', '.').toFloatOrNull()
                if (b != null && p != null) vm.updateSettings { it.copy(monthlyBudgetEur = b, pricePerMTokensEur = p) } else vm.toast("Введите числа")
            }) { Text("Применить лимит") }
            Muted("Израсходовано в этом месяце: ${s.tokensThisMonth} токенов ≈ %.2f € (оценка по вашей цене за токен).".format(vm.repo.ai.estimatedSpendEur(s)))
            Spacer(Modifier.height(6.dp))
            GhostButton("Проверить подключение") {
                testResult = "Проверяю…"
                scope.launch {
                    val (reply, reason) = vm.repo.ai.complete("Отвечай одним словом.", listOf(AiMessage("user", "Скажи: работает")))
                    testResult = if (reply != null) "Ответ модели: ${reply.text.take(60)}" else "Не удалось: $reason. Будет использоваться локальный алгоритм."
                }
            }
            if (testResult.isNotBlank()) Muted(testResult)
        }
    }

    if (askConsent) AlertDialog(
        onDismissRequest = { askConsent = false },
        title = { Text("Облачная обработка") },
        text = {
            Text("При запросе к ИИ на серверы выбранного провайдера (${provider.title}) будет отправлен короткий контекст " +
                "только из разрешённых категорий — не вся база. Провайдер обрабатывает данные по своим условиям. " +
                "Отключить можно в любой момент.")
        },
        confirmButton = { TextButton(onClick = { vm.updateSettings { it.copy(cloudConsent = true) }; askConsent = false }) { Text("Согласен") } },
        dismissButton = { TextButton(onClick = { askConsent = false }) { Text("Отмена") } },
    )
    askSensitive?.let { cat ->
        AlertDialog(
            onDismissRequest = { askSensitive = null },
            title = { Text("Чувствительные данные") },
            text = { Text("«${cat.title}» может содержать медицинскую и психологическую информацию. Разрешить отправлять её облачному ИИ?") },
            confirmButton = { TextButton(onClick = { vm.updateSettings { it.copy(allowedCategories = it.allowedCategories + cat) }; askSensitive = null }) { Text("Разрешить") } },
            dismissButton = { TextButton(onClick = { askSensitive = null }) { Text("Нет") } },
        )
    }
}

@Composable
private fun DataCard(vm: LifeViewModel) {
    val ctx = LocalContext.current
    val c = LocalLifeColors.current
    var password by rememberSaveable { mutableStateOf("") }
    var includePhotos by rememberSaveable { mutableStateOf(true) }
    var pendingImport by remember { mutableStateOf<Uri?>(null) }
    var importPassword by remember { mutableStateOf("") }
    var wipeStep by remember { mutableStateOf(0) }
    var wipeText by remember { mutableStateOf("") }

    val exportLauncher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri ->
        if (uri != null) vm.launch {
            vm.busy = true
            val st = vm.backup.export(uri, password, includePhotos)
            vm.busy = false
            vm.toast("Копия сохранена: ${st.checkIns} дней, ${st.journal} записей, ${st.tasks} задач, ${st.photos} фото")
        }
    }
    val importLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> if (uri != null) pendingImport = uri }

    LifeCard {
        Overline("Резервная копия и данные")
        Muted("Копия — один зашифрованный файл (AES-256, ваш пароль). Сохраните его в надёжное место: Google Диск, компьютер, флешка. Без пароля восстановить нельзя.")
        OutlinedTextField(password, { password = it }, label = { Text("Пароль копии (мин. 8 символов)") }, singleLine = true,
            visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
        CheckRow("Включить фотографии", includePhotos) { includePhotos = it }
        PrimaryButton(if (vm.busy) "Сохраняю…" else "Экспорт резервной копии", enabled = password.length >= 8 && !vm.busy) {
            exportLauncher.launch("lifeos-backup-${LocalDate.now()}.lifeos")
        }
        Spacer(Modifier.height(8.dp))
        GhostButton("Импорт из резервной копии", Modifier.fillMaxWidth()) { importLauncher.launch(arrayOf("*/*")) }
        GhostButton("Экспорт дневника текстом", Modifier.fillMaxWidth()) {
            vm.launch {
                val text = vm.backup.plainTextExport()
                val send = Intent(Intent.ACTION_SEND).apply { type = "text/plain"; putExtra(Intent.EXTRA_TEXT, text) }
                ctx.startActivity(Intent.createChooser(send, "Экспорт дневника (без шифрования)"))
            }
        }
        Spacer(Modifier.height(8.dp))
        TextButton(onClick = { wipeStep = 1 }) { Text("Удалить все данные", color = c.danger) }
    }

    pendingImport?.let { uri ->
        AlertDialog(
            onDismissRequest = { pendingImport = null },
            title = { Text("Восстановить из копии?") },
            text = {
                Column {
                    Text("Текущие данные на телефоне будут заменены данными из копии.")
                    OutlinedTextField(importPassword, { importPassword = it }, label = { Text("Пароль копии") }, singleLine = true,
                        visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                TextButton(enabled = importPassword.isNotEmpty(), onClick = {
                    val pw = importPassword
                    pendingImport = null; importPassword = ""
                    vm.launch {
                        vm.busy = true
                        try {
                            val st = vm.backup.import(uri, pw)
                            vm.toast("Восстановлено: ${st.checkIns} дней, ${st.journal} записей, ${st.tasks} задач, ${st.photos} фото")
                        } finally { vm.busy = false }
                    }
                }) { Text("Восстановить") }
            },
            dismissButton = { TextButton(onClick = { pendingImport = null }) { Text("Отмена") } },
        )
    }
    if (wipeStep == 1) AlertDialog(
        onDismissRequest = { wipeStep = 0 },
        title = { Text("Удалить всё?") },
        text = {
            Column {
                Text("Будут удалены все опросы, задачи, дневник, фото, память, настройки и API-ключи. Это необратимо. Для подтверждения введите УДАЛИТЬ.")
                OutlinedTextField(wipeText, { wipeText = it }, singleLine = true, modifier = Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            TextButton(enabled = wipeText.trim() == "УДАЛИТЬ", onClick = {
                wipeStep = 0; wipeText = ""
                vm.launch { vm.repo.wipeEverything() }
            }) { Text("Удалить навсегда", color = c.danger) }
        },
        dismissButton = { TextButton(onClick = { wipeStep = 0 }) { Text("Отмена") } },
    )
}

@Composable
fun HealthScreen(vm: LifeViewModel, nav: NavHostController) {
    val ctx = LocalContext.current
    val status = remember { vm.health.status() }
    var granted by remember { mutableStateOf<Set<String>>(emptySet()) }
    var refresh by remember { mutableStateOf(0) }
    var syncing by remember { mutableStateOf(false) }
    var manualType by remember { mutableStateOf<String?>(null) }
    val today = Days.today()
    val todayMetrics by vm.repo.healthFor(today).collectAsStateWithLifecycle(emptyList())
    val week by produceState(emptyList<HealthMetric>(), refresh, todayMetrics) { value = vm.repo.db.health().since(Days.daysAgo(6)) }

    val permLauncher = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { result ->
        granted = result
        vm.updateSettings { it.copy(healthConnectEnabled = result.isNotEmpty()) }
        refresh++
    }
    LaunchedEffect(refresh) {
        granted = vm.health.granted()
        if (granted.isNotEmpty()) {
            syncing = true
            runCatching { vm.health.sync(7) }
            syncing = false
        }
    }

    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Здоровье", onBack = { nav.popBackStack() })
        ScreenColumn {
            LifeCard {
                Overline("Health Connect")
                when (status) {
                    HcStatus.AVAILABLE -> {
                        Text(if (granted.isEmpty()) "Доступ не выдан" else "Доступ выдан: ${granted.size} из ${vm.health.permissions.size} типов данных")
                        Muted("Только чтение: шаги, сон, пульс, пульс в покое, HRV, вес, тренировки, активность, расход энергии.")
                        Spacer(Modifier.height(8.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            PrimaryButton(if (granted.isEmpty()) "Подключить" else "Изменить доступ", Modifier.weight(1f)) { permLauncher.launch(vm.health.permissions) }
                            if (granted.isNotEmpty()) GhostButton(if (syncing) "…" else "Обновить", Modifier.weight(1f).height(54.dp)) { refresh++ }
                        }
                    }
                    HcStatus.NEEDS_UPDATE -> {
                        Text("Нужно установить или обновить Health Connect.")
                        TextButton(onClick = {
                            val uri = Uri.parse("market://details?id=com.google.android.apps.healthdata&url=healthconnect%3A%2F%2Fonboarding")
                            runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, uri).setPackage("com.android.vending")) }
                        }) { Text("Открыть Google Play") }
                    }
                    HcStatus.UNAVAILABLE -> Muted("Health Connect недоступен на этом устройстве. Используйте ручной ввод.")
                }
            }
            LifeCard {
                Overline("Сегодня")
                if (todayMetrics.isEmpty()) Muted("Данных нет. Показатели не подставляются автоматически — только реальные значения.")
                todayMetrics.forEach { m ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(MetricTypes.titles[m.type] ?: m.type, modifier = Modifier.weight(1f))
                        Text((if (m.value >= 100) "%.0f" else "%.1f").format(m.value), fontWeight = FontWeight.SemiBold)
                        Spacer(Modifier.width(8.dp))
                        Muted(if (m.source == "MANUAL") "вручную" else "HC")
                        if (m.source == "MANUAL") TextButton(onClick = { vm.launch { vm.repo.deleteMetric(m.date, m.type) } }) { Text("×") }
                    }
                }
                Spacer(Modifier.height(8.dp))
                Overline("Ввести вручную")
                Row(Modifier.horizontalScrollRow(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    MetricTypes.titles.forEach { (k, v) -> FilterChip(false, { manualType = k }, { Text(v) }) }
                }
            }
            if (week.isNotEmpty()) LifeCard {
                Overline("Последние 7 дней")
                week.groupBy { it.date }.toSortedMap().forEach { (d, list) ->
                    Text(Days.short(d), fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 6.dp))
                    Muted(list.joinToString(" · ") { "${MetricTypes.titles[it.type] ?: it.type}: ${(if (it.value >= 100) "%.0f" else "%.1f").format(it.value)}" })
                }
            }
        }
    }

    manualType?.let { type ->
        var value by remember(type) { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { manualType = null },
            title = { Text(MetricTypes.titles[type] ?: type) },
            text = {
                OutlinedTextField(value, { value = it }, label = { Text("Значение за сегодня") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
            },
            confirmButton = {
                TextButton(onClick = {
                    val v = value.replace(',', '.').toDoubleOrNull()
                    if (v != null) vm.launch { vm.repo.saveMetric(HealthMetric(today, type, v, "MANUAL")) }
                    manualType = null
                }) { Text("Сохранить") }
            },
            dismissButton = { TextButton(onClick = { manualType = null }) { Text("Отмена") } },
        )
    }
}

@Composable
fun PrivacyScreen(nav: NavHostController) {
    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Конфиденциальность", onBack = { if (!nav.popBackStack()) nav.navigate("today") })
        ScreenColumn {
            Text(
                """
LIFE OS — личное приложение без серверной части.

• Где хранятся данные. Только на этом устройстве, в базе, зашифрованной SQLCipher. Ключ шифрования хранится в Android Keystore. Фотографии зашифрованы и не попадают в галерею.

• Системные резервные копии. Данные исключены из облачных резервных копий Android и переноса на другое устройство. Перенос — только через ручной зашифрованный файл.

• Health Connect. Приложение только читает шаги, сон, пульс, пульс в покое, HRV, вес, тренировки, активность и расход энергии — чтобы показывать состояние и строить план дня. Данные Health Connect не передаются третьим лицам; в облачный ИИ они уходят, только если вы отдельно разрешили категорию «Здоровье».

• Облачный ИИ. Выключен по умолчанию. При подключении используется ваш личный ключ; отправляется короткий контекст только из разрешённых категорий. Провайдер обрабатывает его по своим условиям.

• Нет рекламы, трекеров, аналитики и сбора логов с личными данными.

• Удаление. «Настройки → Удалить все данные» стирает всё. Удаление приложения также удаляет все данные.

LIFE OS не является медицинским изделием и не ставит диагнозы.
                """.trimIndent(),
            )
        }
    }
}
