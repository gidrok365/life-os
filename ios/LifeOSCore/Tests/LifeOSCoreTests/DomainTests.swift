import XCTest
@testable import LifeOSCore

// Порт app/src/test/.../DomainTests.kt 1:1.

final class VoiceParserTests: XCTestCase {
    func testSpecExamplePhrase() {
        let p = VoiceParser.parse("Сегодня плохо спал, настроение четыре из десяти, нужно отправить коммерческое предложение и позвонить клиенту")
        XCTAssertEqual(p.sleepQuality, 3)
        XCTAssertEqual(p.mood, 4)
        XCTAssertEqual(p.tasks, ["Отправить коммерческое предложение", "Позвонить клиенту"])
    }

    func testDigitsAndScales() {
        let p = VoiceParser.parse("спал 6 часов, энергия 7, стресс 8 из 10, настроение 3 из 5")
        XCTAssertEqual(p.sleepHours!, 6, accuracy: 0.01)
        XCTAssertEqual(p.energy, 7)
        XCTAssertEqual(p.stress, 8)
        XCTAssertEqual(p.mood, 6) // 3 из 5 → 6 из 10
    }

    func testNonVerbFragmentsAreMergedIntoPreviousTask() {
        XCTAssertEqual(VoiceParser.extractTasks("Надо подготовить отчёт и презентацию, потом позвонить маме"),
                       ["Подготовить отчёт и презентацию", "Позвонить маме"])
    }

    func testNoTriggerNoTasks() {
        XCTAssertTrue(VoiceParser.parse("Отличный день, всё хорошо").tasks.isEmpty)
        XCTAssertFalse(VoiceParser.parse("Отличный день").hasMetrics)
    }
}

final class LocalEngineTests: XCTestCase {
    func testReadinessIsNullWithoutData() {
        XCTAssertNil(LocalEngine.readiness(nil))
        XCTAssertNil(LocalEngine.readiness(CheckIn(date: "2026-01-01")))
    }

    func testReadinessRangesAndModes() {
        let good = CheckIn(date: "d", sleepHours: 8, sleepQuality: 9, energy: 9, mood: 9, stress: 2)
        let bad = CheckIn(date: "d", sleepHours: 4.5, sleepQuality: 2, energy: 2, mood: 3, stress: 9)
        let g = LocalEngine.readiness(good)!, b = LocalEngine.readiness(bad)!
        XCTAssertGreaterThanOrEqual(g, 75, "good=\(g)")
        XCTAssertLessThan(b, 50, "bad=\(b)")
        XCTAssertEqual(LocalEngine.mode(g), .peak)
        XCTAssertEqual(LocalEngine.mode(b), .gentle)
    }

    func testHealthSleepUsedWhenSurveyMissing() {
        XCTAssertNotNil(LocalEngine.readiness(nil, health: ["SLEEP_HOURS": 7]))
    }

    func testPearsonPerfectCorrelation() {
        XCTAssertEqual(LocalEngine.pearson([1, 2, 3, 4, 5], [2, 4, 6, 8, 10])!, 1.0, accuracy: 1e-9)
    }

    func testPatternsDetectSleepMoodLink() {
        let history = (0..<14).map { i -> CheckIn in
            let sleep: Double = i % 2 == 0 ? 5 : 8
            return CheckIn(date: Days.add("2026-01-05", days: i), sleepHours: sleep, energy: 5, mood: sleep < 6 ? 4 : 8, stress: 5)
        }
        let p = LocalEngine.patterns(history, tasks: [])
        XCTAssertTrue(p.contains { $0.contains("Сон и настроение") }, p.joined(separator: "; "))
    }

    func testRecommendationsAskForSurveyFirst() {
        XCTAssertTrue(LocalEngine.recommendations(DayContext(checkIn: nil)).first!.contains("утреннего опроса"))
    }

    func testLocalChatNeverPlansOverSafety() {
        let reply = LocalEngine.chatReply("не хочу жить, какой план на сегодня", ctx: DayContext(checkIn: nil), patterns: [], lastSummary: nil)
        XCTAssertTrue(reply.contains("112") || reply.contains("116"))
    }
}

final class PlanBuilderTests: XCTestCase {
    func t(_ id: Int64, _ est: Int, _ pr: Int = 2, _ en: Int = 2) -> TaskItem {
        TaskItem(id: id, title: "T\(id)", date: "d", priority: pr, estimateMin: est, energy: en)
    }

