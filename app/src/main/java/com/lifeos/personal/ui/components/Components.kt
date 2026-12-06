package com.lifeos.personal.ui.components

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lifeos.personal.domain.SafetyAlert
import com.lifeos.personal.domain.Safety
import com.lifeos.personal.ui.theme.LocalLifeColors
import kotlin.math.roundToInt

@Composable
fun LifeCard(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    padding: PaddingValues = PaddingValues(18.dp),
    content: @Composable ColumnScope.() -> Unit,
) {
    val shape = RoundedCornerShape(22.dp)
    Surface(
        modifier = modifier.fillMaxWidth().clip(shape).let { if (onClick != null) it.clickable(onClick = onClick) else it },
        shape = shape,
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, LocalLifeColors.current.line.copy(alpha = 0.6f)),
    ) {
        Column(Modifier.padding(padding), content = content)
    }
}

@Composable
fun Overline(text: String, color: Color = LocalLifeColors.current.muted, modifier: Modifier = Modifier) {
    Text(text.uppercase(), style = MaterialTheme.typography.labelSmall, color = color, modifier = modifier)
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, style = MaterialTheme.typography.titleMedium, modifier = modifier.padding(top = 8.dp, bottom = 4.dp))
}

@Composable
fun Muted(text: String, modifier: Modifier = Modifier, textAlign: TextAlign? = null) {
    Text(text, color = LocalLifeColors.current.muted, style = MaterialTheme.typography.bodyMedium, modifier = modifier, textAlign = textAlign)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LifeTopBar(title: String, onBack: (() -> Unit)? = null, actions: @Composable () -> Unit = {}) {
    TopAppBar(
        title = { Text(title, style = MaterialTheme.typography.titleLarge) },
        navigationIcon = {
            if (onBack != null) IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Назад") }
        },
        actions = { actions() },
        colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
    )
}

fun scoreColor(score: Int?, primary: Color, secondary: Color, warning: Color): Color = when {
    score == null -> secondary
    score >= 75 -> primary
    score >= 50 -> secondary
    else -> warning
}

@Composable
fun ScoreRing(score: Int?, size: Dp = 168.dp, stroke: Dp = 14.dp, label: String = "готовность") {
    val c = LocalLifeColors.current
    val color = scoreColor(score, MaterialTheme.colorScheme.primary, MaterialTheme.colorScheme.secondary, c.warning)
    val sweep by animateFloatAsState(targetValue = (score ?: 0) / 100f * 300f, animationSpec = tween(900), label = "ring")
    Box(Modifier.size(size), contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(size)) {
            val st = stroke.toPx()
            val d = this.size.minDimension - st
            val tl = Offset(st / 2, st / 2)
            drawArc(c.line, 120f, 300f, false, tl, Size(d, d), style = Stroke(st, cap = StrokeCap.Round))
            if (score != null) drawArc(color, 120f, sweep, false, tl, Size(d, d), style = Stroke(st, cap = StrokeCap.Round))
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(score?.toString() ?: "—", style = MaterialTheme.typography.displayMedium, color = MaterialTheme.colorScheme.onBackground)
            Text(label, style = MaterialTheme.typography.labelSmall, color = c.muted)
        }
    }
}

@Composable
fun StatTile(label: String, value: String, modifier: Modifier = Modifier, accent: Color = MaterialTheme.colorScheme.onSurface) {
    LifeCard(modifier = modifier, padding = PaddingValues(12.dp)) {
        Text(label, style = MaterialTheme.typography.bodySmall, color = LocalLifeColors.current.muted, maxLines = 1)
        Spacer(Modifier.height(6.dp))
        Text(value, style = MaterialTheme.typography.headlineSmall, color = accent, fontWeight = FontWeight.Bold)
    }
}

/** Шкала 1–10 (или другой диапазон). value = null — не заполнено. */
@Composable
fun ScaleSlider(
    label: String,
    value: Int?,
    onChange: (Int) -> Unit,
    range: IntRange = 1..10,
    lowHint: String = "",
    highHint: String = "",
    inverted: Boolean = false,
) {
    val c = LocalLifeColors.current
    val v = value ?: ((range.first + range.last) / 2)
    Column(Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(label, style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
            Text(
                value?.toString() ?: "—",
                style = MaterialTheme.typography.headlineSmall,
                color = if (value == null) c.muted else if (inverted && v >= 7) c.warning else MaterialTheme.colorScheme.primary,
            )
        }
        Slider(
            value = v.toFloat(),
            onValueChange = { onChange(it.roundToInt()) },
            valueRange = range.first.toFloat()..range.last.toFloat(),
            steps = (range.last - range.first - 1).coerceAtLeast(0),
            colors = SliderDefaults.colors(
                thumbColor = if (value == null) c.muted else MaterialTheme.colorScheme.primary,
                activeTrackColor = if (value == null) c.line else MaterialTheme.colorScheme.primary,
                inactiveTrackColor = c.line,
                activeTickColor = Color.Transparent,
                inactiveTickColor = Color.Transparent,
            ),
        )
        if (lowHint.isNotEmpty() || highHint.isNotEmpty()) Row {
            Text(lowHint, style = MaterialTheme.typography.bodySmall, color = c.muted, modifier = Modifier.weight(1f))
            Text(highHint, style = MaterialTheme.typography.bodySmall, color = c.muted)
        }
    }
}

