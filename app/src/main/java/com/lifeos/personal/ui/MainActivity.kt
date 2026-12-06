package com.lifeos.personal.ui

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.WindowManager
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_WEAK
import androidx.biometric.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import androidx.biometric.BiometricPrompt
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lifeos.personal.ui.theme.LifeTheme
import dagger.hilt.android.AndroidEntryPoint

@AndroidEntryPoint
class MainActivity : FragmentActivity() {

    companion object {
        const val EXTRA_ROUTE = "com.lifeos.personal.ROUTE"
        private const val LOCK_AFTER_MS = 30_000L
    }

    private var locked by mutableStateOf(true)
    private var pendingRoute by mutableStateOf<String?>(null)
    private var pendingShareText by mutableStateOf<String?>(null)
    private var pendingShareImage by mutableStateOf<Uri?>(null)
    private var stoppedAt = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleIntent(intent)
        setContent {
            val vm: LifeViewModel = hiltViewModel()
            val settings by vm.settings.collectAsStateWithLifecycle()
            val s = settings
            LaunchedEffect(s?.secureScreen) {
                if (s?.secureScreen == true) window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
            LaunchedEffect(pendingShareText, pendingShareImage) {
                if (pendingShareText != null || pendingShareImage != null) {
                    vm.pendingShareText = pendingShareText
                    vm.pendingShareImage = pendingShareImage
                    pendingShareText = null; pendingShareImage = null
                    pendingRoute = "share"
                }
            }
            LifeTheme(theme = s?.theme ?: "DARK") {
                if (s == null) {
                    SplashBlank()
                } else if (s.biometricLock && locked) {
                    LockScreen(onUnlock = { authenticate() })
                    LaunchedEffect(Unit) { authenticate() }
                } else {
                    AppRoot(
                        vm = vm,
                        settings = s,
                        pendingRoute = pendingRoute,
                        onRouteConsumed = { pendingRoute = null },
                        canUseBiometric = { canAuthenticate() },
                        onBiometricEnabled = { locked = false },
                    )
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent)
    }

    override fun onStop() {
        super.onStop()
        stoppedAt = SystemClock.elapsedRealtime()
    }

    override fun onStart() {
        super.onStart()
        if (stoppedAt > 0 && SystemClock.elapsedRealtime() - stoppedAt > LOCK_AFTER_MS) locked = true
    }

    private fun handleIntent(intent: Intent?) {
        intent ?: return
        intent.getStringExtra(EXTRA_ROUTE)?.let { pendingRoute = it }
        when (intent.action) {
            "com.lifeos.personal.QUICK_NOTE" -> pendingRoute = "journal_new"
            "com.lifeos.personal.VOICE" -> pendingRoute = "voice"
            "com.lifeos.personal.NEW_TASK" -> pendingRoute = "plan?add=1"
            "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE", "android.intent.action.VIEW_PERMISSION_USAGE" -> pendingRoute = "privacy"
            Intent.ACTION_SEND -> {
                val type = intent.type.orEmpty()
                if (type.startsWith("text/")) {
                    pendingShareText = intent.getStringExtra(Intent.EXTRA_TEXT)
                } else if (type.startsWith("image/")) {
                    pendingShareImage = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                    else @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
            }
        }
    }

    private val authenticators = BIOMETRIC_WEAK or DEVICE_CREDENTIAL

    fun canAuthenticate(): Boolean =
        BiometricManager.from(this).canAuthenticate(authenticators) == BiometricManager.BIOMETRIC_SUCCESS

    private fun authenticate() {
        if (!canAuthenticate()) {
            // На устройстве нет блокировки экрана — биометрию использовать нельзя.
            locked = false
            return
        }
        val prompt = BiometricPrompt(this, ContextCompat.getMainExecutor(this), object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                locked = false
            }
        })
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle("LIFE OS")
            .setSubtitle("Подтвердите, что это вы")
            .setAllowedAuthenticators(authenticators)
            .build()
        prompt.authenticate(info)
    }
}
