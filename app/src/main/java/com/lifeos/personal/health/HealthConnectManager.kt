package com.lifeos.personal.health

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import com.lifeos.personal.data.db.HealthMetric
import com.lifeos.personal.data.db.LifeDatabase
import java.time.LocalDate
import java.time.ZoneId

enum class HcStatus { AVAILABLE, NEEDS_UPDATE, UNAVAILABLE }

object MetricTypes {
    val titles = linkedMapOf(
        "STEPS" to "Шаги",
        "SLEEP_HOURS" to "Сон, ч",
        "HR_AVG" to "Пульс средний",
        "HR_REST" to "Пульс в покое",
        "HRV" to "HRV (RMSSD), мс",
        "WEIGHT" to "Вес, кг",
        "EXERCISE_MIN" to "Тренировки, мин",
        "ACTIVE_KCAL" to "Активные ккал",
        "TOTAL_KCAL" to "Расход энергии, ккал",
    )
}

/**
 * Чтение реальных данных из Health Connect. Только чтение, только перечисленные типы.
 * Если тип недоступен или разрешение не выдано — значение просто отсутствует
 * (никаких демонстрационных подстановок).
 */
class HealthConnectManager(private val context: Context, private val db: LifeDatabase) {
    private val providerPackage = "com.google.android.apps.healthdata"

    val permissions: Set<String> = setOf(
        HealthPermission.getReadPermission(StepsRecord::class),
        HealthPermission.getReadPermission(SleepSessionRecord::class),
        HealthPermission.getReadPermission(HeartRateRecord::class),
        HealthPermission.getReadPermission(RestingHeartRateRecord::class),
        HealthPermission.getReadPermission(HeartRateVariabilityRmssdRecord::class),
        HealthPermission.getReadPermission(WeightRecord::class),
        HealthPermission.getReadPermission(ExerciseSessionRecord::class),
        HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class),
        HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class),
    )

    fun status(): HcStatus = when (HealthConnectClient.getSdkStatus(context, providerPackage)) {
        HealthConnectClient.SDK_AVAILABLE -> HcStatus.AVAILABLE
        HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> HcStatus.NEEDS_UPDATE
        else -> HcStatus.UNAVAILABLE
    }

    private fun client() = HealthConnectClient.getOrCreate(context)

    suspend fun granted(): Set<String> =
        if (status() != HcStatus.AVAILABLE) emptySet() else runCatching { client().permissionController.getGrantedPermissions() }.getOrDefault(emptySet())

    /** Синхронизирует данные за последние [days] дней в локальную базу. Возвращает число записанных показателей. */
    suspend fun sync(days: Int = 3): Int {
        if (status() != HcStatus.AVAILABLE) return 0
        val granted = granted()
        if (granted.isEmpty()) return 0
        val c = client()
        val zone = ZoneId.systemDefault()
        var written = 0
        for (i in 0 until days) {
            val day = LocalDate.now().minusDays(i.toLong())
            val start = day.atStartOfDay(zone).toInstant()
            val end = day.plusDays(1).atStartOfDay(zone).toInstant()
            val range = TimeRangeFilter.between(start, end)
            // Сон «ночи перед этим днём»: с 18:00 предыдущего дня до 14:00 текущего.
            val sleepRange = TimeRangeFilter.between(
                day.minusDays(1).atTime(18, 0).atZone(zone).toInstant(),
                day.atTime(14, 0).atZone(zone).toInstant(),
            )
            val values = mutableMapOf<String, Double>()
            fun has(cls: kotlin.reflect.KClass<out androidx.health.connect.client.records.Record>) =
                HealthPermission.getReadPermission(cls) in granted

            if (has(StepsRecord::class)) runCatching {
                c.aggregate(AggregateRequest(setOf(StepsRecord.COUNT_TOTAL), range))[StepsRecord.COUNT_TOTAL]
            }.getOrNull()?.let { values["STEPS"] = it.toDouble() }

            if (has(SleepSessionRecord::class)) runCatching {
                c.aggregate(AggregateRequest(setOf(SleepSessionRecord.SLEEP_DURATION_TOTAL), sleepRange))[SleepSessionRecord.SLEEP_DURATION_TOTAL]
            }.getOrNull()?.let { if (!it.isZero) values["SLEEP_HOURS"] = it.toMinutes() / 60.0 }

            if (has(HeartRateRecord::class)) runCatching {
                c.aggregate(AggregateRequest(setOf(HeartRateRecord.BPM_AVG), range))[HeartRateRecord.BPM_AVG]
            }.getOrNull()?.let { values["HR_AVG"] = it.toDouble() }

            if (has(RestingHeartRateRecord::class)) runCatching {
                c.aggregate(AggregateRequest(setOf(RestingHeartRateRecord.BPM_AVG), range))[RestingHeartRateRecord.BPM_AVG]
            }.getOrNull()?.let { values["HR_REST"] = it.toDouble() }

            if (has(HeartRateVariabilityRmssdRecord::class)) runCatching {
                c.readRecords(ReadRecordsRequest(HeartRateVariabilityRmssdRecord::class, timeRangeFilter = range)).records
                    .map { it.heartRateVariabilityMillis }
            }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { values["HRV"] = it.average() }

            if (has(WeightRecord::class)) runCatching {
                c.aggregate(AggregateRequest(setOf(WeightRecord.WEIGHT_AVG), range))[WeightRecord.WEIGHT_AVG]
            }.getOrNull()?.let { values["WEIGHT"] = it.inKilograms }

            if (has(ExerciseSessionRecord::class)) runCatching {
                c.aggregate(AggregateRequest(setOf(ExerciseSessionRecord.EXERCISE_DURATION_TOTAL), range))[ExerciseSessionRecord.EXERCISE_DURATION_TOTAL]
            }.getOrNull()?.let { if (!it.isZero) values["EXERCISE_MIN"] = it.toMinutes().toDouble() }

            if (has(ActiveCaloriesBurnedRecord::class)) runCatching {
                c.aggregate(AggregateRequest(setOf(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL), range))[ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL]
            }.getOrNull()?.let { values["ACTIVE_KCAL"] = it.inKilocalories }

            if (has(TotalCaloriesBurnedRecord::class)) runCatching {
                c.aggregate(AggregateRequest(setOf(TotalCaloriesBurnedRecord.ENERGY_TOTAL), range))[TotalCaloriesBurnedRecord.ENERGY_TOTAL]
            }.getOrNull()?.let { values["TOTAL_KCAL"] = it.inKilocalories }

            val existing = db.health().forDate(day.toString()).associateBy { it.type }
            values.forEach { (type, v) ->
                // Ручной ввод пользователя не перезаписывается автоматически.
                if (existing[type]?.source != "MANUAL") {
                    db.health().upsert(HealthMetric(day.toString(), type, v, "HEALTH_CONNECT"))
                    written++
                }
            }
        }
        return written
    }
}
