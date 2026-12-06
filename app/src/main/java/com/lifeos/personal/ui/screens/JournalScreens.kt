package com.lifeos.personal.ui.screens

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.lifeos.personal.R
import com.lifeos.personal.data.db.JournalEntry
import com.lifeos.personal.data.db.PhotoEntry
import com.lifeos.personal.domain.Days
import com.lifeos.personal.domain.Safety
import com.lifeos.personal.ui.LifeViewModel
import com.lifeos.personal.ui.components.GhostButton
import com.lifeos.personal.ui.components.LifeCard
import com.lifeos.personal.ui.components.LifeTopBar
import com.lifeos.personal.ui.components.Muted
import com.lifeos.personal.ui.components.Overline
import com.lifeos.personal.ui.components.PrimaryButton
import com.lifeos.personal.ui.components.SafetyBanner
import com.lifeos.personal.ui.components.ScaleSlider
import com.lifeos.personal.ui.theme.LocalLifeColors
import java.text.SimpleDateFormat
import java.util.Date

private val timeFmt = SimpleDateFormat("HH:mm", Days.RU)

@Composable
fun JournalScreen(vm: LifeViewModel, nav: NavHostController) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 48.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Дневник", style = MaterialTheme.typography.headlineMedium, modifier = Modifier.weight(1f))
            IconButton(onClick = { nav.navigate("search") }) { Icon(Icons.Filled.Search, "Поиск по истории") }
        }
        TabRow(selectedTabIndex = tab, containerColor = MaterialTheme.colorScheme.background) {
            Tab(selected = tab == 0, onClick = { tab = 0 }, text = { Text("Записи") })
            Tab(selected = tab == 1, onClick = { tab = 1 }, text = { Text("Фото") })
        }
        if (tab == 0) JournalList(vm, nav) else PhotoGrid(vm, nav)
    }
}

@Composable
private fun JournalList(vm: LifeViewModel, nav: NavHostController) {
    val entries by vm.repo.journal().collectAsStateWithLifecycle(emptyList())
    val ctx = LocalContext.current
    var toDelete by remember { mutableStateOf<JournalEntry?>(null) }
    val c = LocalLifeColors.current
    LazyColumn(
        Modifier.fillMaxSize().padding(horizontal = 20.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        item {
            Spacer(Modifier.height(8.dp))
            PrimaryButton("Новая запись") { nav.navigate("journal_new") }
        }
        if (entries.isEmpty()) item { Muted("Записей пока нет. Пишите коротко — даже одна строка в день даёт материал для анализа.") }
        var lastDate = ""
        entries.forEach { e ->
            if (e.date != lastDate) {
                lastDate = e.date
                item(key = "h_${e.date}") { Overline(Days.pretty(e.date), modifier = Modifier.padding(top = 8.dp)) }
            }
            item(key = e.id) {
                LifeCard {
                    Text(e.text)
                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        val src = when (e.source) { "VOICE" -> "голос"; "SHARE" -> "из другого приложения"; else -> "" }
                        Muted(listOfNotNull(timeFmt.format(Date(e.createdAt)), e.mood?.let { "настроение $it" }, src.ifBlank { null }).joinToString(" · "), Modifier.weight(1f))
                        IconButton(onClick = {
                            val send = Intent(Intent.ACTION_SEND).apply { type = "text/plain"; putExtra(Intent.EXTRA_TEXT, e.text) }
                            ctx.startActivity(Intent.createChooser(send, "Поделиться записью"))
                        }) { Icon(Icons.Filled.Share, "Поделиться", tint = c.muted) }
                        IconButton(onClick = { toDelete = e }) { Icon(Icons.Filled.Delete, "Удалить", tint = c.muted) }
                    }
                }
            }
        }
        item { Spacer(Modifier.height(24.dp)) }
    }
    toDelete?.let { e ->
        AlertDialog(
            onDismissRequest = { toDelete = null },
            title = { Text("Удалить запись?") },
            text = { Text("Запись будет удалена с устройства без возможности восстановления (если нет резервной копии).") },
            confirmButton = { TextButton(onClick = { vm.launch { vm.repo.deleteJournal(e) }; toDelete = null }) { Text("Удалить") } },
            dismissButton = { TextButton(onClick = { toDelete = null }) { Text("Отмена") } },
        )
    }
}

@Composable
fun JournalEditorScreen(vm: LifeViewModel, nav: NavHostController) {
    var text by rememberSaveable { mutableStateOf("") }
    var mood by rememberSaveable { mutableStateOf<Int?>(null) }
    val alert = Safety.checkText(text)
    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Новая запись", onBack = { nav.popBackStack() })
        ScreenColumn {
            OutlinedTextField(
                value = text, onValueChange = { text = it }, modifier = Modifier.fillMaxWidth().height(220.dp),
                placeholder = { Text("Что происходит? Что чувствуете? Что заметили?") },
            )
            if (alert != null) SafetyBanner(alert)
            ScaleSlider("Настроение (необязательно)", mood, { mood = it })
            PrimaryButton("Сохранить", enabled = text.isNotBlank()) {
                vm.launch {
                    vm.repo.addJournal(text, mood)
                    vm.toast("Запись сохранена")
                    nav.popBackStack()
                }
            }
        }
    }
}

