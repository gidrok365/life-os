import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AiProvider: String, CaseIterable, Codable, Sendable {
    case local = "LOCAL", anthropic = "ANTHROPIC", openai = "OPENAI", gemini = "GEMINI", compatible = "COMPATIBLE"

    public var title: String {
        switch self {
        case .local: "Локальный алгоритм (без сети)"
        case .anthropic: "Anthropic Claude"
        case .openai: "OpenAI"
        case .gemini: "Google Gemini"
        case .compatible: "Своя модель (OpenAI-совместимая)"
        }
    }
    public var defaultModel: String {
        switch self {
        case .local: ""
        case .anthropic: "claude-haiku-5-5"
        case .openai: "gpt-4.1-mini"
        case .gemini: "gemini-2.5-flash"
        case .compatible: "llama3.2"
        }
    }
    public var needsKey: Bool { self == .anthropic || self == .openai || self == .gemini }
    public var cloud: Bool { self != .local }
    public var note: String {
        switch self {
        case .local: "Работает офлайн, данные не покидают телефон."
        case .anthropic: "Платный API: постоянного бесплатного тарифа нет. Ключ: console.anthropic.com."
        case .openai: "Платный API: постоянного бесплатного тарифа нет. Ключ: platform.openai.com."
        case .gemini: "Есть бесплатная квота с низкими лимитами. Для пользователей в ЕЭЗ Google применяет к ней правила платного тарифа (без обучения на данных). Ключ: aistudio.google.com."
        case .compatible: "Ollama или LM Studio в домашней сети, например http://192.168.1.10:11434/v1. Ключ не обязателен."
        }
    }
}

public struct AiMessage: Sendable, Equatable {
    public let role: String
    public let text: String
    public init(role: String, text: String) { self.role = role; self.text = text }
}

public struct AiReply: Sendable, Equatable {
    public let text: String
    public let inputTokens: Int64
    public let outputTokens: Int64
}

/// Построение запросов и разбор ответов. Чистые функции — покрыты тестами.
public enum AiProtocol {
    private static func json(_ o: JSONDict) -> Data { (try? JSONSerialization.data(withJSONObject: o)) ?? Data() }
    private static func obj(_ d: Data) throws -> JSONDict {
        guard let o = try JSONSerialization.jsonObject(with: d) as? JSONDict else { throw CodecError("ответ не JSON-объект") }
        return o
    }
    private static func role(_ m: AiMessage) -> String { m.role == "assistant" ? "assistant" : "user" }

    public static func anthropicBody(model: String, system: String, messages: [AiMessage], maxTokens: Int = 900) -> Data {
        json(["model": model, "max_tokens": maxTokens, "system": system,
              "messages": messages.map { ["role": role($0), "content": $0.text] }])
    }

    public static func parseAnthropic(_ body: Data) throws -> AiReply {
        let o = try obj(body)
        guard let content = o["content"] as? [JSONDict] else { throw CodecError("нет content") }
        let text = content.filter { $0.str("type") == "text" }.map { $0.str("text") }.joined()
        let u = o["usage"] as? JSONDict ?? [:]
        return AiReply(text: text.trimmingCharacters(in: .whitespacesAndNewlines), inputTokens: u.int64("input_tokens"), outputTokens: u.int64("output_tokens"))
    }

    public static func openAiBody(model: String, system: String, messages: [AiMessage], maxTokens: Int = 900) -> Data {
        json(["model": model, "max_tokens": maxTokens,
              "messages": [["role": "system", "content": system]] + messages.map { ["role": role($0), "content": $0.text] }])
    }

    public static func parseOpenAi(_ body: Data) throws -> AiReply {
        let o = try obj(body)
        guard let choices = o["choices"] as? [JSONDict], let msg = choices.first?["message"] as? JSONDict else { throw CodecError("нет choices") }
        let u = o["usage"] as? JSONDict ?? [:]
        return AiReply(text: msg.str("content").trimmingCharacters(in: .whitespacesAndNewlines), inputTokens: u.int64("prompt_tokens"), outputTokens: u.int64("completion_tokens"))
    }

    public static func geminiBody(system: String, messages: [AiMessage], maxTokens: Int = 900) -> Data {
        json(["systemInstruction": ["parts": [["text": system]]],
              "contents": messages.map { ["role": $0.role == "assistant" ? "model" : "user", "parts": [["text": $0.text]]] },
              "generationConfig": ["maxOutputTokens": maxTokens]])
    }

