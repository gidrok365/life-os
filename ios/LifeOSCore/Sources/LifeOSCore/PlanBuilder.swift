import Foundation

public enum BlockKind: String, Sendable { case task, pinned, breakTime, lunch, walk }

public struct PlanBlock: Sendable, Equatable, Hashable {
    public let start: Int
    public let end: Int
    public let kind: BlockKind
    public let title: String
    public let taskId: Int64?

    public init(start: Int, end: Int, kind: BlockKind, title: String, taskId: Int64? = nil) {
        self.start = start; self.end = end; self.kind = kind; self.title = title; self.taskId = taskId
    }
    public var isRest: Bool { kind == .breakTime || kind == .lunch || kind == .walk }
}

public struct PlanResult: Sendable, Equatable {
    public let blocks: [PlanBlock]
    public let overflow: [TaskItem]
    public let capacityMin: Int
    public let plannedMin: Int
    public let mode: DayMode
    /// Почему задача не попала в план (id → причина).
    public var why: [Int64: String] = [:]
}

/// Поправки дня (из `DayCycle.adjust`): множитель ёмкости, свободное время, посильный минимум.
public struct PlanOptions: Sendable, Equatable {
    public var factor: Double
    public var capMin: Int?
    public var maxTasks: Int?
    public init(factor: Double = 1, capMin: Int? = nil, maxTasks: Int? = nil) {
        self.factor = factor; self.capMin = capMin; self.maxTasks = maxTasks
    }
}

/// Адаптивный план дня (порт Android `PlanBuilder.kt` + закреплённое время из веб-версии).
/// Учитывает текущее время, режим дня, приоритет и «тяжесть» задач, обед, прогулку и перерывы.
/// Задачи с закреплённым временем (`fixed`) стоят ровно на своём месте, остальное их обходит.
/// То, что не помещается, — в `overflow`.
public enum PlanBuilder {
    private static func roundUp5(_ m: Int) -> Int { ((m + 4) / 5) * 5 }

    private static func sortKey(_ t: TaskItem, _ mode: DayMode) -> Int {
        let e: Int
        switch mode {
        case .peak: e = t.energy * 2
        case .normal: e = t.energy
        case .gentle: e = -t.energy * 3
        }
        return t.priority * 10 + e
    }

    static func dur(_ m: Int) -> String { DayCycle.hmDur(m) }

    public static func build(tasks: [TaskItem], mode: DayMode, dayStart: Int, dayEnd: Int, lunch: Int, nowMin: Int,
                             options: PlanOptions = PlanOptions()) -> PlanResult {
        let pinnedTasks = tasks.filter { !$0.done && $0.fixed && $0.startMin != nil }
        let pinned = pinnedTasks
            .map { PlanBlock(start: $0.startMin!, end: $0.startMin! + max(5, $0.estimateMin), kind: .pinned, title: $0.title, taskId: $0.id) }
            .sorted { $0.start < $1.start }

        var ordered = tasks.filter { !$0.done && !($0.fixed && $0.startMin != nil) }.sorted { a, b in
            let ka = sortKey(a, mode), kb = sortKey(b, mode)
            if ka != kb { return ka > kb }
            if a.estimateMin != b.estimateMin { return a.estimateMin < b.estimateMin }
            return a.id < b.id
        }

        let maxFocus = mode == .gentle ? 60 : 90
        let breakLen = mode == .gentle ? 15 : 10
        var cursor = roundUp5(max(dayStart, nowMin))
        let end = max(dayEnd, cursor)
        var lunchPlaced = cursor > lunch + 60 || lunch < dayStart || lunch > dayEnd
        let fixedLunch = lunchPlaced ? 0 : 60
        var capacity = Int(Double(max((end - cursor) - fixedLunch, 0)) * mode.factor * options.factor)
        if let c = options.capMin, c < capacity { capacity = c }
        var why: [Int64: String] = [:]

        /// Первая минута ≥ c, с которой отрезок длиной len не пересекает закреплённые блоки.
        func free(_ c: Int, _ len: Int) -> Int {
            var c = c
            var moved = true
            while moved {
                moved = false
                for f in pinned where c < f.end && c + len > f.start {
                    c = f.end
                    moved = true
                }
            }
            return c
        }

        var blocks = pinned
        var overflow: [TaskItem] = []
        // Посильный минимум: ограничиваются обычные задачи; ежедневные действия уже ужаты до короткого варианта.
        if let maxTasks = options.maxTasks {
            var n = 0
            ordered = ordered.filter { t in
                if t.action != nil && (t.actionMin || t.estimateMin <= 10) { return true }
                n += 1
                if n > maxTasks {
                    overflow.append(t)
                    why[t.id] = "посильный минимум: сегодня только \(maxTasks) главные задачи"
                    return false
                }
                return true
            }
        }
        // Закреплённые задачи, которые ещё впереди, занимают часть ёмкости дня.
        var work = pinned.reduce(0) { $0 + max(0, $1.end - max($1.start, cursor)) }
        var focus = 0

        func placeLunch() {
            cursor = free(cursor, 60)
            blocks.append(PlanBlock(start: cursor, end: cursor + 45, kind: .lunch, title: "Обед"))
            cursor += 45
            blocks.append(PlanBlock(start: cursor, end: cursor + 15, kind: .walk, title: "Прогулка"))
            cursor += 15
            lunchPlaced = true
            focus = 0
        }

        while let first = ordered.first {
            var task = first
            let est = max(task.estimateMin, 5)
            if !lunchPlaced && free(cursor, est) + est > lunch {
                let gap = lunch - cursor
                let filler = gap >= 15 ? ordered.first { $0.estimateMin >= 5 && $0.estimateMin <= gap && free(cursor, $0.estimateMin) == cursor } : nil
                if let f = filler {
                    task = f
                } else {
                    placeLunch()
                    continue
                }
            }
            let e = max(task.estimateMin, 5)
            if let i = ordered.firstIndex(of: task) { ordered.remove(at: i) }
            let nc = free(cursor, e)
            if nc != cursor { cursor = nc; focus = 0 }
            if work + e > capacity || cursor + e > end {
                overflow.append(task)
                why[task.id] = cursor + e > end ? "не успевается до конца дня (\(Days.hm(end)))" : "не помещается в ёмкость дня — \(dur(capacity))"
                continue
            }
            if focus > 0 && focus + e > maxFocus && free(cursor, breakLen) == cursor {
                blocks.append(PlanBlock(start: cursor, end: cursor + breakLen, kind: .breakTime, title: "Перерыв"))
                cursor += breakLen
                focus = 0
                cursor = free(cursor, e)
                if cursor + e > end { overflow.append(task); why[task.id] = "не успевается до конца дня (\(Days.hm(end)))"; continue }
            }
            blocks.append(PlanBlock(start: cursor, end: cursor + e, kind: .task, title: task.title, taskId: task.id))
            cursor += e
            work += e
            focus += e
        }
        blocks.sort { $0.start < $1.start || ($0.start == $1.start && $0.end < $1.end) }
        return PlanResult(blocks: blocks, overflow: overflow, capacityMin: capacity, plannedMin: work, mode: mode, why: why)
    }
}
