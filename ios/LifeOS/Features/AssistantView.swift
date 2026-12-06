import SwiftUI
import LifeOSCore

struct AssistantView: View {
    @Environment(AppModel.self) private var model
    @State private var input = ""
    @State private var confirmClear = false
    @FocusState private var focused: Bool

    let quick = ["План на сегодня", "Как я?", "Закономерности", "Итоги недели", "Совет"]

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s) {
                        providerBadge
                        if model.data.chat.isEmpty {
                            EmptyState(systemImage: "bubble.left.and.text.bubble.right", title: "Спросите о своём дне",
                                       message: "Ассистент отвечает по вашим данным. Чтобы сохранить факт о себе, начните со слова «запомни».")
                        }
                        ForEach(model.data.chat.suffix(60)) { m in bubble(m).id(m.id) }
                        if model.aiBusy {
                            HStack(spacing: Space.xs) { ProgressView(); Text("Думаю…").font(Typo.caption).foregroundStyle(Palette.text2) }
                                .id("busy")
                        }
                        ForEach(model.memorySuggestions, id: \.self) { s in memoryCard(s) }
                    }
                    .padding(.horizontal, Space.screen)
                    .padding(.vertical, Space.m)
                }
                .onChange(of: model.data.chat.count) { _, _ in
                    if let last = model.data.chat.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
                .onAppear { if let last = model.data.chat.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            composer
        }
        .screenBackground()
        .navigationTitle("Ассистент")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Очистить переписку", role: .destructive) { confirmClear = true }
                    NavigationLink("Настройки ИИ") { AiSettingsView() }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Меню ассистента")
            }
        }
        .confirmationDialog("Очистить переписку?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Очистить", role: .destructive) { model.clearChat() }
        }
    }

    var providerBadge: some View {
        let p = model.settings.aiProvider
        return Label(p == .local ? "Локальный алгоритм: офлайн, данные не покидают iPhone" : "\(p.title). Отправляются только разрешённые категории.",
                     systemImage: p == .local ? "lock.shield" : "cloud")
            .font(Typo.caption).foregroundStyle(Palette.text2)
    }

    func bubble(_ m: ChatMessage) -> some View {
        let mine = m.role == "user"
        return VStack(alignment: mine ? .trailing : .leading, spacing: Space.xxs) {
            if !m.notice.isEmpty {
                Label(m.notice, systemImage: "exclamationmark.triangle").font(Typo.caption).foregroundStyle(Palette.now)
            }
            Text(m.text)
                .font(Typo.body)
                .foregroundStyle(mine ? Palette.onAccent : Palette.text)
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .background(mine ? Palette.focus : Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if !mine && m.provider != "LOCAL" {
                Text(AiProvider(rawValue: m.provider)?.title ?? m.provider).font(.caption2).foregroundStyle(Palette.text2)
            }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(mine ? .leading : .trailing, Space.xxl)
        .accessibilityElement(children: .combine)
        .accessibilityLabel((mine ? "Вы: " : "Ассистент: ") + m.text)
        .accessibilityIdentifier(mine ? "chatBubble-user" : "chatBubble-assistant")
    }

    func memoryCard(_ s: String) -> some View {
        Card(tint: Palette.restSoft) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Запомнить?").font(Typo.headline).foregroundStyle(Palette.text)
                Text(s).font(Typo.body).foregroundStyle(Palette.text)
                HStack(spacing: Space.s) {
                    Button("Запомнить") { model.acceptMemorySuggestion(s) }.buttonStyle(PrimaryButtonStyle(color: Palette.rest))
                    Button("Не нужно") { model.declineMemorySuggestion(s) }.buttonStyle(.secondary)
                }
            }
        }
    }

    var composer: some View {
        VStack(spacing: Space.xs) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(quick, id: \.self) { q in Chip(title: q) { send(q) } }
                }
                .padding(.horizontal, Space.screen)
            }
            HStack(spacing: Space.xs) {
                FieldBox {
                    TextField("Сообщение", text: $input, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($focused)
                        .accessibilityIdentifier("chatInput")
                }
                Button { send(input) } label: {
                    Image(systemName: "arrow.up").font(.headline).foregroundStyle(Palette.onAccent)
                        .frame(width: Space.touch, height: Space.touch)
                        .background(Palette.focus, in: Circle())
                }
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.aiBusy)
                .accessibilityLabel("Отправить")
                .accessibilityIdentifier("chatSend")
            }
            .padding(.horizontal, Space.screen)
        }
        .padding(.vertical, Space.xs)
        .background(Palette.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    func send(_ text: String) {
        let t = text
        input = ""
        Task { await model.ask(t) }
    }
}
