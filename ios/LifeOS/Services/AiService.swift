import Foundation
import LifeOSCore

/// Облачный ИИ. Ключи разработчика в приложении отсутствуют: только ключ пользователя из Keychain.
/// Любая ошибка → nil и понятная причина; вызывающая сторона отвечает локальным алгоритмом.
enum AiService {
    static func complete(settings s: AppSettings, system: String, messages: [AiMessage]) async -> (reply: AiReply?, reason: String) {
        let p = s.aiProvider
        if p == .local { return (nil, "") }
        let key = Keychain.string(Keychain.apiKeyAccount(p)) ?? ""
        if let reason = AiProtocol.cloudBlockReason(s, hasKey: !key.isEmpty) { return (nil, reason) }
        guard let req = AiProtocol.request(provider: p, model: s.aiModel, baseUrl: s.aiBaseUrl, key: key, system: system, messages: messages) else {
            return (nil, "адрес модели не задан или небезопасен")
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 90
        config.urlCache = nil
        let session = URLSession(configuration: config)
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else { return (nil, AiProtocol.httpErrorReason(code)) }
            let reply = try AiProtocol.parse(provider: p, body: data)
            if reply.text.isEmpty { return (nil, "пустой ответ модели") }
            return (reply, "")
        } catch let e as URLError {
            switch e.code {
            case .notConnectedToInternet, .cannotFindHost, .networkConnectionLost, .dnsLookupFailed: return (nil, "нет подключения к интернету")
            case .timedOut: return (nil, "превышено время ожидания")
            case .appTransportSecurityRequiresSecureConnection: return (nil, "http запрещён системой для этого адреса")
            default: return (nil, "ошибка соединения (\(e.code.rawValue))")
            }
        } catch {
            return (nil, "не удалось разобрать ответ модели")
        }
    }
}
