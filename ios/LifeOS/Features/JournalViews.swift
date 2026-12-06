import SwiftUI
import PhotosUI
import UIKit
import LifeOSCore

struct JournalView: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @State private var mood: Int?
    @State private var query = ""
    @State private var confirmDelete: JournalEntry?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showPhotos = false
    @FocusState private var focused: Bool

    var entries: [JournalEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? model.data.journal : model.data.journal.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var grouped: [(String, [JournalEntry])] {
        let g = Dictionary(grouping: entries, by: \.date)
        return g.keys.sorted(by: >).map { ($0, g[$0]!.sorted { $0.createdAt > $1.createdAt }) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                composer
                if !model.data.photos.isEmpty {
                    Button { showPhotos = true } label: {
                        Card(level: .row) {
                            HStack {
                                Label("Фотодневник: \(model.data.photos.count)", systemImage: "photo.on.rectangle")
                                    .font(Typo.body).foregroundStyle(Palette.text)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Palette.text2).accessibilityHidden(true)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                if grouped.isEmpty {
                    EmptyState(systemImage: "book.closed", title: query.isEmpty ? "Дневник пуст" : "Ничего не найдено",
                               message: query.isEmpty ? "Две строки вечером — и через неделю станут видны закономерности: что даёт энергию, а что забирает."
                                                      : "Попробуйте другое слово или часть слова.")
                }
                ForEach(grouped, id: \.0) { date, list in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(Days.pretty(date)).font(Typo.caption.weight(.semibold)).foregroundStyle(Palette.text2)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(list) { e in entryCard(e) }
                    }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Дневник")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск по дневнику")
        .confirmationDialog("Удалить запись?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible, presenting: confirmDelete) { e in
            Button("Удалить", role: .destructive) { model.write("Запись удалена") { try $0.deleteJournal(e.id) } }
        } message: { _ in Text("Запись будет удалена без возможности восстановления.") }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let jpeg = ImageTools.jpeg(from: d) {
                    model.addPhoto(jpeg, caption: draft.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                if let jpeg = image.jpegData(compressionQuality: 0.8) { model.addPhoto(jpeg, caption: "") }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showPhotos) { NavigationStack { PhotoDiaryView() } }
    }

    var composer: some View {
        Card {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Новая запись").font(Typo.headline).foregroundStyle(Palette.text)
                FieldBox {
                    TextField("Что сегодня важно?", text: $draft, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                        .accessibilityIdentifier("journalDraft")
                }
                ScaleSlider(title: "Настроение", value: $mood, identifier: "journalMood")
                HStack(spacing: Space.s) {
                    Button("Сохранить") {
                        model.addJournal(draft, mood: mood)
                        draft = ""; mood = nil; focused = false
                    }
                    .buttonStyle(.primary)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("saveJournal")
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Image(systemName: "photo").frame(width: Space.touch, height: Space.touch)
                    }
                    .accessibilityLabel("Добавить фото из галереи")
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: {
                            Image(systemName: "camera").frame(width: Space.touch, height: Space.touch)
                        }
                        .accessibilityLabel("Сделать фото")
                    }
                }
                .font(.title3)
                .foregroundStyle(Palette.focus)
                Text("Фото хранятся зашифрованными внутри LIFE OS и не попадают в приложение «Фото».")
                    .font(Typo.caption).foregroundStyle(Palette.text2)
            }
        }
    }

    func entryCard(_ e: JournalEntry) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(e.text).font(Typo.body).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: Space.s) {
                    Text(meta(e)).font(Typo.caption).foregroundStyle(Palette.text2)
                    Spacer()
                    ShareLink(item: e.text) { Image(systemName: "square.and.arrow.up").frame(width: Space.touch, height: Space.touch) }
                        .accessibilityLabel("Поделиться записью")
                    Button { confirmDelete = e } label: { Image(systemName: "trash").frame(width: Space.touch, height: Space.touch) }
                        .accessibilityLabel("Удалить запись")
                        .accessibilityIdentifier("deleteJournal")
                }
                .foregroundStyle(Palette.text2)
            }
        }
    }

    func meta(_ e: JournalEntry) -> String {
        let time = Date(timeIntervalSince1970: Double(e.createdAt) / 1000).formatted(.dateTime.hour().minute().locale(Days.ru))
        var parts = [time]
        if let m = e.mood { parts.append("настроение \(m)") }
        switch e.source {
        case "VOICE": parts.append("голос")
        case "SHARE": parts.append("из «Поделиться»")
        case "EVENING": parts.append("вечер")
        default: break
        }
        return parts.joined(separator: ", ")
    }
}

/// Быстрая запись (App Intent «Быстрая запись»).
struct QuickNoteView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.m) {
                FieldBox {
                    TextField("Запись в дневник", text: $text, axis: .vertical).lineLimit(4...10).focused($focused)
                }
                Button("Сохранить") { model.addJournal(text); dismiss() }
                    .buttonStyle(.primary)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
            }
            .padding(Space.screen)
            .screenBackground()
            .navigationTitle("Быстрая запись")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
            .onAppear { focused = true }
        }
    }
}

struct PhotoDiaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirm: PhotoEntry?
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: Space.xs)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: Space.xs) {
                ForEach(model.data.photos) { p in
                    PhotoThumb(entry: p)
                        .contextMenu { Button("Удалить", role: .destructive) { confirm = p } }
                        .onLongPressGesture { confirm = p }
                }
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .navigationTitle("Фотодневник")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        .confirmationDialog("Удалить фото?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { if let c = confirm { model.deletePhoto(c) } }
        }
    }
}

struct PhotoThumb: View {
    @Environment(AppModel.self) private var model
    let entry: PhotoEntry
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Palette.surface2
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .frame(height: 104)
        .clipShape(RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            Text(Days.short(entry.date)).font(.caption2.weight(.semibold)).padding(4)
                .background(.ultraThinMaterial, in: Capsule()).padding(4)
        }
        .accessibilityElement()
        .accessibilityLabel("Фото от \(Days.pretty(entry.date))\(entry.caption.isEmpty ? "" : ", \(entry.caption)")")
        .task {
            if let d = model.photos?.load(entry.fileName) { image = UIImage(data: d)?.preparingThumbnail(of: CGSize(width: 240, height: 240)) }
        }
    }
}

enum ImageTools {
    /// Перекодирует любое изображение в JPEG и уменьшает до 2048 px (без метаданных геопозиции).
    static func jpeg(from data: Data) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 2048
        let scale = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let r = UIGraphicsImageRenderer(size: size)
        return r.image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.8)
    }
}

/// Камера без сохранения снимка в «Фото».
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