@Composable
fun PrimaryButton(text: String, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    Button(
        onClick = onClick, enabled = enabled, modifier = modifier.fillMaxWidth().height(54.dp),
        shape = RoundedCornerShape(16.dp),
        colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary, contentColor = MaterialTheme.colorScheme.onPrimary),
    ) { Text(text, fontWeight = FontWeight.SemiBold, fontSize = 16.sp) }
}

@Composable
fun GhostButton(text: String, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    OutlinedButton(
        onClick = onClick, enabled = enabled, modifier = modifier, shape = RoundedCornerShape(14.dp),
        border = BorderStroke(1.dp, LocalLifeColors.current.line),
    ) { Text(text) }
}

@Composable
fun SafetyBanner(alert: SafetyAlert) {
    val ctx = LocalContext.current
    val c = LocalLifeColors.current
    Surface(
        color = c.danger.copy(alpha = 0.14f),
        shape = RoundedCornerShape(20.dp),
        border = BorderStroke(1.dp, c.danger.copy(alpha = 0.6f)),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Warning, null, tint = c.danger)
                Spacer(Modifier.width(8.dp))
                Text(alert.title, style = MaterialTheme.typography.titleMedium, color = c.danger)
            }
            Spacer(Modifier.height(8.dp))
            Text(alert.message, style = MaterialTheme.typography.bodyMedium)
            Spacer(Modifier.height(12.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(
                    onClick = { ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:${Safety.EMERGENCY}"))) },
                    colors = ButtonDefaults.buttonColors(containerColor = c.danger, contentColor = Color.White),
                    shape = RoundedCornerShape(12.dp),
                ) { Text("Позвонить 112") }
                OutlinedButton(
                    onClick = { ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:${Safety.CRISIS_PL}"))) },
                    shape = RoundedCornerShape(12.dp),
                ) { Text("116 123") }
            }
        }
    }
}

@Composable
fun Dot(color: Color, size: Dp = 8.dp) {
    Box(Modifier.size(size).clip(CircleShape).background(color))
}

data class ChartSeries(val name: String, val color: Color, val values: List<Float?>)

/** Линейный график с пропусками (null) — без интерполяции выдуманных точек. */
@Composable
fun LineChart(
    series: List<ChartSeries>,
    labels: List<String>,
    modifier: Modifier = Modifier,
    minY: Float = 0f,
    maxY: Float = 10f,
    height: Dp = 180.dp,
) {
    val c = LocalLifeColors.current
    Column(modifier) {
        Canvas(Modifier.fillMaxWidth().height(height)) {
            val w = size.width; val h = size.height
            for (i in 0..4) {
                val y = h * i / 4f
                drawLine(c.line, Offset(0f, y), Offset(w, y), strokeWidth = 1f)
            }
            series.forEach { s ->
                val n = s.values.size
                if (n == 0) return@forEach
                val step = if (n > 1) w / (n - 1) else 0f
                val path = Path()
                var started = false
                s.values.forEachIndexed { i, v ->
                    if (v == null) { started = false; return@forEachIndexed }
                    val x = if (n > 1) i * step else w / 2
                    val y = h - ((v - minY) / (maxY - minY)).coerceIn(0f, 1f) * h
                    if (!started) { path.moveTo(x, y); started = true } else path.lineTo(x, y)
                    drawCircle(s.color, radius = 3.5.dp.toPx(), center = Offset(x, y))
                }
                drawPath(path, s.color, style = Stroke(width = 2.5.dp.toPx(), cap = StrokeCap.Round))
            }
        }
        if (labels.isNotEmpty()) Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
            val step = (labels.size + 3) / 4
            val shown = if (labels.size <= 4) labels else labels.filterIndexed { i, _ -> i % step == 0 }
            shown.forEachIndexed { i, l ->
                Text(l, style = MaterialTheme.typography.bodySmall, color = c.muted, modifier = Modifier.weight(1f),
                    textAlign = when (i) { 0 -> TextAlign.Start; shown.lastIndex -> TextAlign.End; else -> TextAlign.Center })
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), modifier = Modifier.padding(top = 8.dp)) {
            series.forEach { s ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Dot(s.color); Spacer(Modifier.width(6.dp))
                    Text(s.name, style = MaterialTheme.typography.bodySmall, color = c.muted)
                }
            }
        }
    }
}

@Composable
fun BarChart(values: List<Float>, labels: List<String>, color: Color, modifier: Modifier = Modifier, maxY: Float? = null, height: Dp = 140.dp) {
    val c = LocalLifeColors.current
    val top = maxY ?: (values.maxOrNull()?.takeIf { it > 0 } ?: 1f)
    Column(modifier) {
        Canvas(Modifier.fillMaxWidth().height(height)) {
            val n = values.size.coerceAtLeast(1)
            val slot = size.width / n
            val bw = slot * 0.56f
            values.forEachIndexed { i, v ->
                val bh = (v / top).coerceIn(0f, 1f) * size.height
                val x = i * slot + (slot - bw) / 2
                drawRoundRect(c.line, Offset(x, 0f), Size(bw, size.height), androidx.compose.ui.geometry.CornerRadius(8f, 8f))
                drawRoundRect(color, Offset(x, size.height - bh), Size(bw, bh), androidx.compose.ui.geometry.CornerRadius(8f, 8f))
            }
        }
        if (labels.size == values.size && labels.size <= 14) Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
            labels.forEach { Text(it, style = MaterialTheme.typography.bodySmall, color = c.muted, modifier = Modifier.weight(1f), textAlign = TextAlign.Center) }
        }
    }
}

fun minutesLabel(min: Int): String = if (min >= 60) "${min / 60} ч ${if (min % 60 > 0) "${min % 60} мин" else ""}".trim() else "$min мин"
