import SwiftUI
import LifeOSCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(SleepModel.self) private var sleep
    @State private var showMorning = false
    @State private var showEvening = false
    @State private var editing: TaskItem?
    @State private var showDial = false

    var greeting: String {
        let g = Days.greeting(model.nowMin)
        return model.settings.userName.isEmpty ? g : "\(g), \(model.settings.userName)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(greeting).font(Typo.display).foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(Days.pretty(model.today)).font(Typo.body).foregroundStyle(Palette.text2)
                }

                // Медицинская помощь важнее продуктивности: баннер поверх всего планирования.
                if let alert = model.safetyAlert { SafetyBanner(alert: alert) }

                LifeWheel(editing: $editing)
                QuickEnergy(showMorning: $showMorning)

                if model.nextStep == .evening || model.nextStep == .done { nextAction }
                topTasksSection
                HStack(spacing: Space.s) {
                    Button { model.courseSection = "finance"; model.tab = .course } label: {
                        Label("Финансы", systemImage: "wallet.pass.fill")
                    }.buttonStyle(.secondary)
                    Button { showEvening = true } label: {
                        Label("Итоги", systemImage: "moon.stars.fill")
                    }.buttonStyle(.secondary)
                }
                sleepCard
                DisclosureGroup("Ритм дня", isExpanded: $showDial) { hero }
                    .font(Typo.headline)

                recommendationsSection

                if model.settings.recoveryEnabled, let days = model.recoveryDays {
                    NavigationLink { RecoveryView() } label: {
                        Card {
                            HStack(spacing: Space.m) {
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text("\(days)").font(Typo.metric).foregroundStyle(Palette.rest)
                                    Text("дней без «\(model.settings.recoveryLabel.lowercased())»").font(Typo.caption).foregroundStyle(Palette.text2)
                                }
                                Spacer()
                                Text("Отметить день").font(Typo.body.weight(.medium)).foregroundStyle(Palette.rest)
                                Image(systemName: "chevron.right").foregroundStyle(Palette.text2).accessibilityHidden(true)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recoveryCard")
                }

                NavigationLink { AssistantView() } label: {
                    Card(level: .row) {
                        HStack(spacing: Space.s) {
                            Image(systemName: "bubble.left.and.text.bubble.right").foregroundStyle(Palette.focus).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Спросить ассистента").font(Typo.headline).foregroundStyle(Palette.text)
                                Text(model.settings.aiProvider == .local ? "Локально, без сети" : model.settings.aiProvider.title)
                                    .font(Typo.caption).foregroundStyle(Palette.text2)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Palette.text2).accessibilityHidden(true)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("openAssistant")
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showMorning) { NavigationStack { CheckInView() } }
        .sheet(isPresented: $showEvening) { NavigationStack { EveningView() } }
        .sheet(item: $editing) { t in NavigationStack { TaskEditor(task: t) } }
        .refreshable { await model.generateRecommendations() }
    }

    // MARK: Герой: циферблат дня

    var hero: some View {
        Card(level: .hero, padding: Space.l) {
            VStack(alignment: .center, spacing: Space.m) {
                DayDial(readiness: model.readiness, mode: model.mode, blocks: model.plan.blocks, nowMin: model.nowMin,
                        size: 232)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(model.readiness == nil ? LocalEngine.readinessLabel(nil) : model.mode.title)
                        .font(Typo.headline).foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.readiness != nil {
                        Text(model.mode.hint).font(Typo.body).foregroundStyle(Palette.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if model.dayAdjust.minimum, let r = model.dayAdjust.reasons.first {
                        Text("Посильный минимум: " + r).font(Typo.caption).foregroundStyle(Palette.now)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("minimumReason")
                    }
                    if let next = nextBlock {
                        Label { Text("Дальше: \(next.title) в \(Days.hm(next.start))") } icon: {
                            Image(systemName: "arrow.turn.down.right")
                        }
                        .font(Typo.body.weight(.medium))
                        .foregroundStyle(Palette.now)
                        .padding(.top, Space.xxs)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                legend
            }
        }
    }

    var nextBlock: PlanBlock? {
        model.plan.blocks.first { ($0.kind == .task || $0.kind == .pinned) && $0.end > model.nowMin }
    }

    var legend: some View {
        FlowLayout(spacing: Space.s) {
            legendItem(Palette.focus, "работа")
            legendItem(Palette.rest, "отдых")
            legendItem(Palette.now, "закреплено и сейчас")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }

    func legendItem(_ c: Color, _ t: String) -> some View {
        HStack(spacing: Space.xxs) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t).font(Typo.caption).foregroundStyle(Palette.text2)
        }
    }

    // MARK: Следующее действие

    @ViewBuilder var nextAction: some View {
        switch model.nextStep {
        case .morning:
            Button { showMorning = true } label: { Label("Пройти утренний опрос", systemImage: "sunrise") }
                .buttonStyle(.primary).accessibilityIdentifier("startMorning")
        case .evening:
            Button { showEvening = true } label: { Label("Заполнить вечерний отчёт", systemImage: "moon.stars") }
                .buttonStyle(PrimaryButtonStyle(color: Palette.rest)).accessibilityIdentifier("startEvening")
        case .plan:
            HStack(spacing: Space.s) {
                Button { model.tab = .plan } label: { Label("Открыть план", systemImage: "calendar.day.timeline.left") }
                    .buttonStyle(.primary).accessibilityIdentifier("openPlan")
                Button { showEvening = true } label: { Text("Вечер") }
                    .buttonStyle(.secondary).frame(maxWidth: 120).accessibilityIdentifier("startEvening")
            }
        case .done:
            Card(level: .row, tint: Palette.restSoft) {
                Label("День закрыт. Хорошего отдыха!", systemImage: "checkmark.seal")
                    .font(Typo.body).foregroundStyle(Palette.text)
            }
        }
    }

    // MARK: Главное

    /// Прошлая ночь из раздела «Сон» — кольцо и отбой/подъём; ведёт в раздел.
    var sleepCard: some View {
        let night = sleep.nights.first.flatMap { $0.id == sleep.todayId ? $0 : nil }
        return NavigationLink { SleepView() } label: {
            Card {
                HStack(spacing: Space.m) {
                    if let n = night {
                        let secs = n.inBedOnly ? n.timeInBed : n.asleep
                        NightRing(progress: secs / SleepView.goal, tint: n.inBedOnly ? Palette.rest : Palette.focus, lineWidth: 7) {
                            Image(systemName: "moon.fill").font(.footnote).foregroundStyle(Palette.rest)
                        }
                        .frame(width: 48, height: 48)
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(SleepFormat.duration(secs)).font(Typo.metric).foregroundStyle(Palette.text)
                            Text("\(n.inBedOnly ? "в постели" : "сон") · \(SleepFormat.time(n.bedtime)) – \(SleepFormat.time(n.wake))")
                                .font(Typo.caption).foregroundStyle(Palette.text2)
                        }
                    } else {
                        Image(systemName: "moon.stars").font(.title3).foregroundStyle(Palette.rest).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("Сон").font(Typo.headline).foregroundStyle(Palette.text)
                            Text("Прошлой ночи нет — подключите Apple Health или введите вручную")
                                .font(Typo.caption).foregroundStyle(Palette.text2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: Space.xs)
                    Image(systemName: "chevron.right").foregroundStyle(Palette.text2).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sleepCard")
        .task { await sleep.reload(healthEnabled: model.settings.healthKitEnabled) }
    }

    var topTasksSection: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title: "Главное на сегодня", actionTitle: "Все задачи") { model.tab = .plan }
            let top = Array(model.topTasks.prefix(3))
            if top.isEmpty {
                EmptyState(systemImage: "checklist", title: model.tasksToday.isEmpty ? "Задач на сегодня нет" : "Всё сделано",
                           message: model.tasksToday.isEmpty ? "Добавьте 1–3 главные задачи — план расставит их по времени с учётом вашего состояния."
                                                               : "Можно взять задачу на завтра или закрыть день вечерним отчётом.",
                           actionTitle: "Добавить задачу") { editing = TaskItem(title: "", date: model.today) }
            } else {
                Card(padding: Space.xs) {
                    VStack(spacing: 0) {
                        ForEach(top) { t in
                            TaskRow(task: t, goalTitle: model.goalTitle(t.goalId), onToggle: { model.toggle(t) }, onOpen: { editing = t })
                            if t.id != top.last?.id { Divider().overlay(Palette.hairline).padding(.leading, 56) }
                        }
                    }
                }
            }
        }
    }

    // MARK: Рекомендации

    var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title: "Рекомендации")
            if !model.lastAiNotice.isEmpty {
                Text(model.lastAiNotice).font(Typo.caption).foregroundStyle(Palette.now)
            }
            let recs = model.data.recommendations(for: model.today)
            if recs.isEmpty {
                EmptyState(systemImage: "sparkles", title: "Рекомендаций пока нет",
                           message: "Они строятся по опросу, плану и вашим реакциям на прошлые советы.",
                           actionTitle: "Получить рекомендации") { Task { await model.generateRecommendations() } }
            }
            ForEach(recs) { r in
                Card {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(r.text).font(Typo.body).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                        FlowLayout(spacing: Space.xs) {
                            Chip(title: "Полезно", selected: r.reaction == "HELPFUL", systemImage: "hand.thumbsup") { model.react(r, "HELPFUL") }
                            Chip(title: "Сделал", selected: r.reaction == "DONE", systemImage: "checkmark") { model.react(r, "DONE") }
                            Chip(title: "Не подходит", selected: r.reaction == "USELESS", color: Palette.text2, systemImage: "hand.thumbsdown") { model.react(r, "USELESS") }
                        }
                    }
                }
            }
        }
    }
}