    func assertNoOverlap(_ plan: PlanResult, file: StaticString = #filePath, line: UInt = #line) {
        for (a, b) in zip(plan.blocks, plan.blocks.dropFirst()) {
            XCTAssertLessThanOrEqual(a.end, b.start, "\(a) пересекается с \(b)", file: file, line: line)
        }
    }

    func testPlacesLunchBreaksAndRespectsCapacity() {
        let tasks = [t(1, 60, 3, 3)] + (2...10).map { t(Int64($0), 60) }
        let plan = PlanBuilder.build(tasks: tasks, mode: .normal, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 480)
        XCTAssertEqual(plan.blocks.first { $0.kind == .task }?.taskId, 1) // главная и тяжёлая — первой
        XCTAssertTrue(plan.blocks.contains { $0.kind == .lunch })
        XCTAssertTrue(plan.blocks.contains { $0.kind == .breakTime })
        XCTAssertFalse(plan.overflow.isEmpty)
        XCTAssertLessThanOrEqual(plan.plannedMin, plan.capacityMin)
        assertNoOverlap(plan)
        XCTAssertLessThanOrEqual(plan.blocks.last!.end, 1140)
    }

    func testGentleModeHasLessCapacity() {
        let tasks = (1...12).map { t(Int64($0), 45) }
        let normal = PlanBuilder.build(tasks: tasks, mode: .normal, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 540)
        let gentle = PlanBuilder.build(tasks: tasks, mode: .gentle, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 540)
        XCTAssertLessThan(gentle.plannedMin, normal.plannedMin)
    }

    func testStartsFromNowAndSkipsDoneTasks() {
        var done = t(2, 30); done.done = true
        let plan = PlanBuilder.build(tasks: [t(1, 30), done], mode: .normal, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 902)
        XCTAssertEqual(plan.blocks.first!.start, 905)
        XCTAssertEqual(plan.blocks.filter { $0.kind == .task }.count, 1)
    }

    // Новое: закреплённое время (из веб-версии).

    func pinned(_ id: Int64, at start: Int, _ est: Int) -> TaskItem {
        TaskItem(id: id, title: "P\(id)", date: "d", priority: 1, estimateMin: est, energy: 1, startMin: start, fixed: true)
    }

    func testPinnedTaskStaysAtItsTimeAndOthersFlowAround() {
        let tasks = [pinned(100, at: 600, 60)] + (1...4).map { t(Int64($0), 45) }
        let plan = PlanBuilder.build(tasks: tasks, mode: .peak, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 500)
        let p = plan.blocks.first { $0.taskId == 100 }!
        XCTAssertEqual(p.kind, .pinned)
        XCTAssertEqual(p.start, 600)
        XCTAssertEqual(p.end, 660)
        assertNoOverlap(plan)
        // До закреплённой задачи 60 минут: влезает одна задача на 45 мин, следующая — после 11:00.
        let tasksBefore = plan.blocks.filter { $0.kind == .task && $0.end <= 600 }
        XCTAssertEqual(tasksBefore.count, 1)
        XCTAssertEqual(plan.blocks.filter { $0.kind == .task }.count, 4)
    }

    func testPinnedTaskIsNeverMovedEvenAtLunchTime() {
        let tasks = [pinned(100, at: 780, 30)] + (1...6).map { t(Int64($0), 60) }
        let plan = PlanBuilder.build(tasks: tasks, mode: .peak, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 500)
        XCTAssertEqual(plan.blocks.first { $0.taskId == 100 }?.start, 780)
        let lunch = plan.blocks.first { $0.kind == .lunch }!
        XCTAssertTrue(lunch.end <= 780 || lunch.start >= 810, "обед не должен пересекать закреплённую задачу: \(lunch)")
        assertNoOverlap(plan)
    }

    func testDonePinnedTaskIsNotInPlanAndPastPinnedStillShown() {
        var done = pinned(100, at: 600, 30); done.done = true
        let past = pinned(101, at: 560, 20)
        let plan = PlanBuilder.build(tasks: [done, past, t(1, 30)], mode: .normal, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 620)
        XCTAssertNil(plan.blocks.first { $0.taskId == 100 })
        XCTAssertEqual(plan.blocks.first { $0.taskId == 101 }?.start, 560)
        XCTAssertGreaterThanOrEqual(plan.blocks.first { $0.taskId == 1 }!.start, 620)
    }

