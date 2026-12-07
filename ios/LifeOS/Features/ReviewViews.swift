import SwiftUI
import UniformTypeIdentifiers
import LifeOSCore

/// Импорт памяти из другого ассистента или заметок: текст или файл → пункты на проверку. Ничего не сохраняется сразу.
struct MemoryImportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var closeAfter = true
    var onDone: () -> Void = {}
    @State private var text = ""
    @State private var picking = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("Вставьте экспорт памяти (ChatGPT, Claude, заметки) или выберите файл .txt, .md, .json. Всё разбирается на телефоне: цели, привычки, ограничения и факты попадут на проверку, а сохранится только то, что вы отметите.")
                    .font(Typo.body).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                Card {
                    FieldBox {
                        TextField("Каждый факт с новой строки", text: $text, axis: .vertical)
                            .lineLimit(6...16)
                            .accessibilityIdentifier("memoryText")
                    }
                }
                if let error { Text(error).font(Typo.caption).foregroundStyle(Palette.danger) }
                Button("Разобрать") { parse(text) }
                    .buttonStyle(.primary)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("parseMemory")
                Button { picking = true } label: { Label("Выбрать файл", systemImage: "doc") }
                    .buttonStyle(.secondary)
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .navigationTitle("Импорт памяти")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if closeAfter { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } } }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .json, .text, UTType(filenameExtension: "md") ?? .text]) { result in
            switch result {
            case .success(let url):
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 5_000_000 else {
                    error = "Файл больше 5 МБ — вставьте нужную часть текстом."; return
                }
                guard let data = try? Data(contentsOf: url) else { error = "Не удалось прочитать файл."; return }
                parse(String(decoding: data, as: UTF8.self))
            case .failure:
                error = "Файл не выбран."
            }
        }
    }

    func parse(_ raw: String) {
        let batch = MemoryImport.extract(raw, today: model.today)
        guard !batch.items.isEmpty else {
            error = batch.chess > 0 ? "Нашлись только шахматные партии — они пропускаются." : "Не нашлось ничего, что можно сохранить."
            return
        }
        model.addToReview(batch)
        text = ""
        error = nil
        if closeAfter { dismiss() }
        onDone()
    }
}

/// Проверка: пункты по группам, можно поправить текст, тип, снять галочку или удалить.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDrop = false

    var batch: ReviewBatch { model.data.review }

    var body: some View {
        let items = batch.items
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if items.isEmpty {
                    EmptyState(systemImage: "checklist", title: "Проверять нечего",
                               message: "Импортируйте файл памяти или попросите предложения по направлениям.")
                } else {
                    Text("Отмеченное сохранится: цели — в «Цели», остальное — в память. Устаревшее и личное помечено, проверьте его.")
                        .font(Typo.caption).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                    if batch.chess > 0 {
                        Text("Пропущено шахматных записей: \(batch.chess).").font(Typo.caption).foregroundStyle(Palette.text2)
                    }
                    ForEach(ReviewKind.allCases, id: \.self) { kind in
                        let group = items.filter { $0.kind == kind }
                        if !group.isEmpty {
                            SectionHeader(title: "\(kind.groupTitle) · \(group.count)")
                            ForEach(group) { item in ReviewRow(item: item, update: update, remove: remove) }
                        }
                    }
                    Button("Сохранить отмеченное (\(items.filter(\.accept).count))") {
                        _ = model.applyReview()
                        dismiss()
                    }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("applyReview")
                    Button("Отбросить всё", role: .destructive) { confirmDrop = true }
                        .buttonStyle(SecondaryButtonStyle(color: Palette.danger))
                }
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .navigationTitle("Проверка")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        .confirmationDialog("Отбросить все пункты?", isPresented: $confirmDrop, titleVisibility: .visible) {
            Button("Отбросить", role: .destructive) { model.updateReview(ReviewBatch()); dismiss() }
        } message: { Text("Ничего из них не сохранится.") }
    }

    func update(_ item: ReviewItem) {
        var b = batch
        if let i = b.items.firstIndex(where: { $0.id == item.id }) { b.items[i] = item; model.updateReview(b) }
    }

    func remove(_ item: ReviewItem) {
        var b = batch
        b.items.removeAll { $0.id == item.id }
        model.updateReview(b)
    }
}

private struct ReviewRow: View {
    let item: ReviewItem
    let update: (ReviewItem) -> Void
    let remove: (ReviewItem) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .top, spacing: Space.s) {
                    Button {
                        var x = item; x.accept.toggle(); update(x)
                    } label: {
                        Image(systemName: item.accept ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(item.accept ? Palette.rest : Palette.text2)
                    }
                    .frame(minWidth: Space.touch, minHeight: Space.touch)
                    .accessibilityLabel(item.accept ? "Сохранить: да" : "Сохранить: нет")
                    TextField("Текст", text: $text, axis: .vertical)
                        .font(Typo.body).lineLimit(1...6)
                        .focused($focused)
                        .onChange(of: focused) { _, f in
                            if !f, text != item.text { var x = item; x.text = text; update(x) }
                        }
                }
                let notes = [item.date.map { "от \(Days.short($0))" }, item.stale.isEmpty ? nil : "возможно устарело: \(item.stale)",
                             item.sensitive ? "личное" : nil, item.why.isEmpty ? nil : item.why].compactMap { $0 }
                if !notes.isEmpty {
                    Text(notes.joined(separator: " · ")).font(Typo.caption)
                        .foregroundStyle(item.stale.isEmpty ? Palette.text2 : Palette.now)
                }
                if let t = item.template, !t.daily.isEmpty || !t.weekly.isEmpty {
                    Text((t.weekly.map(\.title) + t.daily.map(\.title)).joined(separator: " · "))
                        .font(Typo.caption).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Menu {
                        ForEach(ReviewKind.allCases, id: \.self) { k in
                            Button(k.title) { var x = item; x.kind = k; update(x) }
                        }
                    } label: { Label(item.kind.title, systemImage: "tag") }
                    Spacer()
                    Button("Удалить", role: .destructive) { remove(item) }
                }
                .font(Typo.caption.weight(.medium))
                .frame(minHeight: Space.touch)
            }
        }
        .onAppear { text = item.text }
        .onChange(of: item.text) { _, v in if !focused { text = v } }
    }
}
