package com.lifeos.personal.domain

import com.lifeos.personal.data.db.TaskItem

enum class BlockKind { TASK, BREAK, LUNCH, WALK }

data class PlanBlock(val start: Int, val end: Int, val kind: BlockKind, val title: String, val taskId: Long? = null)

data class PlanResult(
    val blocks: List<PlanBlock>,
    val overflow: List<TaskItem>,
    val capacityMin: Int,
    val plannedMin: Int,
    val mode: DayMode,
)

/**
 * Адаптивный план дня. Учитывает текущее время, режим дня (по индексу готовности),
 * приоритет и «тяжесть» задач, обед, прогулку и перерывы. То, что не помещается, — в overflow.
 */
object PlanBuilder {
    private fun roundUp5(m: Int) = ((m + 4) / 5) * 5

    fun build(
        tasks: List<TaskItem>,
        mode: DayMode,
        dayStart: Int,
        dayEnd: Int,
        lunch: Int,
        nowMin: Int,
    ): PlanResult {
        val open = tasks.filter { !it.done }
        val ordered = open.sortedWith(
            compareByDescending<TaskItem> { it.priority * 10 + when (mode) {
                DayMode.PEAK -> it.energy * 2
                DayMode.NORMAL -> it.energy
                DayMode.GENTLE -> -it.energy * 3
            } }.thenBy { it.estimateMin }.thenBy { it.id }
        ).toMutableList()

        val maxFocus = if (mode == DayMode.GENTLE) 60 else 90
        val breakLen = if (mode == DayMode.GENTLE) 15 else 10
        var cursor = roundUp5(maxOf(dayStart, nowMin))
        val end = maxOf(dayEnd, cursor)
        var lunchPlaced = cursor > lunch + 60 || lunch < dayStart || lunch > dayEnd
        val fixed = if (!lunchPlaced) 60 else 0
        val capacity = (((end - cursor) - fixed).coerceAtLeast(0) * mode.factor).toInt()

        val blocks = mutableListOf<PlanBlock>()
        val overflow = mutableListOf<TaskItem>()
        var work = 0
        var focus = 0

        fun placeLunch() {
            blocks += PlanBlock(cursor, cursor + 45, BlockKind.LUNCH, "Обед")
            cursor += 45
            blocks += PlanBlock(cursor, cursor + 15, BlockKind.WALK, "Прогулка")
            cursor += 15
            lunchPlaced = true
            focus = 0
        }

        while (ordered.isNotEmpty()) {
            var task = ordered.first()
            val est = task.estimateMin.coerceAtLeast(5)
            if (!lunchPlaced && cursor + est > lunch) {
                val gap = lunch - cursor
                val filler = if (gap >= 15) ordered.firstOrNull { it.estimateMin in 5..gap } else null
                if (filler != null) {
                    task = filler
                } else {
                    placeLunch()
                    continue
                }
            }
            val e = task.estimateMin.coerceAtLeast(5)
            ordered.remove(task)
            if (work + e > capacity || cursor + e > end) {
                overflow += task
                continue
            }
            if (focus > 0 && focus + e > maxFocus) {
                blocks += PlanBlock(cursor, cursor + breakLen, BlockKind.BREAK, "Перерыв")
                cursor += breakLen
                focus = 0
            }
            blocks += PlanBlock(cursor, cursor + e, BlockKind.TASK, task.title, task.id)
            cursor += e
            work += e
            focus += e
        }
        return PlanResult(blocks, overflow, capacity, work, mode)
    }
}
