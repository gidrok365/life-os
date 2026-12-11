import SwiftUI
import WebKit
import LifeOSCore

/// «Курс» и «Финансы» — веб-версия LIFE OS с вашего сервера внутри приложения.
/// Логика одна на веб и iPhone. Ключи банков и брокера хранятся только на сервере;
/// приложение держит лишь ключ доступа к серверу — в хранилище веб-вида, как браузер.
/// Нативная часть добавляет то, чего нет у веба: данные Apple Health (HealthKit), прочитанные этим приложением.
enum CourseWeb {
    static let url = URL(string: "https://lifeos.159-173-142-18.sslip.io/?app=ios")!
    static let sections: [(id: String, title: String)] = [("course", "Курс"), ("finance", "Финансы"), ("week", "Обзор"), ("sources", "Источники")]
}

struct CourseScreen: View {
    @Environment(AppModel.self) private var model
    @State private var state = WebState()

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            Picker("Раздел", selection: $model.courseSection) {
                ForEach(CourseWeb.sections, id: \.id) { Text($0.title).tag($0.id) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.xs)
            .accessibilityIdentifier("courseSection")

            ZStack {
                CourseWebShell(section: $model.courseSection, health: healthPayload(), state: state)
                if let err = state.error {
                    VStack(spacing: Space.m) {
                        Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(Palette.text2)
                        Text("Сервер не отвечает").font(Typo.title)
                        Text(err).font(Typo.body).foregroundStyle(Palette.text2).multilineTextAlignment(.center)
                        Text("Остальные разделы приложения работают без сети.").font(.footnote).foregroundStyle(Palette.text2)
                        Button("Повторить") { state.reload() }.buttonStyle(.primary)
                    }
                    .padding(Space.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.background)
                } else if state.loading {
                    ProgressView().controlSize(.large)
                }
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    /// Последние 30 дней из HealthKit в формате веб-версии. Ручные значения веб-версия не перезаписывает.
    func healthPayload() -> HealthPayload {
        let from = Days.add(model.today, days: -30)
        let keys: [String: String] = [HealthType.steps.rawValue: "steps", HealthType.sleepHours.rawValue: "sleepHours",
                                      HealthType.hrAvg.rawValue: "hrAvg", HealthType.hrRest.rawValue: "restingHr",
                                      HealthType.exerciseMin.rawValue: "workoutMin"]
        var rows: [String: [String: Double]] = [:]
        for m in model.data.health where m.source == HealthSource.healthKit && m.date >= from {
            guard let k = keys[m.type] else { continue }
            rows[m.date, default: [:]][k] = m.value
        }
        // Источники записей (например, «Mi Fitness») — из последней синхронизации HealthKit.
        var names: [String] = []
        if let s = model.data.healthSyncs.filter({ $0.source == HealthSource.healthKit }).max(by: { $0.at < $1.at }),
           let r = s.note.range(of: "источники: ") {
            names = s.note[r.upperBound...].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return HealthPayload(rows: rows, names: names)
    }
}

struct HealthPayload: Equatable {
    var rows: [String: [String: Double]]
    var names: [String]

    /// Вызов JS. Данные сериализуются JSONSerialization — в строку не попадает ничего, кроме чисел, дат и имён источников.
    var script: String? {
        guard !rows.isEmpty,
              let r = try? JSONSerialization.data(withJSONObject: rows),
              let n = try? JSONSerialization.data(withJSONObject: ["steps": names, "sleep": names, "hr": names]),
              let rs = String(data: r, encoding: .utf8), let ns = String(data: n, encoding: .utf8) else { return nil }
        return "window.lifeosNative && window.lifeosNative.health(\(rs), \(ns));"
    }
}

@MainActor @Observable
final class WebState {
    var loading = true
    var error: String?
    @ObservationIgnored weak var web: WKWebView?
    func reload() {
        error = nil; loading = true
        web?.load(URLRequest(url: CourseWeb.url))
    }
}

struct CourseWebShell: UIViewRepresentable {
    @Binding var section: String
    let health: HealthPayload
    let state: WebState

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default() // ключ сервера и данные «Курса» сохраняются между запусками
        cfg.userContentController.add(WeakHandler(context.coordinator), name: "lifeos")
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = UIColor(Palette.background)
        web.scrollView.backgroundColor = UIColor(Palette.background)
        web.allowsBackForwardNavigationGestures = false
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.pullToRefresh(_:)), for: .valueChanged)
        web.scrollView.refreshControl = refresh
        context.coordinator.web = web
        state.web = web
        web.load(URLRequest(url: CourseWeb.url))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard c.ready else { return }
        if section != c.shownSection {
            c.shownSection = section
            web.evaluateJavaScript("window.lifeosNative && window.lifeosNative.tab('\(section)');")
        }
        if health != c.sentHealth { c.sendHealth() }
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "lifeos")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: CourseWebShell
        weak var web: WKWebView?
        var ready = false
        var shownSection = ""
        var sentHealth: HealthPayload?

        init(_ parent: CourseWebShell) { self.parent = parent }

        func sendHealth() {
            sentHealth = parent.health
            if let js = parent.health.script { web?.evaluateJavaScript(js) }
        }

        @objc func pullToRefresh(_ sender: UIRefreshControl) {
            web?.reload()
            sender.endRefreshing()
        }

        // Веб сообщает, какой раздел открыт (например, после ссылки «Источники ›»).
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let tab = body["tab"] as? String else { return }
            if CourseWeb.sections.contains(where: { $0.id == tab }) {
                shownSection = tab
                if parent.section != tab { parent.section = tab }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            parent.state.loading = false
            parent.state.error = nil
            shownSection = parent.section
            webView.evaluateJavaScript("window.lifeosNative && window.lifeosNative.tab('\(parent.section)');")
            sendHealth()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }

        private func fail(_ error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            ready = false
            parent.state.loading = false
            parent.state.error = error.localizedDescription
        }

        // Внутри — только свой сервер. Остальные ссылки (api.monobank.ua и т. п.) открываются в Safari.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .cancel }
            if (url.host == CourseWeb.url.host && url.scheme == "https" && url.port == CourseWeb.url.port) || url.absoluteString == "about:blank" { return .allow }
            if url.scheme == "https" || url.scheme == "http" || url.scheme == "mailto" || url.scheme == "tel" {
                _ = await UIApplication.shared.open(url)
            }
            return .cancel
        }
    }
}

/// WKUserContentController держит обработчик сильной ссылкой — прослойка не даёт веб-виду утечь.
@MainActor
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}
