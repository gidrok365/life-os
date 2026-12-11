import SwiftUI
import LocalAuthentication
import LifeOSCore

@main
struct LifeOSApp: App {
    @State private var model = AppModel()
    @State private var lock = LockManager()
    @State private var sleep = SleepModel.live()
    @Environment(\.scenePhase) private var phase

    private var colorScheme: ColorScheme? {
        switch model.settings.theme {
        case .dark: .dark
        case .light: .light
        default: nil
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(lock)
                .environment(sleep)
                .preferredColorScheme(colorScheme)
                .tint(Palette.focus)
                .onAppear {
                    model.start()
                    lock.lockOnLaunch(enabled: model.settings.biometricLock)
                }
        }
        .onChange(of: phase) { _, p in
            switch p {
            case .background: lock.didEnterBackground()
            case .active:
                lock.didBecomeActive(enabled: model.settings.biometricLock)
                model.refreshDay()
                model.importSharedInbox()
                model.publishWidgetSnapshot()
                Task { await model.syncHealth() }
            default: break
            }
        }
    }
}

/// Блокировка Face ID / Touch ID / кодом после 30 секунд в фоне.
@MainActor
@Observable
final class LockManager {
    var locked = false
    var message = ""
    private var backgroundAt: Date?

    func lockOnLaunch(enabled: Bool) { if enabled { locked = true } }

    func didEnterBackground() { backgroundAt = Date() }

    func didBecomeActive(enabled: Bool) {
        guard enabled else { locked = false; return }
        if let t = backgroundAt, Date().timeIntervalSince(t) >= 30 { locked = true }
        backgroundAt = nil
    }

    func unlock() async {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            // Нет ни биометрии, ни кода — блокировать нечем.
            locked = false
            return
        }
        do {
            if try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Откройте LIFE OS") { locked = false; message = "" }
        } catch {
            message = "Не удалось подтвердить. Попробуйте ещё раз."
        }
    }

    static func biometryName() -> String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "код-пароль"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(LockManager.self) private var lock
    @Environment(\.scenePhase) private var phase
    private let ticker = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            if let err = model.startupError {
                EmptyState(systemImage: "lock.fill", title: "Данные недоступны", message: err)
                    .padding(Space.screen)
                    .frame(maxHeight: .infinity)
                    .screenBackground()
            } else if model.store == nil {
                Palette.background.ignoresSafeArea()
            } else if !model.settings.onboardingDone || !model.settings.disclaimerAccepted {
                OnboardingView()
            } else {
                MainTabs()
            }
            if lock.locked { LockView() }
            // В переключателе приложений содержимое скрыто.
            if phase != .active && !lock.locked && model.settings.biometricLock { PrivacyCover() }
        }
        .onReceive(ticker) { _ in model.refreshDay() }
        .alert("Прежние данные не открыть", isPresented: Binding(get: { model.keyLostNotice }, set: { model.keyLostNotice = $0 })) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text("Ключ шифрования не найден — так бывает, если приложение подписали другим Apple ID. Восстановите данные из файла .lifeos: Ещё → Данные → Импорт.")
        }
        .onOpenURL { url in
            switch url.host {
            case "voice": model.pending = .voice
            case "note": model.pending = .quickNote
            case "plan": model.tab = .plan
            case "course", "finance": model.tab = .course
            default: model.tab = .today
            }
        }
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            Image(systemName: "circle.dashed").font(.system(size: 56)).foregroundStyle(Palette.focus)
        }
        .accessibilityHidden(true)
    }
}

struct LockView: View {
    @Environment(LockManager.self) private var lock

    var body: some View {
        VStack(spacing: Space.l) {
            Spacer()
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Palette.focus)
            Text("LIFE OS заблокирован").font(Typo.title).foregroundStyle(Palette.text)
            if !lock.message.isEmpty { Text(lock.message).font(Typo.body).foregroundStyle(Palette.text2) }
            Button("Открыть с \(LockManager.biometryName())") { Task { await lock.unlock() } }
                .buttonStyle(.primary)
                .padding(.horizontal, Space.xxl)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .screenBackground()
        .task { await lock.unlock() }
    }
}

// MARK: - Вкладки с центральной кнопкой микрофона

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    /// Пока открыта клавиатура, нижняя панель скрыта: иначе она поднимается вместе с клавиатурой и закрывает поле ввода.
    @State private var keyboardVisible = false

    var body: some View {
        @Bindable var model = model
        // Своя панель вместо системной: экраны и панель в одном VStack, поэтому нижние поля ввода
        // никогда не оказываются под панелью. Все четыре стека живут постоянно и хранят навигацию.
        VStack(spacing: 0) {
            ZStack {
                page(.today) { TodayView() }
                page(.plan) { PlanScreen() }
                page(.course) { CourseScreen() }
                page(.journal) { JournalView() }
                page(.more) { MoreView() }
            }
            if !keyboardVisible { TabBar() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
        .overlay(alignment: .bottom) {
            if let t = model.toast {
                Toast(text: t).padding(.bottom, 96).transition(.opacity)
            }
        }
        .sheet(isPresented: $model.showVoice) { VoiceInputView() }
        .sheet(item: Binding(get: { model.pending.map(PendingSheet.init) }, set: { if $0 == nil { model.pending = nil } })) { p in
            switch p.action {
            case .voice: VoiceInputView()
            case .quickNote: QuickNoteView()
            case .newTask(let title): NavigationStack { TaskEditor(task: TaskItem(title: title, date: Days.today())) }
            }
        }
        .task {
            model.rescheduleNotifications()
            if model.data.recommendations(for: model.today).isEmpty { await model.generateRecommendations() }
            await model.syncHealth()
        }
    }
}

extension MainTabs {
    @ViewBuilder
    func page<V: View>(_ tab: Tab, @ViewBuilder _ content: () -> V) -> some View {
        let active = model.tab == tab
        NavigationStack { content() }
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .zIndex(active ? 1 : 0)
    }
}

struct PendingSheet: Identifiable {
    let action: PendingAction
    var id: String {
        switch action {
        case .voice: "voice"
        case .quickNote: "note"
        case .newTask(let t): "task-\(t)"
        }
    }
}

struct TabBar: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .body) private var micSize: CGFloat = 50

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            item(.today, "Сегодня", "sun.max.fill")
            item(.plan, "План", "calendar")
            Button { model.showVoice = true } label: {
                Image(systemName: "mic.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Palette.onAccent)
                    .frame(width: min(micSize, 76), height: min(micSize, 76))
                    .background(Palette.focus, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.background, lineWidth: 4))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Голосовой ввод")
            .accessibilityIdentifier("micButton")
            item(.course, "Курс", "chart.line.uptrend.xyaxis")
            item(.journal, "Дневник", "book.closed")
            item(.more, "Ещё", "square.grid.2x2")
        }
        .padding(.horizontal, Space.xs)
        .padding(.vertical, 6)
        // Как у системной панели вкладок: размер ограничен, иначе на SE подписи обрезаются.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline.opacity(0.5), lineWidth: 0.6))
        .shadow(color: .black.opacity(0.07), radius: 14, y: 4)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: model.tab)
    }

    func item(_ tab: Tab, _ title: String, _ icon: String) -> some View {
        let selected = model.tab == tab
        return Button { model.tab = tab } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.title3).frame(height: 26)
                Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? Palette.focus : Palette.text2)
            .frame(maxWidth: .infinity, minHeight: Space.touch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("tab-\(title)")
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: icon) }
    }
}
