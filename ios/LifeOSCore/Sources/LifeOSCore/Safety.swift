import Foundation

public enum SafetyLevel: Sendable { case medical, crisis }

public struct SafetyAlert: Sendable, Equatable {
    public let level: SafetyLevel
    public let title: String
    public let message: String
}

public struct Symptom: Sendable, Hashable {
    public let code: String
    public let title: String
    public let danger: Bool
}

/// Приложение не является медицинским инструментом. Эти правила нужны только для одного:
/// при признаках опасного состояния медицинская помощь ставится выше планирования.
public enum Safety {
    public static let symptoms: [Symptom] = [
        Symptom(code: "TREMOR_MILD", title: "Лёгкая дрожь рук", danger: false),
        Symptom(code: "SWEATING", title: "Потливость", danger: false),
        Symptom(code: "ANXIETY", title: "Тревога, раздражительность", danger: false),
        Symptom(code: "INSOMNIA", title: "Бессонница", danger: false),
        Symptom(code: "NAUSEA", title: "Тошнота", danger: false),
        Symptom(code: "HEADACHE", title: "Головная боль", danger: false),
        Symptom(code: "SEVERE_TREMOR", title: "Сильная дрожь всего тела", danger: true),
        Symptom(code: "SEIZURE", title: "Судороги", danger: true),
        Symptom(code: "HALLUCINATIONS", title: "Галлюцинации (вижу/слышу то, чего нет)", danger: true),
        Symptom(code: "CONFUSION", title: "Спутанность сознания, дезориентация", danger: true),
        Symptom(code: "HIGH_FEVER", title: "Высокая температура", danger: true),
        Symptom(code: "CHEST_PAIN", title: "Боль в груди, сильное сердцебиение", danger: true),
        Symptom(code: "VOMITING", title: "Многократная рвота", danger: true),
        Symptom(code: "SELF_HARM", title: "Мысли о самоповреждении", danger: true),
    ]

    public static let emergency = "112"
    public static let crisisPL = "116123"

    public static let medicalAlert = SafetyAlert(
        level: .medical,
        title: "Сначала — медицинская помощь",
        message: "Отмеченные признаки могут быть опасны, в том числе при отмене алкоголя. "
            + "Позвоните 112 или обратитесь в скорую помощь и не оставайтесь в одиночестве. "
            + "Планы и задачи сейчас не важны — LIFE OS не заменяет врача."
    )

    public static let crisisAlert = SafetyAlert(
        level: .crisis,
        title: "Вы не обязаны справляться в одиночку",
        message: "Если есть мысли причинить себе вред — свяжитесь с кем-то прямо сейчас. "
            + "При непосредственной опасности: 112. В Польше: 116 123 — кризисная линия для взрослых. "
            + "Можно также написать или позвонить близкому человеку."
    )

    private static let crisisWords = [
        "покончить с собой", "суицид", "не хочу жить", "убить себя", "самоповрежд",
        "порезать себя", "лучше бы меня не было", "свести сч", "хочу умереть",
    ]
    private static let medicalWords = [
        "судорог", "галлюцин", "белая горячка", "боль в груди", "не могу дышать",
        "потерял сознание", "потеряла сознание", "спутанност", "теряю сознание",
    ]

    public static func checkText(_ text: String) -> SafetyAlert? {
        let t = text.lowercased()
        if crisisWords.contains(where: { t.contains($0) }) { return crisisAlert }
        if medicalWords.contains(where: { t.contains($0) }) { return medicalAlert }
        return nil
    }

    public static func checkSymptoms<C: Collection>(_ codes: C) -> SafetyAlert? where C.Element == String {
        if codes.contains("SELF_HARM") { return crisisAlert }
        let danger = Set(symptoms.filter(\.danger).map(\.code))
        return codes.contains(where: { danger.contains($0) }) ? medicalAlert : nil
    }
}
