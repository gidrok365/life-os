import SwiftUI
import UniformTypeIdentifiers
import LifeOSCore

/// Время суток (минуты) ↔ DatePicker.
struct MinutePicker: View {
    let title: String
    let minutes: Int
    let onChange: (Int) -> Void

    var body: some View {
        DatePicker(title, selection: Binding(
            get: { Days.date(Days.today(), minutes: minutes) ?? Date() },
            set: { d in
                let c = Days.calendar.dateComponents([.hour, .minute], from: d)
                onChange((c.hour ?? 0) * 60 + (c.minute ?? 0))
            }), displayedComponents: .hourAndMinute)
        .environment(\.locale, Days.ru)
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var notifStatus = "…"

    var s: AppSettings { model.settings }

    var body: some View {
        Form {
            Section("Профиль") {
                TextField("Как к вам обращаться", text: Binding(get: { s.userName }, set: { v in model.updateSettings { $0.userName = v } }))
                    .accessibilityIdentifier("settingsName")
            }.formRow()

            Section("Тема") {
                Picker("Тема", selection: Binding(get: { s.theme }, set: { v in model.updateSettings { $0.theme = v } })) {
                    ForEach(ThemeChoice.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("themePicker")
            }.formRow()

            Section {
                MinutePicker(title: "Начало дня", minutes: s.dayStartMin) { v in model.updateSettings { $0.dayStartMin = v } }
                MinutePicker(title: "Конец дня", minutes: s.dayEndMin) { v in model.updateSettings { $0.dayEndMin = v } }
                MinutePicker(title: "Обед", minutes: s.lunchMin) { v in model.updateSettings { $0.lunchMin = v } }
            } header: { Text("Рабочий день") } footer: { Text("По этим границам строится план дня.") }
            .formRow()

            Section {
                ForEach(ReminderType.allCases, id: \.self) { r in
                    Toggle(r.title, isOn: Binding(get: { s.isOn(r) }, set: { on in model.updateSettings { $0.reminderOn[r.rawValue] = on }; model.rescheduleNotifications() }))
                    if s.isOn(r) && r != .taskStart {
                        MinutePicker(title: "  время", minutes: s.time(r)) { v in model.updateSettings { $0.reminderTime[r.rawValue] = v }; model.rescheduleNotifications() }
                    }
                }
            } header: { Text("Уведомления") } footer: {
                Text("Состояние: \(notifStatus). На экране блокировки — только нейтральный текст, без личных данных.")
            }
            .formRow()

            Section {
                MinutePicker(title: "Начало", minutes: s.quietStartMin) { v in model.updateSettings { $0.quietStartMin = v }; model.rescheduleNotifications() }
                MinutePicker(title: "Конец", minutes: s.quietEndMin) { v in model.updateSettings { $0.quietEndMin = v }; model.rescheduleNotifications() }
                Button("Разрешить уведомления") {
                    Task { _ = await Reminders.requestPermission(); await refreshStatus(); model.rescheduleNotifications() }
                }
            } header: { Text("Тихие часы") } footer: { Text("В тихие часы напоминания не приходят.") }
            .formRow()

            Section {
                Toggle("Блокировка: \(LockManager.biometryName())", isOn: Binding(get: { s.biometricLock }, set: { v in model.updateSettings { $0.biometricLock = v } }))
                    .accessibilityIdentifier("biometricToggle")
            } header: { Text("Безопасность") } footer: {
                Text("Приложение закрывается после 30 секунд в фоне. Данные зашифрованы (AES-256) ключом из Keychain этого iPhone и не попадают в iCloud-бэкап.")
            }
            .formRow()

            Section {
                NavigationLink("Искусственный интеллект") { AiSettingsView() }
                NavigationLink("Здоровье") { HealthView() }
                NavigationLink("Данные и резервная копия") { DataSettingsView() }
                if SharedContainer.url != nil {
                    Toggle("Показывать задачи в виджетах", isOn: Binding(get: { s.widgetShowTasks }, set: { v in model.updateSettings { $0.widgetShowTasks = v } }))
                }
            }.formRow()

            Section("О приложении") {
                Text("LIFE OS — личная система дня. Не является медицинским изделием и не заменяет врача. Медицинская помощь важнее продуктивности: при опасных симптомах звоните 112, кризисная линия в Польше — 116 123.")
                    .font(Typo.caption).foregroundStyle(Palette.text2)
                Text("Без рекламы, аналитики и сторонних SDK. Сеть используется только для облачного ИИ, если вы его включите.")
                    .font(Typo.caption).foregroundStyle(Palette.text2)
            }.formRow()
        }
        .formStyle()
        .navigationTitle("Настройки")
        .task { await refreshStatus() }
    }

    func refreshStatus() async {
        switch await Reminders.status() {
        case .authorized, .provisional, .ephemeral: notifStatus = "разрешены"
        case .denied: notifStatus = "запрещены в Настройках iOS"
        default: notifStatus = "ещё не запрошены"
        }
    }
}

struct AiSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var testResult = ""
    @State private var pendingSensitive: DataCategory?
    @State private var confirmFreeSensitive = false

    var s: AppSettings { model.settings }

    var body: some View {
        Form {
            Section {
                Picker("Провайдер", selection: Binding(get: { s.aiProvider }, set: { v in model.updateSettings { $0.aiProvider = v }; key = Keychain.string(Keychain.apiKeyAccount(v)) ?? "" })) {
                    ForEach(AiProvider.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("aiProvider")
            } footer: { Text(s.aiProvider.note) }
            .formRow()

            if s.aiProvider != .local {
                Section {
                    SecureField(s.aiProvider.needsKey ? "API-ключ" : "API-ключ (необязательно)", text: $key)
                        .textContentType(.password).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Сохранить ключ") {
                        Keychain.setString(key.trimmingCharacters(in: .whitespacesAndNewlines), for: Keychain.apiKeyAccount(s.aiProvider))
                        model.show(key.isEmpty ? "Ключ удалён" : "Ключ сохранён в Keychain")
                    }
                    TextField("Модель (по умолчанию \(s.aiProvider.defaultModel))", text: Binding(get: { s.aiModel }, set: { v in model.updateSettings { $0.aiModel = v } }))
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    if s.aiProvider == .compatible {
                        TextField("Адрес, например http://192.168.1.10:11434/v1", text: Binding(get: { s.aiBaseUrl }, set: { v in model.updateSettings { $0.aiBaseUrl = v } }))
                            .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                        if !s.aiBaseUrl.isEmpty && !AiProtocol.isAllowedBaseUrl(s.aiBaseUrl) {
                            Text("http разрешён только для адресов домашней сети; в интернет — только https.").font(Typo.caption).foregroundStyle(Palette.danger)
                        }
                    }
                } header: { Text("Подключение") } footer: { Text("Ключ хранится только в Keychain этого iPhone. Ключей разработчика в приложении нет.") }
                .formRow()

                Section {
                    Toggle("Согласен на облачную обработку", isOn: Binding(get: { s.cloudConsent }, set: { v in model.updateSettings { $0.cloudConsent = v } }))
                        .accessibilityIdentifier("cloudConsent")
                } footer: {
                    Text("Выбранные ниже данные будут отправляться провайдеру при каждом запросе к ассистенту. Без согласия отвечает локальный алгоритм.")
                }
                .formRow()

                Section {
                    ForEach(DataCategory.allCases, id: \.self) { c in
                        Toggle(isOn: Binding(get: { s.allowedCategories.contains(c) }, set: { on in
                            if on && c.sensitive { pendingSensitive = c } else { model.updateSettings { if on { $0.allowedCategories.insert(c) } else { $0.allowedCategories.remove(c) } } }
                        })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title)
                                if c.sensitive { Text("чувствительные данные").font(Typo.caption).foregroundStyle(Palette.now) }
                            }
                        }
                    }
                } header: { Text("Что можно отправлять") } footer: {
                    Text("В ИИ уходит только релевантный контекст за последние дни, а не вся база.")
                }
                .formRow()

                Section {
                    Toggle("Бесплатный тариф провайдера", isOn: Binding(get: { s.freeTier }, set: { v in model.updateSettings { $0.freeTier = v } }))
                    if s.freeTier {
                        Toggle("Разрешить чувствительные данные на бесплатном тарифе", isOn: Binding(get: { s.sensitiveOnFreeTierConsent }, set: { v in
                            if v { confirmFreeSensitive = true } else { model.updateSettings { $0.sensitiveOnFreeTierConsent = false } }
                        }))
                    }
                } footer: {
                    Text("На бесплатных тарифах провайдер может использовать запросы для обучения. Поэтому дневник, здоровье и восстановление не отправляются без отдельного согласия.")
                }
                .formRow()

                Section {
                    Stepper("Лимит в месяц: \(Fmt.f2(s.monthlyBudgetEur)) €", value: Binding(get: { s.monthlyBudgetEur }, set: { v in model.updateSettings { $0.monthlyBudgetEur = max(0, v) } }), in: 0...100, step: 0.5)
                    Stepper("Цена 1 млн токенов: \(Fmt.f2(s.pricePerMTokensEur)) €", value: Binding(get: { s.pricePerMTokensEur }, set: { v in model.updateSettings { $0.pricePerMTokensEur = max(0, v) } }), in: 0...50, step: 0.25)
                    let spent = s.usageMonth == AiProtocol.currentMonth() ? AiProtocol.estimatedSpendEur(s) : 0
                    Text("В этом месяце: ≈ \(Fmt.f2(spent)) € (\(s.usageMonth == AiProtocol.currentMonth() ? s.tokensThisMonth : 0) токенов)")
                        .font(Typo.body.monospacedDigit())
                } header: { Text("Расходы") } footer: { Text("При достижении лимита ассистент автоматически переключается на локальный алгоритм. 0 — без лимита.") }
                .formRow()

                Section {
                    Button(model.aiBusy ? "Проверяю…" : "Проверить подключение") {
                        Task { testResult = await model.testConnection() }
                    }
                    .disabled(model.aiBusy)
                    .accessibilityIdentifier("testConnection")
                    if !testResult.isEmpty { Text(testResult).font(Typo.body) }
                }.formRow()
            }
        }
        .formStyle()
        .navigationTitle("ИИ")
        .onAppear { key = Keychain.string(Keychain.apiKeyAccount(s.aiProvider)) ?? "" }
        .alert("Отправлять чувствительные данные?", isPresented: Binding(get: { pendingSensitive != nil }, set: { if !$0 { pendingSensitive = nil } })) {
            Button("Разрешить") { if let c = pendingSensitive { model.updateSettings { $0.allowedCategories.insert(c) } }; pendingSensitive = nil }
            Button("Отмена", role: .cancel) { pendingSensitive = nil }
        } message: {
            Text("«\(pendingSensitive?.title ?? "")» будет уходить провайдеру ИИ вместе с вопросами. Это личные данные; провайдер хранит их по своей политике.")
        }
        .alert("Чувствительные данные на бесплатном тарифе", isPresented: $confirmFreeSensitive) {
            Button("Разрешить", role: .destructive) { model.updateSettings { $0.sensitiveOnFreeTierConsent = true } }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Бесплатные тарифы могут использовать данные для обучения моделей. Разрешить отправку дневника, здоровья и восстановления?") }
    }
}

/// .lifeos как тип файла для импорта.
extension UTType {
    static var lifeosBackup: UTType { UTType(exportedAs: "com.lifeos.personal.backup", conformingTo: .data) }
}

struct DataSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var password = ""
    @State private var includePhotos = true
    @State private var exported: URL?
    @State private var importing = false
    @State private var importPassword = ""
    @State private var importData: Data?
    @State private var busy = false
    @State private var message = ""
    @State private var wipeText = ""
    @State private var confirmWipe = false
    @State private var textExport: URL?

    var body: some View {
        Form {
            Section {
                SecureField("Пароль, минимум 8 символов", text: $password).textContentType(.newPassword)
                    .accessibilityIdentifier("backupPassword")
                Toggle("Включить фото", isOn: $includePhotos)
                Button(busy ? "Шифрую…" : "Создать резервную копию") { export() }
                    .disabled(password.count < 8 || busy)
                    .accessibilityIdentifier("exportBackup")
                if let exported {
                    ShareLink(item: exported) { Label("Сохранить файл .lifeos", systemImage: "square.and.arrow.up") }
                }
            } header: { Text("Экспорт") } footer: {
                Text("Файл .lifeos зашифрован AES-256-GCM (ключ из пароля, PBKDF2, 120 000 итераций). Совместим с Android и веб-версией. Без пароля копию не открыть — запомните его.")
            }
            .formRow()

            Section {
                Button("Выбрать файл .lifeos") { importing = true }
                if importData != nil {
                    SecureField("Пароль копии", text: $importPassword)
                    Button(busy ? "Расшифровываю…" : "Импортировать и заменить данные", role: .destructive) { doImport() }
                        .disabled(importPassword.isEmpty || busy)
                }
            } header: { Text("Импорт (в том числе с Android и веб)") } footer: {
                Text("Текущие данные будут заменены данными из копии. Настройки и ключи ИИ не меняются.")
            }
            .formRow()

            if !message.isEmpty { Section { Text(message).font(Typo.body) }.formRow() }

            Section {
                Button("Экспорт дневника текстом") { textExport = model.plainTextExport() }
                if let textExport { ShareLink(item: textExport) { Label("Поделиться текстом", systemImage: "doc.plaintext") } }
            } footer: { Text("Читаемый текст без шифрования — вы решаете, куда его отправить.") }
            .formRow()

            Section {
                TextField("Введите УДАЛИТЬ", text: $wipeText).autocorrectionDisabled().textInputAutocapitalization(.characters)
                Button("Удалить все данные", role: .destructive) { confirmWipe = true }
                    .disabled(wipeText.trimmingCharacters(in: .whitespaces) != "УДАЛИТЬ")
            } header: { Text("Полное удаление") } footer: {
                Text("Удаляет все записи, фото, настройки и ключи ИИ с этого iPhone. Отменить нельзя — сначала сделайте резервную копию.")
            }
            .formRow()
        }
        .formStyle()
        .navigationTitle("Данные")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.lifeosBackup, .data]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            importData = try? Data(contentsOf: url)
            message = importData == nil ? "Не удалось прочитать файл." : "Файл выбран: \(url.lastPathComponent)"
        }
        .confirmationDialog("Удалить все данные без возможности восстановления?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Удалить всё", role: .destructive) { model.wipeEverything(); wipeText = "" }
        }
    }

    func export() {
        busy = true
        let pw = password, photos = includePhotos
        Task {
            await Task.yield()
            do {
                let (url, st) = try model.exportBackup(password: pw, includePhotos: photos)
                exported = url
                message = "Копия готова: дней \(st.checkIns), задач \(st.tasks), записей \(st.journal), фото \(st.photos). Нажмите «Сохранить файл»."
            } catch { message = "Не удалось создать копию." }
            busy = false
        }
    }

    func doImport() {
        guard let d = importData else { return }
        busy = true
        let pw = importPassword
        Task {
            await Task.yield()
            do {
                let st = try model.importBackup(d, password: pw)
                message = "Импортировано: дней \(st.checkIns), задач \(st.tasks), записей \(st.journal), фото \(st.photos), фактов \(st.memories)."
                importData = nil; importPassword = ""
            } catch let e as BackupCrypto.Failure {
                message = e.description
            } catch {
                message = "Не удалось импортировать: файл повреждён или это не копия LIFE OS."
            }
            busy = false
        }
    }
}
