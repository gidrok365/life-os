package com.lifeos.personal.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.lifeos.personal.R
import com.lifeos.personal.data.prefs.AppSettings
import com.lifeos.personal.ui.components.Muted
import com.lifeos.personal.ui.components.PrimaryButton
import com.lifeos.personal.ui.screens.AnalyticsScreen
import com.lifeos.personal.ui.screens.AssistantScreen
import com.lifeos.personal.ui.screens.CameraScreen
import com.lifeos.personal.ui.screens.EveningScreen
import com.lifeos.personal.ui.screens.GoalsScreen
import com.lifeos.personal.ui.screens.HealthScreen
import com.lifeos.personal.ui.screens.JournalEditorScreen
import com.lifeos.personal.ui.screens.JournalScreen
import com.lifeos.personal.ui.screens.MemoryScreen
import com.lifeos.personal.ui.screens.MenuScreen
import com.lifeos.personal.ui.screens.MorningScreen
import com.lifeos.personal.ui.screens.PhotoViewScreen
import com.lifeos.personal.ui.screens.PlanScreen
import com.lifeos.personal.ui.screens.PrivacyScreen
import com.lifeos.personal.ui.screens.RecoveryScreen
import com.lifeos.personal.ui.screens.SearchScreen
import com.lifeos.personal.ui.screens.SettingsScreen
import com.lifeos.personal.ui.screens.ShareReceiveScreen
import com.lifeos.personal.ui.screens.StateScreen
import com.lifeos.personal.ui.screens.TodayScreen
import com.lifeos.personal.ui.screens.VoiceScreen
import com.lifeos.personal.ui.theme.LocalLifeColors

private val tabRoutes = setOf("today", "plan", "journal", "menu")

@Composable
fun SplashBlank() {
    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background))
}

@Composable
fun LockScreen(onUnlock: () -> Unit) {
    Column(
        Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).padding(32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Icon(Icons.Filled.Lock, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(48.dp))
        Spacer(Modifier.height(16.dp))
        Text("LIFE OS заблокирован", style = MaterialTheme.typography.headlineSmall)
        Spacer(Modifier.height(8.dp))
        Muted("Данные зашифрованы на устройстве", textAlign = TextAlign.Center)
        Spacer(Modifier.height(32.dp))
        PrimaryButton("Разблокировать", onClick = onUnlock)
    }
}

@Composable
fun AppRoot(
    vm: LifeViewModel,
    settings: AppSettings,
    pendingRoute: String?,
    onRouteConsumed: () -> Unit,
    canUseBiometric: () -> Boolean,
    onBiometricEnabled: () -> Unit,
) {
    if (!settings.onboardingDone) {
        OnboardingScreen(vm)
        return
    }
    val nav = rememberNavController()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(Unit) { vm.messages.collect { snackbar.showSnackbar(it) } }
    LaunchedEffect(pendingRoute) {
        val r = pendingRoute ?: return@LaunchedEffect
        runCatching { nav.navigate(r) { launchSingleTop = true } }
        onRouteConsumed()
    }
    val notifLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { }
    LaunchedEffect(Unit) {
        if (Build.VERSION.SDK_INT >= 33) notifLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    val backStack by nav.currentBackStackEntryAsState()
    val route = backStack?.destination?.route?.substringBefore("?")
    val showBar = route in tabRoutes

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        snackbarHost = { SnackbarHost(snackbar) },
        bottomBar = { if (showBar) BottomBar(nav, route) },
    ) { padding ->
        NavHost(
            navController = nav,
            startDestination = "today",
            modifier = Modifier.padding(padding),
            enterTransition = { fadeIn() },
            exitTransition = { fadeOut() },
        ) {
            composable("today") { TodayScreen(vm, nav) }
            composable("morning") { MorningScreen(vm, nav) }
            composable("evening") { EveningScreen(vm, nav) }
            composable("state") { StateScreen(vm, nav) }
            composable(
                "plan?add={add}",
                arguments = listOf(navArgument("add") { type = NavType.StringType; nullable = true; defaultValue = null }),
            ) { e -> PlanScreen(vm, nav, openAdd = e.arguments?.getString("add") == "1") }
            composable("journal") { JournalScreen(vm, nav) }
            composable("journal_new") { JournalEditorScreen(vm, nav) }
            composable("analytics") { AnalyticsScreen(vm, nav) }
            composable("recovery") { RecoveryScreen(vm, nav) }
            composable("goals") { GoalsScreen(vm, nav) }
            composable("assistant") { AssistantScreen(vm, nav) }
            composable("memory") { MemoryScreen(vm, nav) }
            composable("search") { SearchScreen(vm, nav) }
            composable("voice") { VoiceScreen(vm, nav) }
            composable("camera") { CameraScreen(vm, nav) }
            composable("photo/{id}", arguments = listOf(navArgument("id") { type = NavType.LongType })) { e ->
                PhotoViewScreen(vm, nav, e.arguments?.getLong("id") ?: 0L)
            }
            composable("share") { ShareReceiveScreen(vm, nav) }
            composable("health") { HealthScreen(vm, nav) }
            composable("menu") { MenuScreen(vm, nav) }
            composable("settings") { SettingsScreen(vm, nav, canUseBiometric, onBiometricEnabled) }
            composable("privacy") { PrivacyScreen(nav) }
        }
    }
}