    func testBreakNeverOverlapsPinned() {
        let tasks = [pinned(100, at: 630, 30)] + [t(1, 90), t(2, 30), t(3, 30)]
        let plan = PlanBuilder.build(tasks: tasks, mode: .normal, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 540)
        assertNoOverlap(plan)
        XCTAssertEqual(plan.blocks.first { $0.taskId == 100 }?.start, 630)
    }
}

final class SafetyTests: XCTestCase {
    func testDangerSymptomsTriggerMedicalAlert() {
        XCTAssertEqual(Safety.checkSymptoms(["SEIZURE"])?.level, .medical)
        XCTAssertEqual(Safety.checkSymptoms(["SELF_HARM"])?.level, .crisis)
        XCTAssertNil(Safety.checkSymptoms(["HEADACHE", "INSOMNIA"]))
    }

    func testTextDetection() {
        XCTAssertEqual(Safety.checkText("со вчера сильные судороги")?.level, .medical)
        XCTAssertEqual(Safety.checkText("Иногда думаю, что не хочу жить")?.level, .crisis)
        XCTAssertNil(Safety.checkText("Нужно отправить предложение клиенту"))
    }
}

final class ContextBuilderTests: XCTestCase {
    func testRespectsCategoriesAndNeverSendsDisallowedData() {
        var data = ContextData()
        data.checkIns = [CheckIn(date: "2026-01-01", mood: 5)]
        data.journal = [JournalEntry(date: "2026-01-01", text: "СЕКРЕТНАЯ ЗАПИСЬ")]
        data.memories = [MemoryItem(content: "Любит работать утром"), MemoryItem(content: "ЛИЧНЫЙ ФАКТ", sensitive: true)]
        let ctx = ContextBuilder.build(data, allowed: [.checkins, .memory], question: "как работать утром", today: "2026-01-01")
        XCTAssertTrue(ctx.contains("настроение 5"))
        XCTAssertTrue(ctx.contains("Любит работать утром"))
        XCTAssertFalse(ctx.contains("СЕКРЕТНАЯ ЗАПИСЬ"))
        XCTAssertFalse(ctx.contains("ЛИЧНЫЙ ФАКТ"))
    }

    func testContextIsBounded() {
        var data = ContextData()
        data.memories = (1...500).map { MemoryItem(id: Int64($0), content: String(repeating: "факт номер \($0) ", count: 20)) }
        let ctx = ContextBuilder.build(data, allowed: Set(DataCategory.allCases), question: "факт", today: "2026-01-01")
        XCTAssertLessThanOrEqual(ctx.count, ContextBuilder.maxChars + 50)
    }

    func testRelevantMemoriesPreferOverlapAndPinned() {
        let m = [
            MemoryItem(id: 1, content: "Любит плавание", updatedAt: 1),
            MemoryItem(id: 2, content: "Работает над коммерческими предложениями", updatedAt: 1),
            MemoryItem(id: 3, content: "Важно: не звонить после 21:00", pinned: true, updatedAt: 1),
        ]
        let r = ContextBuilder.relevantMemories(m, question: "как подготовить коммерческое предложение", limit: 2)
        XCTAssertEqual(Set(r.map(\.id)), [2, 3])
    }

    func testMemorySuggestionsAreExtracted() {
        let (clean, mems) = ContextBuilder.extractMemorySuggestions("Совет.\n[[ЗАПОМНИТЬ: предпочитает утренние тренировки]]")
        XCTAssertEqual(clean, "Совет.")
        XCTAssertEqual(mems, ["предпочитает утренние тренировки"])
    }

    func testRecommendationSplit() {
        XCTAssertEqual(ContextBuilder.splitRecommendations("Вот:\n- Первое\n2. **Второе**\nтекст"), ["Первое", "Второе"])
    }
}

final class AiProtocolTests: XCTestCase {
    let msgs = [AiMessage(role: "user", text: "привет"), AiMessage(role: "assistant", text: "ок"), AiMessage(role: "user", text: "план?")]
    func obj(_ d: Data) -> [String: Any] { try! JSONSerialization.jsonObject(with: d) as! [String: Any] }