@Composable
private fun PhotoGrid(vm: LifeViewModel, nav: NavHostController) {
    val photos by vm.repo.photoList().collectAsStateWithLifecycle(emptyList())
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) vm.launch {
            val name = vm.repo.photos.saveFromUri(uri) ?: run { vm.toast("Не удалось прочитать изображение"); return@launch }
            vm.repo.db.photos().insert(PhotoEntry(date = Days.today(), fileName = name))
            vm.toast("Фото добавлено в дневник")
        }
    }
    Column(Modifier.fillMaxSize().padding(horizontal = 20.dp)) {
        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            PrimaryButton("Камера", Modifier.weight(1f)) { nav.navigate("camera") }
            GhostButton("Из галереи", Modifier.weight(1f).height(54.dp)) {
                picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            }
        }
        Spacer(Modifier.height(6.dp))
        Muted("Фото хранятся только в приложении, зашифрованы и не попадают в галерею.")
        Spacer(Modifier.height(10.dp))
        if (photos.isEmpty()) Muted("Фотодневник пуст.")
        LazyVerticalGrid(columns = GridCells.Fixed(3), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            items(photos, key = { it.id }) { p -> PhotoThumb(vm, p) { nav.navigate("photo/${p.id}") } }
        }
    }
}

@Composable
private fun PhotoThumb(vm: LifeViewModel, p: PhotoEntry, onClick: () -> Unit) {
    val bmp by produceState<Bitmap?>(null, p.fileName) { value = vm.repo.photos.loadBitmap(p.fileName, 300) }
    Box(
        Modifier.aspectRatio(1f).clip(RoundedCornerShape(12.dp)).background(LocalLifeColors.current.surface2).clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        bmp?.let { Image(it.asImageBitmap(), contentDescription = p.caption, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize()) }
            ?: Muted(Days.short(p.date))
    }
}

@Composable
fun PhotoViewScreen(vm: LifeViewModel, nav: NavHostController, id: Long) {
    val entry by produceState<PhotoEntry?>(null, id) { value = vm.repo.db.photos().get(id) }
    val bmp by produceState<Bitmap?>(null, entry) { value = entry?.let { vm.repo.photos.loadBitmap(it.fileName) } }
    var confirm by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        LifeTopBar(entry?.let { Days.pretty(it.date) } ?: "Фото", onBack = { nav.popBackStack() }) {
            IconButton(onClick = { confirm = true }) { Icon(Icons.Filled.Delete, "Удалить") }
        }
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
            bmp?.let { Image(it.asImageBitmap(), contentDescription = entry?.caption, contentScale = ContentScale.Fit, modifier = Modifier.fillMaxSize()) }
                ?: Muted("Загрузка…")
        }
        entry?.caption?.takeIf { it.isNotBlank() }?.let { Text(it, modifier = Modifier.padding(20.dp)) }
    }
    if (confirm) AlertDialog(
        onDismissRequest = { confirm = false },
        title = { Text("Удалить фото?") },
        confirmButton = {
            TextButton(onClick = {
                val e = entry
                if (e != null) vm.launch { vm.repo.photos.delete(e.fileName); vm.repo.db.photos().delete(e); nav.popBackStack() }
                confirm = false
            }) { Text("Удалить") }
        },
        dismissButton = { TextButton(onClick = { confirm = false }) { Text("Отмена") } },
    )
}