@Composable
private fun BottomBar(nav: NavHostController, current: String?) {
    Surface(color = MaterialTheme.colorScheme.background) {
        Row(
            Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            BarItem("Сегодня", Icons.Filled.Home, current == "today", Modifier.weight(1f)) { nav.goTab("today") }
            BarItem("План", Icons.Filled.DateRange, current == "plan", Modifier.weight(1f)) { nav.goTab("plan") }
            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                Box(
                    Modifier.size(58.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primary)
                        .clickable { nav.navigate("voice") },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(painterResource(R.drawable.ic_mic), contentDescription = "Голосовой ввод", tint = MaterialTheme.colorScheme.onPrimary, modifier = Modifier.size(28.dp))
                }
            }
            BarItem("Дневник", Icons.Filled.Edit, current == "journal", Modifier.weight(1f)) { nav.goTab("journal") }
            BarItem("Ещё", Icons.Filled.Menu, current == "menu", Modifier.weight(1f)) { nav.goTab("menu") }
        }
    }
}

private fun NavHostController.goTab(route: String) {
    navigate(route) {
        popUpTo("today") { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

@Composable
private fun BarItem(label: String, icon: ImageVector, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val color = if (selected) MaterialTheme.colorScheme.primary else LocalLifeColors.current.muted
    Column(
        modifier.clip(MaterialTheme.shapes.medium).clickable(onClick = onClick).padding(vertical = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(icon, contentDescription = label, tint = color, modifier = Modifier.size(22.dp))
        Spacer(Modifier.height(3.dp))
        Text(label, style = MaterialTheme.typography.labelSmall, color = color)
    }
}

@Composable
fun OnboardingScreen(vm: LifeViewModel) {
    var name by rememberSaveable { mutableStateOf("") }
    var accepted by rememberSaveable { mutableStateOf(false) }
    Column(
        Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).statusBarsPadding().navigationBarsPadding()
            .verticalScroll(rememberScrollState()).padding(24.dp),
    ) {
        Spacer(Modifier.height(32.dp))
        Text("LIFE OS", style = MaterialTheme.typography.displaySmall, color = MaterialTheme.colorScheme.primary)
        Spacer(Modifier.height(8.dp))
        Text("Личная операционная система дня", style = MaterialTheme.typography.titleLarge)
        Spacer(Modifier.height(24.dp))
        Muted("• Все данные хранятся только на этом телефоне в зашифрованной базе.\n" +
            "• Без рекламы, без скрытой аналитики, без аккаунтов.\n" +
            "• Облачный ИИ выключен, пока вы сами его не подключите и не выберете, какие данные ему можно видеть.\n" +
            "• Резервная копия — вручную, в зашифрованный файл.")
        Spacer(Modifier.height(24.dp))
        OutlinedTextField(
            value = name, onValueChange = { name = it }, label = { Text("Как к вам обращаться") },
            singleLine = true, modifier = Modifier.fillMaxWidth(),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words),
        )
        Spacer(Modifier.height(24.dp))
        Surface(color = MaterialTheme.colorScheme.surface, shape = MaterialTheme.shapes.large) {
            Row(Modifier.padding(12.dp).clickable { accepted = !accepted }, verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked = accepted, onCheckedChange = { accepted = it })
                Text(
                    "Понимаю: LIFE OS не является медицинским диагностическим инструментом. " +
                        "При опасных симптомах, мыслях о самоповреждении или тяжёлой абстиненции нужно сразу обращаться за медицинской помощью (112).",
                    style = MaterialTheme.typography.bodyMedium,
                )
            }
        }
        Spacer(Modifier.height(24.dp))
        PrimaryButton("Начать", enabled = accepted) {
            vm.updateSettings(rescheduleReminders = true) { it.copy(onboardingDone = true, userName = name.trim()) }
        }
    }
}
