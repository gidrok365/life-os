import UIKit
import Social
import UniformTypeIdentifiers

/// «Поделиться» → запись в дневник LIFE OS. Текст ждёт в App Group и переносится в зашифрованную базу при открытии приложения.
final class ShareViewController: SLComposeServiceViewController {
    override func isContentValid() -> Bool {
        !(contentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasURL
    }

    private var hasURL: Bool {
        (extensionContext?.inputItems as? [NSExtensionItem])?.contains { item in
            (item.attachments ?? []).contains { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }
        } ?? false
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "LIFE OS"
        placeholder = "Запись в дневник"
        if SharedContainer.url == nil { placeholder = "Недоступно: эта сборка без App Groups" }
    }

    override func didSelectPost() {
        let text = (contentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = (extensionContext?.inputItems as? [NSExtensionItem])?.flatMap { $0.attachments ?? [] }
            .first { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }
        guard let provider else {
            save(text)
            return
        }
        provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] item, _ in
            let url = (item as? URL)?.absoluteString ?? ""
            let combined = [text, url].filter { !$0.isEmpty }.joined(separator: "\n")
            Task { @MainActor in self?.save(combined) }
        }
    }

    private func save(_ text: String) {
        if !text.isEmpty { SharedInbox.append(text) }
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }

    override func configurationItems() -> [Any]! { [] }
}
