package com.lifeos.personal.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

object Palette {
    val Background = Color(0xFF0B0D12)
    val Surface = Color(0xFF151922)
    val Surface2 = Color(0xFF1C2130)
    val Primary = Color(0xFF79E5AE)
    val Secondary = Color(0xFF8B9CF8)
    val Warning = Color(0xFFF4B860)
    val Danger = Color(0xFFFF7A7A)
    val Text = Color(0xFFF5F7FA)
    val Muted = Color(0xFF8C95A6)
    val Line = Color(0xFF262C3A)
}

@Immutable
data class LifeColors(
    val surface2: Color,
    val warning: Color,
    val danger: Color,
    val muted: Color,
    val line: Color,
    val isDark: Boolean,
)

val LocalLifeColors = staticCompositionLocalOf {
    LifeColors(Palette.Surface2, Palette.Warning, Palette.Danger, Palette.Muted, Palette.Line, true)
}

private val DarkScheme = darkColorScheme(
    primary = Palette.Primary,
    onPrimary = Color(0xFF06140D),
    secondary = Palette.Secondary,
    onSecondary = Color(0xFF0B0D1F),
    tertiary = Palette.Warning,
    background = Palette.Background,
    onBackground = Palette.Text,
    surface = Palette.Surface,
    onSurface = Palette.Text,
    surfaceVariant = Palette.Surface2,
    onSurfaceVariant = Palette.Muted,
    surfaceContainer = Palette.Surface,
    surfaceContainerHigh = Palette.Surface2,
    surfaceContainerHighest = Palette.Surface2,
    outline = Palette.Line,
    outlineVariant = Palette.Line,
    error = Palette.Danger,
)

private val LightScheme = lightColorScheme(
    primary = Color(0xFF138A57),
    onPrimary = Color.White,
    secondary = Color(0xFF4E5FD6),
    onSecondary = Color.White,
    tertiary = Color(0xFFB7791F),
    background = Color(0xFFF5F6F9),
    onBackground = Color(0xFF12151C),
    surface = Color.White,
    onSurface = Color(0xFF12151C),
    surfaceVariant = Color(0xFFECEEF3),
    onSurfaceVariant = Color(0xFF5B6475),
    surfaceContainer = Color.White,
    surfaceContainerHigh = Color(0xFFECEEF3),
    surfaceContainerHighest = Color(0xFFE4E7EE),
    outline = Color(0xFFD9DDE6),
    outlineVariant = Color(0xFFE4E7EE),
    error = Color(0xFFD64545),
)

private val base = Typography()
private val LifeTypography = Typography(
    displayLarge = base.displayLarge.copy(fontWeight = FontWeight.Bold, letterSpacing = (-1.5).sp),
    displayMedium = base.displayMedium.copy(fontWeight = FontWeight.Bold, letterSpacing = (-1).sp),
    displaySmall = base.displaySmall.copy(fontWeight = FontWeight.Bold, letterSpacing = (-0.5).sp),
    headlineMedium = base.headlineMedium.copy(fontWeight = FontWeight.SemiBold),
    headlineSmall = base.headlineSmall.copy(fontWeight = FontWeight.SemiBold),
    titleLarge = base.titleLarge.copy(fontWeight = FontWeight.SemiBold),
    titleMedium = base.titleMedium.copy(fontWeight = FontWeight.SemiBold),
    labelSmall = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Medium, fontSize = 11.sp, letterSpacing = 0.8.sp),
)

@Composable
fun LifeTheme(theme: String, content: @Composable () -> Unit) {
    val dark = when (theme) {
        "LIGHT" -> false
        "SYSTEM" -> isSystemInDarkTheme()
        else -> true
    }
    val extra = if (dark) LifeColors(Palette.Surface2, Palette.Warning, Palette.Danger, Palette.Muted, Palette.Line, true)
    else LifeColors(Color(0xFFECEEF3), Color(0xFFB7791F), Color(0xFFD64545), Color(0xFF5B6475), Color(0xFFD9DDE6), false)
    CompositionLocalProvider(LocalLifeColors provides extra) {
        MaterialTheme(colorScheme = if (dark) DarkScheme else LightScheme, typography = LifeTypography, content = content)
    }
}
