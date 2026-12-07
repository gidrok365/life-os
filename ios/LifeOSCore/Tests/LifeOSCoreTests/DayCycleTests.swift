import XCTest
import Foundation
@testable import LifeOSCore

/// Ежедневный цикл, цели, импорт здоровья и памяти (порт проверок веб-версии goals-health.test.js).
/// Все данные вымышленные.
final class DayCycleTests: XCTestCase {
    let day = "2026-12-07"

    static let exportXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <HealthData locale="ru_RU">
     <ExportDate value="2026-12-07 09:00:00 +0100"/>
     <Record type="HKQuantityTypeIdentifierStepCount" sourceName="iPhone" unit="count" startDate="2020-01-01 10:00:00 +0100" endDate="2020-01-01 10:10:00 +0100" value="999"/>
     <Record type="HKQuantityTypeIdentifierStepCount" sourceName="iPhone" unit="count" startDate="2026-12-06 10:00:00 +0100" endDate="2026-12-06 10:30:00 +0100" value="3000">
      <MetadataEntry key="x" value="y"/>
     </Record>
     <Record type="HKQuantityTypeIdentifierStepCount" sourceName="iPhone" unit="count" startDate="2026-12-06 11:00:00 +0100" endDate="2026-12-06 11:30:00 +0100" value="2000"/>
     <Record type="HKQuantityTypeIdentifierStepCount" sourceName="Mi Fitness" unit="count" startDate="2026-12-06 10:00:00 +0100" endDate="2026-12-06 10:30:00 +0100" value="6000"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="Mi Fitness" startDate="2026-12-06 23:30:00 +0100" endDate="2026-12-07 02:00:00 +0100" value="HKCategoryValueSleepAnalysisAsleepCore"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="Mi Fitness" startDate="2026-12-07 01:30:00 +0100" endDate="2026-12-07 04:40:00 +0100" value="HKCategoryValueSleepAnalysisAsleepDeep"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="Mi Fitness" startDate="2026-12-06 23:00:00 +0100" endDate="2026-12-07 08:00:00 +0100" value="HKCategoryValueSleepAnalysisInBed"/>
     <Record type="HKQuantityTypeIdentifierHeartRate" sourceName="Mi Fitness" unit="count/min" startDate="2026-12-07 08:04:00 +0100" endDate="2026-12-07 08:04:00 +0100" value="60"/>
     <Record type="HKQuantityTypeIdentifierHeartRate" sourceName="Mi Fitness" unit="count/min" startDate="2026-12-07 08:03:00 +0100" endDate="2026-12-07 08:03:00 +0100" value="80"/>
     <Record type="HKQuantityTypeIdentifierRestingHeartRate" sourceName="Mi Fitness" unit="count/min" startDate="2026-12-07 07:00:00 +0100" endDate="2026-12-07 07:00:00 +0100" value="64"/>
     <Workout workoutActivityType="HKWorkoutActivityTypeRunning" duration="32.5" durationUnit="min" sourceName="Mi Fitness" startDate="2026-12-05 18:00:00 +0100" endDate="2026-12-05 18:32:30 +0100">
      <WorkoutStatistics type="x"/>
     </Workout>
    </HealthData>
    """

    func testAppleExportScannerAcrossChunkBoundaries() {
        let bytes = Data(Self.exportXML.utf8)
        // Режем на куски по 37 байт: теги разрываются посередине, результат должен совпасть.
        let s = AppleHealthScanner(since: "2026-10-08")
        var i = 0
        while i < bytes.count { s.feed(bytes.subdata(in: i..<min(i + 37, bytes.count))); i += 37 }
        let rows = s.finish()
        XCTAssertNil(rows["2020-01-01"], "старше периода не берётся")
        XCTAssertEqual(rows["2026-12-06"]?.steps, 6000, "шаги iPhone и браслета не складываются")
        XCTAssertEqual(rows["2026-12-07"]?.sleepHours ?? 0, 5 + 10.0 / 60, accuracy: 0.01, "сон: объединение фаз, без «в кровати»")
        XCTAssertEqual(rows["2026-12-07"]?.hrAvg, 70)
        XCTAssertEqual(rows["2026-12-07"]?.restingHr, 64)
        XCTAssertEqual(rows["2026-12-05"]?.workoutMin, 33)
        XCTAssertTrue(s.sourceNames.contains("Mi Fitness"))
        XCTAssertEqual(s.records, 9)
    }

    func testTimeParsingWithOffset() {
        XCTAssertEqual(AppleHealthScanner.time("1970-01-01 01:00:00 +0100"), 0)
        XCTAssertEqual(AppleHealthScanner.time("2026-12-07 02:00:00 +0100")! - AppleHealthScanner.time("2026-12-06 23:30:00 +0100")!, 9000)
    }

    func testCsvAndJsonImportKeepManualValues() throws {
        let rows = try HealthImport.parseText("дата;сон;шаги;тренировки;пульс;покой\n06.12.2026;6,5;8 400;40;72;58\n2026-12-07;5;;;;")
        XCTAssertEqual(rows["2026-12-06"], HealthRow(sleepHours: 6.5, steps: 8400, workoutMin: 40, hrAvg: 72, restingHr: 58))
        XCTAssertEqual(rows["2026-12-07"]?.sleepHours, 5)
        let json = try HealthImport.parseText(#"[{"date":"2026-12-05","sleep":7.2,"restingHeartRate":55}]"#)
        XCTAssertEqual(json["2026-12-05"]?.restingHr, 55)

        let manual = HealthMetric(date: "2026-12-06", type: HealthType.sleepHours.rawValue, value: 8, source: HealthSource.manual)
        let r = HealthImport.metrics(rows, source: HealthSource.csv, existing: [manual])
        XCTAssertEqual(r.kept, 1, "ручной сон не перезаписан")
        XCTAssertFalse(r.save.contains { $0.date == "2026-12-06" && $0.type == HealthType.sleepHours.rawValue })
        XCTAssertTrue(r.save.contains { $0.type == HealthType.exerciseMin.rawValue && $0.value == 40 })
    }

    func data(sleep: Double? = nil, healthSleep: Double? = nil, rhrToday: Double? = nil) -> LifeData {
        var d = LifeData()
        if let sleep { d.checkIns = [CheckIn(date: day, sleepHours: sleep, energy: 6, mood: 6, morningDone: true)] }
        if let healthSleep { d.health.append(HealthMetric(date: day, type: HealthType.sleepHours.rawValue, value: healthSleep, source: HealthSource.healthKit)) }
        for i in 1...7 { d.health.append(HealthMetric(date: Days.add(day, days: -i), type: HealthType.hrRest.rawValue, value: 56, source: HealthSource.healthKit)) }
        if let rhrToday { d.health.append(HealthMetric(date: day, type: HealthType.hrRest.rawValue, value: rhrToday, source: HealthSource.healthKit)) }
        return d
    }

    func testMinimumModeFromHealthSleepAndRestingPulse() {
        let a = DayCycle.adjust(data(healthSleep: 5.5), recoveryEnabled: false, date: day)
        XCTAssertTrue(a.minimum)
        XCTAssertEqual(a.maxTasks, 3)
        XCTAssertEqual(a.mode, .gentle)
        XCTAssertEqual(a.sleepSource, "Apple Health")
        XCTAssertTrue(a.reasons[0].contains("меньше 6 ч"))

        let p = DayCycle.adjust(data(sleep: 7.5, rhrToday: 64), recoveryEnabled: false, date: day)
        XCTAssertTrue(p.minimum, "пульс в покое на 8 выше нормы")
        XCTAssertTrue(p.reasons.contains { $0.contains("Пульс в покое 64 при обычных 56") })

        let ok = DayCycle.adjust(data(sleep: 7.5, rhrToday: 57), recoveryEnabled: false, date: day)
        XCTAssertFalse(ok.minimum)
    }

    func testYesterdayResultReducesCapacityAndAvailableTimeCaps() {
        var d = data(sleep: 7.5)
        d.checkIns.insert(CheckIn(date: Days.add(day, days: -1), eveningDone: true, resultPlanned: 6, resultDone: 2), at: 0)
        d.checkIns[1].availableMin = 120
        let a = DayCycle.adjust(d, recoveryEnabled: false, date: day)
        XCTAssertEqual(a.factor, 0.85)
        XCTAssertEqual(a.availableMin, 120)
        let tasks = (1...5).map { TaskItem(id: Int64($0), title: "Задача \($0)", date: day, estimateMin: 45) }
        let plan = PlanBuilder.build(tasks: tasks, mode: a.mode, dayStart: 540, dayEnd: 1080, lunch: 780, nowMin: 540,
                                     options: PlanOptions(factor: a.factor, capMin: a.availableMin, maxTasks: a.maxTasks))
        XCTAssertLessThanOrEqual(plan.plannedMin, 120)
        XCTAssertFalse(plan.overflow.isEmpty)
        XCTAssertTrue(plan.overflow.allSatisfy { plan.why[$0.id]?.contains("ёмкость") ?? false })
    }

    func testMinimumKeepsThreeTasksPlusShortActions() {
        var tasks = (1...5).map { TaskItem(id: Int64($0), title: "Задача \($0)", date: day, priority: 3, estimateMin: 20) }
        tasks.append(TaskItem(id: 9, title: "Прогулка 15 мин", date: day, estimateMin: 15, action: "1:2", actionMin: true))
        let plan = PlanBuilder.build(tasks: tasks, mode: .gentle, dayStart: 540, dayEnd: 1080, lunch: 780, nowMin: 540,
                                     options: PlanOptions(maxTasks: 3))
        let placed = Set(plan.blocks.compactMap(\.taskId))
        XCTAssertTrue(placed.contains(9), "короткое действие цели не вытесняется")
        XCTAssertEqual(placed.subtracting([9]).count, 3)
        XCTAssertEqual(plan.overflow.count, 2)
        XCTAssertTrue(plan.why[plan.overflow[0].id]!.contains("посильный минимум"))
    }

    func testGoalActionsCreatedThenShortenedAfterBadSleep() {
        var d = LifeData()
        d.goals = [Goal(id: 1, title: "Продажи", daily: [DailyAction(id: 2, title: "4 касания с клиентами", min: "1 касание", est: 60, main: true)])]
        d.checkIns = [CheckIn(date: day, sleepHours: 7.5, energy: 7, mood: 7, morningDone: true)]
        let first = DayCycle.syncGoalActions(d, recoveryEnabled: false, date: day)
        XCTAssertEqual(first.save.count, 1)
        XCTAssertEqual(first.save[0].title, "4 касания с клиентами")
        XCTAssertEqual(first.save[0].priority, 3)
        XCTAssertEqual(first.save[0].action, "1:2")

        var t = first.save[0]; t.id = 10
        d.tasks = [t]
        XCTAssertTrue(DayCycle.syncGoalActions(d, recoveryEnabled: false, date: day).save.isEmpty, "повторно не создаётся")

        // Позже пришли данные: спал 5 ч → короткий вариант.
        d.checkIns[0].sleepHours = 5
        let second = DayCycle.syncGoalActions(d, recoveryEnabled: false, date: day)
        XCTAssertEqual(second.save.first?.title, "1 касание")
        XCTAssertTrue(second.save.first?.actionMin ?? false)
        XCTAssertTrue(second.changes[0].contains("→ «1 касание»"))
    }

    func testWeekProgressManualAndAuto() {
        var d = LifeData()
        let ws = Days.weekStart(day)
        var g = Goal(id: 1, title: "Форма", weekly: [WeeklyTarget(id: 5, title: "Касаний", target: 20), WeeklyTarget(id: 6, title: "Сон", target: 5, auto: .sleep7)])
        g.weekLog = [ws: ["5": 7]]
        d.goals = [g]
        d.health = [HealthMetric(date: ws, type: HealthType.sleepHours.rawValue, value: 7.4, source: HealthSource.healthKit)]
        d.checkIns = [CheckIn(date: Days.add(ws, days: 1), sleepHours: 6)]
        XCTAssertEqual(DayCycle.weekProgress(g, g.weekly[0], date: day, data: d), 7)
        XCTAssertEqual(DayCycle.weekProgress(g, g.weekly[1], date: day, data: d), 1)
    }

    func testGoalRoundTripKeepsMetricWeeklyDaily() throws {
        let g = Goal(id: 3, title: "Доход", metric: GoalMetric(name: "Доход", unit: "€", target: 20000, current: 4500),
                     weekly: [WeeklyTarget(id: 1, title: "КП", target: 5)], daily: [DailyAction(id: 2, title: "Звонки", min: "1 звонок", est: 30)],
                     weekLog: ["2026-12-07": ["1": 2]], sensitive: true)
        let json = try JSONSerialization.data(withJSONObject: g.dict)
        let back = try Goal(dict: JSONSerialization.jsonObject(with: json) as! JSONDict)
        XCTAssertEqual(back, g)
        // Старый формат (Android) без новых полей читается.
        XCTAssertEqual(try Goal(dict: ["id": 1, "title": "Старая"]).weekly, [])
    }

    func testMemoryExtractionClassifiesAndFlagsStale() {
        let text = """
        - Хочу выйти на доход 20 000 € в месяц.
        - Каждый день встаю в 7:00.
        - Не работаю по воскресеньям.
        - Люблю шахматы по вечерам.
        - Раньше курил, бросил в 2019 году.
        - Живу в Лиссабоне. Работаю в продажах.
        - Каждый день встаю в 7:00.
        """
        let r = MemoryImport.extract(text, today: day)
        XCTAssertEqual(r.chess, 1)
        XCTAssertEqual(r.items.filter { $0.text == "Каждый день встаю в 7:00." }.count, 1, "дубликаты убраны")
        XCTAssertEqual(r.items.first { $0.text.hasPrefix("Хочу") }?.kind, .goal)
        XCTAssertEqual(r.items.first { $0.text.hasPrefix("Каждый") }?.kind, .habit)
        XCTAssertEqual(r.items.first { $0.text.hasPrefix("Не работаю") }?.kind, .constraint)
        let old = r.items.first { $0.text.hasPrefix("Раньше") }!
        XCTAssertFalse(old.accept, "похожее на прошлое не отмечено")
        XCTAssertTrue(r.items.contains { $0.text == "Работаю в продажах." }, "предложения разделены")

        let applied = MemoryImport.apply(r.items)
        XCTAssertEqual(applied.goals.count, 1)
        XCTAssertTrue(applied.memories.contains { $0.category == "CONSTRAINT" && $0.pinned && $0.source == "IMPORT" })
        XCTAssertFalse(applied.memories.contains { $0.content.hasPrefix("Раньше") })
    }

    func testMemoryJsonDatesMarkOldFacts() {
        let r = MemoryImport.extract(#"[{"content":"Работаю в банке","created_at":"2024-01-10"},{"text":"Живу у моря"}]"#, today: day)
        XCTAssertEqual(r.items.count, 2)
        XCTAssertTrue(r.items[0].stale.contains("старше полугода"))
        XCTAssertTrue(r.items[1].accept)
    }

    func testDirectionsBecomeGoalsWithActions() {
        let items = DayCycle.directionProposals()
        XCTAssertEqual(items.count, 5)
        let a = MemoryImport.apply(items)
        XCTAssertEqual(a.goals.count, 5)
        XCTAssertEqual(a.recoveryLabel, "Каннабис")
        XCTAssertEqual(a.goals.first { $0.title.hasPrefix("Доход") }?.metric?.target, 20000)
        XCTAssertFalse(a.goals.first { $0.title.hasPrefix("GIDROK") }!.daily.isEmpty)
    }

    func testStoreKeepsPlanLogReviewAndHealthSync() throws {
        let s = try LifeStore(path: nil, cipher: AESGCMCipher(keyData: AESGCMCipher.randomKey()))
        try s.logPlan(["Добавлено «Прогулка» — ежедневное действие."], date: day)
        try s.save(ReviewBatch(items: [ReviewItem(id: 7, kind: .habit, text: "Встаю в 7")], chess: 2))
        let r = try s.importHealth(["2026-12-06": HealthRow(sleepHours: 7, steps: 9000)], source: HealthSource.appleExport, note: "файл", current: s.load())
        XCTAssertEqual(r.values, 2)
        var d = try s.load()
        XCTAssertEqual(d.planLog(day).count, 1)
        XCTAssertEqual(d.review.items.first?.text, "Встаю в 7")
        XCTAssertEqual(d.review.chess, 2)
        XCTAssertEqual(d.healthSyncs.first?.values, 2)
        XCTAssertEqual(d.health(for: "2026-12-06")[HealthType.steps.rawValue], 9000)

        let applied = try s.applyReview(d.review.items)
        XCTAssertEqual(applied.memories.count, 1)
        d = try s.load()
        XCTAssertTrue(d.review.items.isEmpty)
        XCTAssertEqual(d.memories.first?.category, "HABIT")
    }

    func testEveningSavesResultsWeeklyMetricAndMovesWithReason() throws {
        let s = try LifeStore(path: nil, cipher: AESGCMCipher(keyData: AESGCMCipher.randomKey()))
        try s.save(Goal(title: "Продажи", metric: GoalMetric(name: "Доход", unit: "€", target: 20000), weekly: [WeeklyTarget(id: 4, title: "КП", target: 5)]))
        let a = try s.save(TaskItem(title: "Позвонить", date: day))
        var b = try s.save(TaskItem(title: "Отчёт", date: day)); b.done = true; try s.save(b)
        var d = try s.load()
        let gid = d.goals[0].id
        try s.saveEvening(CheckIn(date: day, lessons: ""), options: .init(moveUnfinishedIds: [a.id], focusAsTask: false, lessonsToMemory: false,
                                                                          weeklyAdds: [gid: [4: 2]], metricValues: [gid: 5000]),
                          tasks: d.tasks, goals: d.goals)
        d = try s.load()
        let c = d.checkIn(day)!
        XCTAssertEqual(c.resultPlanned, 2)
        XCTAssertEqual(c.resultDone, 1)
        XCTAssertEqual(d.goals[0].weekLog[Days.weekStart(day)]?["4"], 2)
        XCTAssertEqual(d.goals[0].metric?.current, 5000)
        XCTAssertEqual(d.goals[0].progress, 25)
        let moved = d.tasks.first { $0.id == a.id }!
        XCTAssertEqual(moved.date, Days.add(day, days: 1))
        XCTAssertTrue(moved.why.contains("не выполнено"))
        XCTAssertEqual(d.planLog(Days.add(day, days: 1)).count, 1)
    }
}