    func testAnthropicRoundTrip() throws {
        let body = obj(AiProtocol.anthropicBody(model: "m", system: "sys", messages: msgs))
        XCTAssertEqual(body["system"] as? String, "sys")
        XCTAssertEqual((body["messages"] as? [Any])?.count, 3)
        let r = try AiProtocol.parseAnthropic(Data(#"{"content":[{"type":"text","text":"Ответ"}],"usage":{"input_tokens":10,"output_tokens":5}}"#.utf8))
        XCTAssertEqual(r.text, "Ответ")
        XCTAssertEqual(r.inputTokens + r.outputTokens, 15)
    }

    func testOpenAiRoundTrip() throws {
        let body = obj(AiProtocol.openAiBody(model: "m", system: "sys", messages: msgs))
        XCTAssertEqual(((body["messages"] as? [[String: Any]])?.first)?["role"] as? String, "system")
        let r = try AiProtocol.parseOpenAi(Data(#"{"choices":[{"message":{"content":"Да"}}],"usage":{"prompt_tokens":3,"completion_tokens":1}}"#.utf8))
        XCTAssertEqual(r.text, "Да")
    }

    func testGeminiRoundTrip() throws {
        let body = obj(AiProtocol.geminiBody(system: "sys", messages: msgs))
        XCTAssertEqual((body["contents"] as? [[String: Any]])?[1]["role"] as? String, "model")
        let r = try AiProtocol.parseGemini(Data(#"{"candidates":[{"content":{"parts":[{"text":"Привет"}]}}],"usageMetadata":{"promptTokenCount":4,"candidatesTokenCount":2}}"#.utf8))
        XCTAssertEqual(r.text, "Привет")
    }

    func testCleartextOnlyForLocalNetwork() {
        XCTAssertTrue(AiProtocol.isAllowedBaseUrl("http://192.168.1.10:11434/v1"))
        XCTAssertTrue(AiProtocol.isAllowedBaseUrl("http://localhost:1234/v1"))
        XCTAssertTrue(AiProtocol.isAllowedBaseUrl("https://my-proxy.example.com/v1"))
        XCTAssertFalse(AiProtocol.isAllowedBaseUrl("http://example.com/v1"))
        XCTAssertFalse(AiProtocol.isAllowedBaseUrl("http://172.40.0.1/v1"))
        XCTAssertFalse(AiProtocol.isAllowedBaseUrl("ftp://192.168.1.1"))
    }

    func testCloudGatesAndFreeTier() {
        var s = AppSettings()
        s.aiProvider = .anthropic
        XCTAssertNotNil(AiProtocol.cloudBlockReason(s, hasKey: true)) // нет согласия
        s.cloudConsent = true
        XCTAssertNotNil(AiProtocol.cloudBlockReason(s, hasKey: false))
        XCTAssertNil(AiProtocol.cloudBlockReason(s, hasKey: true))
        s.usageMonth = AiProtocol.currentMonth(); s.tokensThisMonth = 3_000_000; s.pricePerMTokensEur = 1; s.monthlyBudgetEur = 2
        XCTAssertTrue(AiProtocol.cloudBlockReason(s, hasKey: true)!.contains("лимит"))
        s.allowedCategories = [.checkins, .journal, .health]
        s.freeTier = true
        XCTAssertEqual(AiProtocol.effectiveCategories(s), [.checkins])
        s.sensitiveOnFreeTierConsent = true
        XCTAssertEqual(AiProtocol.effectiveCategories(s), [.checkins, .journal, .health])
    }
}

final class BackupCryptoTests: XCTestCase {
    func testRoundTrip() throws {
        let data = Data(String(repeating: "Дневник: тест ✓", count: 1000).utf8)
        let enc = try BackupCrypto.encrypt(data, password: "пароль-123")
        XCTAssertTrue(BackupCrypto.isBackup(enc))
        XCTAssertEqual(try BackupCrypto.decrypt(enc, password: "пароль-123"), data)
    }

    func testWrongPasswordRejected() throws {
        let enc = try BackupCrypto.encrypt(Data("x".utf8), password: "correct-pass")
        XCTAssertThrowsError(try BackupCrypto.decrypt(enc, password: "wrong-pass")) {
            XCTAssertEqual($0 as? BackupCrypto.Failure, .wrongPassword)
        }
    }

    func testCiphertextDoesNotContainPlaintext() throws {
        let enc = try BackupCrypto.encrypt(Data("SECRET_MARKER_12345".utf8), password: "pass-pass")
        XCTAssertNil(String(decoding: enc, as: UTF8.self).range(of: "SECRET_MARKER"))
    }

    func testPbkdf2KnownVector() {
        // RFC 7914 §11: PBKDF2-HMAC-SHA256("passwd", "salt", 1, 64)
        let out = BackupCrypto.pbkdf2SHA256(password: Data("passwd".utf8), salt: Data("salt".utf8), iterations: 1, length: 64)
        XCTAssertEqual(out.map { String(format: "%02x", $0) }.joined(),
                       "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783")
    }
}
