import SwiftUI
import LifeOSCore

struct MoreView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                group("Понимать себя", [
                    row("Аналитика", "chart.xyaxis.line", Palette.focus, "Самочувствие, сон, задачи, закономерности") { AnalyticsView() },
                    row("Ассистент", "bubble.left.and.text.bubble.right", Palette.focus, model.settings.aiProvider == .local ? "Локально, без сети" : model.settings.aiProvider.title) { AssistantView() },
                    row("Поиск по истории", "magnifyingglass", Palette.text2, "Дневник, задачи, память, отчёты") { SearchView() },
                ])
                group("Направление", [
                    row("Цели", "flag", Palette.now, "\(model.data.goals.filter { !$0.archived }.count) активных") { GoalsView() },
                    row("Память", "brain", Palette.rest, "Факты, которые учитывает ассистент") { MemoryView() },
                    row("Импорт памяти", "square.and.arrow.down", Palette.rest,
                        model.data.review.items.isEmpty ? "Из ChatGPT, Claude или заметок — с проверкой" : "На проверке: \(model.data.review.items.count)") { ImportHub() },
                ])
                group("Забота", [
                    row("Сон", "moon.stars", Palette.rest, sleepSubtitle) { SleepView() },
                    row("Восстановление", "leaf", Palette.rest, model.settings.recoveryEnabled ? "Включено" : "Выключено") { RecoveryView() },
                    row("Здоровье", "heart", Palette.danger, model.settings.healthKitEnabled ? "Apple Health, Mi Band, ручной ввод" : "Ручной ввод, импорт, Mi Band") { HealthView() },
                ])
                group("Приложение", [
                    row("Настройки", "gearshape", Palette.text2, "Профиль, тема, уведомления, ИИ") { SettingsView() },
                    row("Данные и резервная копия", "externaldrive", Palette.text2, "Экспорт .lifeos, импорт с Android") { DataSettingsView() },
                ])
                Text("LIFE OS не является медицинским приложением и не заменяет врача. При угрозе жизни звоните 112.")
                    .font(Typo.caption).foregroundStyle(Palette.text2)
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Ещё")
    }

    @Environment(SleepModel.self) private var sleep

    private var sleepSubtitle: String {
        guard let n = sleep.nights.first else { return "Ночи, фазы, тренды" }
        return "Последняя ночь: " + (n.inBedOnly ? "в постели \(SleepFormat.duration(n.timeInBed))" : SleepFormat.duration(n.asleep))
    }

    struct Row: Identifiable {
        let id = UUID()
        let view: AnyView
    }

    func group(_ title: String, _ rows: [Row]) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(Typo.caption.weight(.semibold)).foregroundStyle(Palette.text2).accessibilityAddTraits(.isHeader)
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(rows) { r in
                        r.view
                        if r.id != rows.last?.id { Divider().overlay(Palette.hairline).padding(.leading, 60) }
                    }
                }
            }
        }
    }

    func row<D: View>(_ title: String, _ icon: String, _ color: Color, _ subtitle: String, @ViewBuilder destination: @escaping () -> D) -> Row {
        Row(view: AnyView(
            NavigationLink(destination: destination) {
                HStack(spacing: Space.s) {
                    Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(color)
                        .frame(width: 32, height: 32)
                        .background(Palette.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(Typo.body).foregroundStyle(Palette.text)
                        Text(subtitle).font(Typo.caption).foregroundStyle(Palette.text2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.text2).accessibilityHidden(true)
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("more-\(title)")
        ))
    }
}

/// Импорт памяти и очередь проверки в одном месте.
struct ImportHub: View {
    @Environment(AppModel.self) private var model
    @State private var showReview = false

    var body: some View {
        MemoryImportView(closeAfter: false) { showReview = true }
            .toolbar {
                if !model.data.review.items.isEmpty {
                    ToolbarItem(placement: .primaryAction) { Button("Проверка (\(model.data.review.items.count))") { showReview = true } }
                }
            }
            .sheet(isPresented: $showReview) { NavigationStack { ReviewView() } }
    }
}
