import SwiftUI
import LifeOSCore

/// Голосовой (или текстовый) ввод → показатели и задачи → подтверждение → сохранение → предложение перестроить план.
struct VoiceInputView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var speech = SpeechInput()
    @State private var parsed: ParsedInput?
    @State private var accepted: Set<String> = []
    @State private var saveJournal = true
    @State private var offerReplan = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if let p = parsed { confirmation(p) } else { input }
                }
                .padding(Space.screen)
            }
            .screenBackground()
            .navigationTitle(parsed == nil ? "Голосовой ввод" : "Проверьте")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { speech.stop(); dismiss() } } }
            .alert("Перестроить план?", isPresented: $offerReplan) {
                Button("Перестроить") { model.rebuildFromNow(); model.tab = .plan; dismiss() }
                Button("Не сейчас", role: .cancel) { dismiss() }
            } message: { Text("Новые задачи и самочувствие учтены. План можно пересчитать от текущего времени.") }
        }
        .onDisappear { speech.stop() }
    }

    var input: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Скажите или напишите одной фразой, как вы и что нужно сделать. Например: «Сегодня плохо спал, настроение четыре из десяти, нужно отправить коммерческое предложение и позвонить клиенту».")
                .font(Typo.body).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button { Task { await speech.toggle() } } label: {
                    ZStack {
                        Circle().fill(speech.state == .recording ? Palette.now : Palette.focus)
                            .frame(width: 112, height: 112)
                            .scaleEffect(speech.state == .recording && !reduce ? 1.06 : 1)
                            .animation(reduce ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: speech.state == .recording)
                        Image(systemName: speech.state == .recording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 40, weight: .semibold)).foregroundStyle(Palette.onAccent)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(speech.state == .recording ? "Остановить запись" : "Начать запись")
                .accessibilityIdentifier("recordButton")
                Spacer()
            }
            if case .unavailable(let reason) = speech.state {
                Text(reason).font(Typo.caption).foregroundStyle(Palette.now)
            } else if speech.state == .recording {
                Text(speech.onDevice ? "Слушаю. Распознавание на устройстве." : "Слушаю.").font(Typo.caption).foregroundStyle(Palette.text2)
            }

            Card {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Текст").font(Typo.headline).foregroundStyle(Palette.text)
                    FieldBox {
                        TextField("Или введите текст", text: Bindable(speech).transcript, axis: .vertical)
                            .lineLimit(3...10)
                            .accessibilityIdentifier("voiceText")
                    }
                }
            }
            Button("Разобрать") {
                speech.stop()
                let p = VoiceParser.parse(speech.transcript)
                accepted = Set(p.tasks)
                parsed = p
            }
            .buttonStyle(.primary)
            .disabled(speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("parseVoice")
        }
    }

    func confirmation(_ p: ParsedInput) -> some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Card {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Самочувствие").font(Typo.headline).foregroundStyle(Palette.text)
                    if !p.hasMetrics {
                        Text("Показатели не распознаны — ничего не изменится.").font(Typo.body).foregroundStyle(Palette.text2)
                    }
                    metric("Сон", p.sleepHours.map { "\(Fmt.compact($0)) ч" })
                    metric("Качество сна", p.sleepQuality.map { "\($0) из 10" })
                    metric("Настроение", p.mood.map { "\($0) из 10" })
                    metric("Энергия", p.energy.map { "\($0) из 10" })
                    metric("Стресс", p.stress.map { "\($0) из 10" })
                    metric("Фокус", p.focus.map { "\($0) из 10" })
                    if model.settings.recoveryEnabled { metric("Тяга", p.craving.map { "\($0) из 10" }) }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Задачи на сегодня").font(Typo.headline).foregroundStyle(Palette.text)
                    if p.tasks.isEmpty {
                        Text("Задачи не найдены. Начните со слов «нужно», «надо» или «не забыть».").font(Typo.body).foregroundStyle(Palette.text2)
                    }
                    ForEach(p.tasks, id: \.self) { t in
                        Toggle(isOn: Binding(get: { accepted.contains(t) }, set: { if $0 { accepted.insert(t) } else { accepted.remove(t) } })) {
                            Text(t).font(Typo.body).foregroundStyle(Palette.text)
                        }
                        .frame(minHeight: Space.touch)
                        .accessibilityIdentifier("parsedTask-\(t)")
                    }
                }
            }
            Toggle("Сохранить фразу в дневник", isOn: $saveJournal).font(Typo.body)
            Button("Сохранить") {
                model.applyParsed(p, tasks: p.tasks.filter { accepted.contains($0) }, saveJournal: saveJournal)
                if !accepted.isEmpty || p.hasMetrics { offerReplan = true } else { dismiss() }
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("saveParsed")
            Button("Изменить текст") { parsed = nil }.buttonStyle(.secondary)
        }
    }

    @ViewBuilder func metric(_ title: String, _ value: String?) -> some View {
        if let value {
            HStack {
                Text(title).font(Typo.body).foregroundStyle(Palette.text)
                Spacer()
                Text(value).font(Typo.body.monospacedDigit().weight(.semibold)).foregroundStyle(Palette.focus)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