    public static func parseGemini(_ body: Data) throws -> AiReply {
        let o = try obj(body)
        guard let cands = o["candidates"] as? [JSONDict], let content = cands.first?["content"] as? JSONDict,
              let parts = content["parts"] as? [JSONDict] else { throw CodecError("Пустой ответ Gemini") }
        let u = o["usageMetadata"] as? JSONDict ?? [:]
        return AiReply(text: parts.map { $0.str("text") }.joined().trimmingCharacters(in: .whitespacesAndNewlines),
                       inputTokens: u.int64("promptTokenCount"), outputTokens: u.int64("candidatesTokenCount"))
    }

    /// http:// разрешён только для адресов домашней сети; в интернет — только https.
    public static func isAllowedBaseUrl(_ url: String) -> Bool {
        guard let u = URLComponents(string: url.trimmingCharacters(in: .whitespaces)), let host = u.host, !host.isEmpty else { return false }
        switch u.scheme?.lowercased() {
        case "https": return true
        case "http":
            return host == "localhost" || host.hasSuffix(".local") || host.hasPrefix("127.") || host.hasPrefix("10.")
                || host.hasPrefix("192.168.") || RX.contains("^172\\.(1[6-9]|2\\d|3[01])\\.", host)
        default: return false
        }
    }

    /// Категории, которые реально можно отправить с учётом бесплатного тарифа и согласий.
    public static func effectiveCategories(_ s: AppSettings) -> Set<DataCategory> {
        s.freeTier && !s.sensitiveOnFreeTierConsent ? s.allowedCategories.filter { !$0.sensitive } : s.allowedCategories
    }

    public static func estimatedSpendEur(_ s: AppSettings) -> Double { Double(s.tokensThisMonth) / 1_000_000 * s.pricePerMTokensEur }

    public static func currentMonth(_ now: Date = Date()) -> String { String(Days.today(now).prefix(7)) }

    /// Причина, по которой облако сейчас нельзя использовать, или nil.
    public static func cloudBlockReason(_ s: AppSettings, hasKey: Bool, now: Date = Date()) -> String? {
        let p = s.aiProvider
        if !p.cloud { return nil }
        if !s.cloudConsent { return "нет согласия на облачную обработку (Настройки → ИИ)" }
        if p.needsKey && !hasKey { return "не задан API-ключ" }
        if p == .compatible && !isAllowedBaseUrl(s.aiBaseUrl) { return "адрес модели не задан или небезопасен (http разрешён только в домашней сети)" }
        if s.monthlyBudgetEur > 0 && s.usageMonth == currentMonth(now) && estimatedSpendEur(s) >= s.monthlyBudgetEur {
            return "достигнут месячный лимит расходов (\(Fmt.f2(s.monthlyBudgetEur)) €)"
        }
        return nil
    }

    public static func httpErrorReason(_ code: Int) -> String {
        switch code {
        case 401, 403: "ключ API отклонён (\(code))"
        case 429: "превышен лимит запросов провайдера (429)"
        case 500...599: "сервер ИИ недоступен (\(code))"
        default: "ошибка API (\(code))"
        }
    }

    /// Готовый HTTP-запрос к провайдеру.
    public static func request(provider p: AiProvider, model: String, baseUrl: String, key: String,
                               system: String, messages: [AiMessage]) -> URLRequest? {
        let m = model.isBlank ? p.defaultModel : model
        var r: URLRequest
        switch p {
        case .local: return nil
        case .anthropic:
            r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            r.setValue(key, forHTTPHeaderField: "x-api-key")
            r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            r.httpBody = anthropicBody(model: m, system: system, messages: messages)
        case .openai:
            r = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
            r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            r.httpBody = openAiBody(model: m, system: system, messages: messages)
        case .gemini:
            let safe = m.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? m
            r = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(safe):generateContent")!)
            r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            r.httpBody = geminiBody(system: system, messages: messages)
        case .compatible:
            var b = baseUrl.trimmingCharacters(in: .whitespaces)
            while b.hasSuffix("/") { b.removeLast() }
            guard isAllowedBaseUrl(b), let u = URL(string: b + "/chat/completions") else { return nil }
            r = URLRequest(url: u)
            if !key.isBlank { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            r.httpBody = openAiBody(model: m, system: system, messages: messages)
        }
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.timeoutInterval = 90
        return r
    }

    public static func parse(provider: AiProvider, body: Data) throws -> AiReply {
        switch provider {
        case .anthropic: try parseAnthropic(body)
        case .gemini: try parseGemini(body)
        default: try parseOpenAi(body)
        }
    }
}
