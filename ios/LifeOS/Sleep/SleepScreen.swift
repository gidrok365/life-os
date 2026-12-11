import SwiftUI
import LifeOSCore

/// Главный экран раздела «Сон».
struct SleepScreen: View {
    @EnvironmentObject private var model: SleepModel
    @State private var showManual = false
    @State private var selected: SleepNight?

    /// Цель сна для кольца (8 часов).
    static let goal: TimeInterval = 8 * 3600

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    header
                    if let last = model.nights.first {
                        LastNightCard(night: last, calendar: model.calendar)
                            .onTapGesture { selected = last }
                            .accessibilityAddTraits(.isButton)
                        TrendsSection()
                        nightsList
                        sourceCard
                    } else {
                        EmptySleepCard(showManual: $showManual)
                    }
                    if let error = model.lastError {
                        Text(error)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.warning)
                    }
                }
                .padding(.horizontal, Theme.Space.m)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .refreshable { await model.reload() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showManual = true } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .frame(width: Theme.minTap, height: Theme.minTap)
                    }
                    .accessibilityLabel("Добавить ночь вручную")
                    .accessibilityIdentifier("addManual")
                }
            }
            .sheet(isPresented: $showManual) { ManualEntrySheet() }
            .sheet(item: $selected) { NightDetailSheet(night: $0) }
        }
        .tint(Theme.Palette.primary)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text(SleepFormat.todayTitle())
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
            Text("Сон")
                .font(Theme.Typography.screenTitle)
                .foregroundStyle(Theme.Palette.text)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.top, Theme.Space.xs)
    }

    private var nightsList: some View {
        Card {
            Text("Ночи")
                .font(Theme.Typography.sectionTitle)
                .foregroundStyle(Theme.Palette.text)
            VStack(spacing: 0) {
                ForEach(Array(model.nights.prefix(14).enumerated()), id: \.element.id) { index, night in
                    Button { selected = night } label: { NightRow(night: night, calendar: model.calendar) }
                        .buttonStyle(.plain)
                    if index < min(model.nights.count, 14) - 1 {
                        Divider().overlay(Theme.Palette.hairline)
                    }
                }
            }
        }
    }

    @ViewBuilder private var sourceCard: some View {
        if model.sources.count > 1 {
            Card {
                Text("Основной источник")
                    .font(Theme.Typography.sectionTitle)
                    .foregroundStyle(Theme.Palette.text)
                Text("Если сон записывают несколько устройств, LIFE OS берёт одно из них за ночь, чтобы не считать сон дважды.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Picker("Источник", selection: $model.preferredSource) {
                    Text("Автоматически").tag(String?.none)
                    ForEach(model.sources, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .pickerStyle(.menu)
                .frame(minHeight: Theme.minTap)
            }
        }
    }
}

/// Карточка последней ночи с кольцом.
struct LastNightCard: View {
    let night: SleepNight
    let calendar: Calendar

    var body: some View {
        Card {
            HStack {
                Text(night.id == NightBuilder(calendar: calendar).nightId(forEnd: Date()) ? "Прошлая ночь" : SleepFormat.nightTitle(night.id, calendar: calendar))
                    .font(Theme.Typography.sectionTitle)
                    .foregroundStyle(Theme.Palette.text)
                Spacer()
                Chip(text: night.source)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.xl) { ring.frame(width: 150, height: 150); facts }
                VStack(alignment: .leading, spacing: Theme.Space.l) { ring.frame(width: 170, height: 170).frame(maxWidth: .infinity); facts }
            }
            if let stages = stageSegments {
                StageBar(segments: stages)
            } else if night.inBedOnly {
                Text("Только время в постели: устройство не записало сон и фазы.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .accessibilityIdentifier("lastNight")
    }

    private var ring: some View {
        NightRing(progress: (night.inBedOnly ? night.timeInBed : night.asleep) / SleepScreen.goal,
                  tint: night.inBedOnly ? Theme.Palette.secondary : Theme.Palette.primary) {
            VStack(spacing: 2) {
                Text(SleepFormat.duration(night.inBedOnly ? night.timeInBed : night.asleep))
                    .font(Theme.Typography.metric)
                    .foregroundStyle(Theme.Palette.text)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .lineLimit(2)
                Text(night.inBedOnly ? "в постели" : "сон")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .padding(Theme.Space.l)
        }
        .accessibilityElement(children: .combine)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            fact("Отбой", SleepFormat.time(night.bedtime), Theme.Palette.secondary)
            fact("Подъём", SleepFormat.time(night.wake), Theme.Palette.warning)
            if let e = night.efficiency, !night.isManual {
                fact("Эффективность", SleepFormat.percent(e), Theme.Palette.text)
            }
            if let q = night.quality {
                fact("Качество", "\(q) из 10", Theme.Palette.text)
            }
        }
    }

    private func fact(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary)
            Text(value).font(Theme.Typography.metric).foregroundStyle(tint)
        }
        .accessibilityElement(children: .combine)
    }

    private var stageSegments: [StageBar.Segment]? {
        let order: [(SleepStage, String, Color)] = [
            (.deep, "Глубокий", Theme.Palette.secondary),
            (.core, "Лёгкий", Theme.Palette.primary),
            (.rem, "REM", Theme.Palette.rem),
            (.awake, "Пробуждения", Theme.Palette.awake),
        ]
        guard [.deep, .core, .rem].contains(where: { (night.stages[$0] ?? 0) > 0 }) else { return nil }
        return order.compactMap { stage, title, color in
            guard let seconds = night.stages[stage], seconds > 0 else { return nil }
            return .init(id: stage.rawValue, title: title, seconds: seconds, color: color)
        }
    }
}

struct NightRow: View {
    let night: SleepNight
    let calendar: Calendar

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(SleepFormat.nightTitle(night.id, calendar: calendar))
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.Palette.text)
                Text("\(SleepFormat.time(night.bedtime)) – \(SleepFormat.time(night.wake)) · \(night.source)")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.xs)
            Text(night.inBedOnly ? "—" : SleepFormat.duration(night.asleep))
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(night.asleep >= 7 * 3600 ? Theme.Palette.primary : Theme.Palette.text)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Theme.minTap)
        .padding(.vertical, Theme.Space.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Пустое состояние: нет ни одной ночи.
struct EmptySleepCard: View {
    @EnvironmentObject private var model: SleepModel
    @Binding var showManual: Bool

    var body: some View {
        Card {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 40))
                .foregroundStyle(Theme.Palette.secondary)
                .accessibilityHidden(true)
            Text(model.healthRequested ? "Ночей пока нет" : "Подключите сон")
                .font(Theme.Typography.sectionTitle)
                .foregroundStyle(Theme.Palette.text)
            Text(message)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.healthAvailable {
                Button {
                    Task { await model.requestAccessAndLoad() }
                } label: {
                    Label(model.healthRequested ? "Проверить ещё раз" : "Подключить Здоровье", systemImage: "heart.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("connectHealth")
            }
            Button { showManual = true } label: { Label("Ввести ночь вручную", systemImage: "pencil") }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("emptyManual")
        }
        .accessibilityIdentifier("emptyState")
    }

    private var message: String {
        if !model.healthAvailable {
            return "На этом устройстве нет приложения «Здоровье». Ночи можно вводить вручную."
        }
        if model.healthRequested {
            return "В «Здоровье» нет данных сна за последний месяц — или доступ не выдан. Проверьте: «Здоровье» → профиль → Приложения → LIFE OS → «Сон». В Mi Fitness и WHOOP включите передачу сна в «Здоровье»."
        }
        return "LIFE OS читает сон из «Здоровья»: туда его пишут Mi Band (через Mi Fitness), WHOOP и iPhone. Данные остаются на телефоне."
    }
}