@Composable
fun CameraScreen(vm: LifeViewModel, nav: NavHostController) {
    val ctx = LocalContext.current
    var granted by remember { mutableStateOf(ContextCompat.checkSelfPermission(ctx, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) }
    val permLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted = it }
    var captured by remember { mutableStateOf<Pair<Bitmap, Int>?>(null) }
    var caption by rememberSaveable { mutableStateOf("") }
    var saving by remember { mutableStateOf(false) }

    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Фотодневник", onBack = { nav.popBackStack() })
        when {
            !granted -> ScreenColumn {
                Muted("Нужен доступ к камере. Снимки сохраняются только внутри LIFE OS в зашифрованном виде.")
                PrimaryButton("Разрешить камеру") { permLauncher.launch(Manifest.permission.CAMERA) }
            }
            captured != null -> {
                val (bmp, rot) = captured!!
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Image(bmp.asImageBitmap(), null, contentScale = ContentScale.Fit, modifier = Modifier.fillMaxSize().graphicsRotation(rot))
                }
                Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedTextField(caption, { caption = it }, label = { Text("Подпись (необязательно)") }, modifier = Modifier.fillMaxWidth())
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        GhostButton("Переснять", Modifier.weight(1f).height(54.dp)) { captured = null }
                        PrimaryButton("Сохранить", Modifier.weight(1f), enabled = !saving) {
                            saving = true
                            vm.launch {
                                val name = vm.repo.photos.saveBitmap(bmp, rot)
                                vm.repo.db.photos().insert(PhotoEntry(date = Days.today(), fileName = name, caption = caption.trim()))
                                vm.toast("Фото сохранено")
                                nav.popBackStack()
                            }
                        }
                    }
                }
            }
            else -> {
                val lifecycleOwner = LocalLifecycleOwner.current
                val previewView = remember { PreviewView(ctx) }
                val imageCapture = remember { ImageCapture.Builder().setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY).build() }
                var cameraError by remember { mutableStateOf<String?>(null) }
                DisposableEffect(lifecycleOwner) {
                    val future = ProcessCameraProvider.getInstance(ctx)
                    future.addListener({
                        try {
                            val provider = future.get()
                            val preview = Preview.Builder().build().also { it.setSurfaceProvider(previewView.surfaceProvider) }
                            provider.unbindAll()
                            provider.bindToLifecycle(lifecycleOwner, CameraSelector.DEFAULT_BACK_CAMERA, preview, imageCapture)
                        } catch (e: Exception) {
                            cameraError = "Камера недоступна на этом устройстве"
                        }
                    }, ContextCompat.getMainExecutor(ctx))
                    onDispose { runCatching { if (future.isDone) future.get().unbindAll() } }
                }
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    AndroidView(factory = { previewView }, modifier = Modifier.fillMaxSize())
                    cameraError?.let { Muted(it, Modifier.align(Alignment.Center)) }
                }
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    Box(
                        Modifier.size(76.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primary).clickable {
                            imageCapture.takePicture(ContextCompat.getMainExecutor(ctx), object : ImageCapture.OnImageCapturedCallback() {
                                override fun onCaptureSuccess(image: ImageProxy) {
                                    val rot = image.imageInfo.rotationDegrees
                                    val b = image.toBitmap()
                                    image.close()
                                    captured = b to rot
                                }
                                override fun onError(exception: ImageCaptureException) {
                                    vm.toast("Не удалось сделать снимок")
                                }
                            })
                        },
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(painterResource(R.drawable.ic_camera), "Сделать снимок", tint = MaterialTheme.colorScheme.onPrimary, modifier = Modifier.size(32.dp))
                    }
                }
            }
        }
    }
}

private fun Modifier.graphicsRotation(deg: Int): Modifier =
    if (deg == 0) this else this.rotate(deg.toFloat())

@Composable
fun ShareReceiveScreen(vm: LifeViewModel, nav: NavHostController) {
    var text by rememberSaveable { mutableStateOf(vm.pendingShareText ?: "") }
    val image = vm.pendingShareImage
    var caption by rememberSaveable { mutableStateOf("") }
    Column(Modifier.fillMaxSize()) {
        LifeTopBar("Сохранить в LIFE OS", onBack = { vm.pendingShareText = null; vm.pendingShareImage = null; nav.popBackStack() })
        ScreenColumn {
            if (image != null) {
                Muted("Изображение будет зашифровано и сохранено в фотодневник.")
                OutlinedTextField(caption, { caption = it }, label = { Text("Подпись") }, modifier = Modifier.fillMaxWidth())
                PrimaryButton("Сохранить фото") {
                    vm.launch {
                        val name = vm.repo.photos.saveFromUri(image) ?: run { vm.toast("Не удалось прочитать изображение"); return@launch }
                        vm.repo.db.photos().insert(PhotoEntry(date = Days.today(), fileName = name, caption = caption.trim()))
                        vm.pendingShareImage = null
                        vm.toast("Сохранено")
                        nav.navigate("journal") { popUpTo("today") }
                    }
                }
            } else {
                OutlinedTextField(text, { text = it }, label = { Text("Текст") }, modifier = Modifier.fillMaxWidth().height(220.dp))
                PrimaryButton("Сохранить в дневник", enabled = text.isNotBlank()) {
                    vm.launch {
                        vm.repo.addJournal(text, source = "SHARE")
                        vm.pendingShareText = null
                        vm.toast("Сохранено в дневник")
                        nav.navigate("journal") { popUpTo("today") }
                    }
                }
                GhostButton("Создать задачу из текста", Modifier.fillMaxWidth()) {
                    vm.launch {
                        vm.repo.addTask(com.lifeos.personal.data.db.TaskItem(title = text.trim().lines().first().take(120), notes = text.trim(), date = Days.today()))
                        vm.pendingShareText = null
                        vm.toast("Задача добавлена на сегодня")
                        nav.navigate("plan") { popUpTo("today") }
                    }
                }
            }
        }
    }
}
