package com.lifeos.personal.ui

import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.lifeos.personal.data.LifeRepository
import com.lifeos.personal.data.backup.BackupManager
import com.lifeos.personal.data.prefs.AppSettings
import com.lifeos.personal.health.HealthConnectManager
import com.lifeos.personal.notify.ReminderScheduler
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltViewModel
class LifeViewModel @Inject constructor(
    val repo: LifeRepository,
    val backup: BackupManager,
    val health: HealthConnectManager,
    val reminders: ReminderScheduler,
) : ViewModel() {

    /** null — настройки ещё загружаются (показываем пустой экран, а не онбординг). */
    val settings: StateFlow<AppSettings?> = repo.settings.flow
        .map<AppSettings, AppSettings?> { it }
        .stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages = _messages.asSharedFlow()

    var pendingShareText by mutableStateOf<String?>(null)
    var pendingShareImage by mutableStateOf<Uri?>(null)
    var busy by mutableStateOf(false)

    fun toast(msg: String) { _messages.tryEmit(msg) }

    fun launch(block: suspend CoroutineScope.() -> Unit): Job = viewModelScope.launch {
        try {
            block()
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            toast("Ошибка: ${e.message ?: e.javaClass.simpleName}")
        }
    }

    fun updateSettings(rescheduleReminders: Boolean = false, transform: (AppSettings) -> AppSettings) = launch {
        repo.settings.update(transform)
        if (rescheduleReminders) reminders.rescheduleAll()
    }
}
