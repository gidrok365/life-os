import SwiftUI
import LifeOSCore

// MARK: - Карточки

enum CardLevel { case hero, card, row }

struct Card<Content: View>: View {
    var level: CardLevel = .card
    var padding: CGFloat = Space.m
    var tint: Color? = nil
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var radius: CGFloat {
        switch level {
        case .hero: Radius.hero
        case .card: Radius.card
        case .row: Radius.row
        }
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint ?? Palette.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: scheme == .dark ? 1 : 0))
            // Тень — только у героя и только в светлой теме.
            .shadow(color: level == .hero && scheme == .light ? Color.black.opacity(0.06) : .clear, radius: 16, y: 6)
    }
}

// MARK: - Заголовки секций

struct SectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Typo.title).foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.xs)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(Typo.body.weight(.medium))
                    .foregroundStyle(Palette.focus)
                    .frame(minHeight: Space.touch)
            }
        }
    }
}

// MARK: - Кнопки

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Palette.focus
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typo.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(color.opacity(enabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var color: Color = Palette.focus
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typo.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(color)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .frame(maxWidth: .infinity, minHeight: Space.touch)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}
extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

// MARK: - Чип

struct Chip: View {
    let title: String
    var selected: Bool = false
    var color: Color = Palette.focus
    var systemImage: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xxs) {
                if let systemImage { Image(systemName: systemImage).imageScale(.small) }
                Text(title).lineLimit(2).multilineTextAlignment(.leading)
            }
            .font(Typo.caption.weight(.semibold))
            .foregroundStyle(selected ? Palette.onAccent : Palette.text)
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xs)
            .frame(minHeight: Space.touch)
            .background(selected ? color : Palette.surface2, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Перенос элементов по строкам (для чипов).
struct FlowLayout: Layout {
    var spacing: CGFloat = Space.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowH = max(rowH, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}

// MARK: - Шкала 1–10 с состоянием «нет данных»

struct ScaleSlider: View {
    let title: String
    @Binding var value: Int?
    var low: String = "плохо"
    var high: String = "отлично"
    var range: ClosedRange<Int> = 1...10
    var color: Color = Palette.focus
    var identifier: String = ""
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var valueText: String {
        if let value { return String(value) }
        return "нет данных"
    }

    private func isFilled(_ v: Int) -> Bool {
        guard let value else { return false }
        return v <= value
    }

    private func segment(_ v: Int) -> some View {
        Button {
            withAnimation(Motion.quick(reduce)) { value = (value == v ? nil : v) }
        } label: {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isFilled(v) ? color : Palette.surface2)
                .frame(height: 28)
                .frame(maxWidth: .infinity, minHeight: Space.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            Text(title).font(Typo.headline).foregroundStyle(Palette.text)
            if !typeSize.isAccessibilitySize { Spacer(minLength: Space.xs) }
            Text(valueText)
                .font(value == nil ? Typo.caption : Typo.metric)
                .foregroundStyle(value == nil ? Palette.text2 : color)
                .contentTransition(.numericText())
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            header
            HStack(spacing: Space.xxs) {
                ForEach(Array(range), id: \.self) { v in segment(v) }
            }
            HStack {
                Text(low)
                Spacer()
                Text(high)
            }
            .font(Typo.caption).foregroundStyle(Palette.text2)
            .accessibilityHidden(true)
        }
    }

    private var accessibilityValueText: String {
        if let value { return "\(value) из \(range.upperBound)" }
        return "нет данных"
    }

    private func adjust(_ dir: AccessibilityAdjustmentDirection) {
        switch dir {
        case .increment: value = Swift.min((value ?? range.lowerBound - 1) + 1, range.upperBound)
        case .decrement: value = value.flatMap { $0 <= range.lowerBound ? nil : $0 - 1 }
        @unknown default: break
        }
    }

    var body: some View {
        content
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValueText)
        .accessibilityIdentifier(identifier)
        .accessibilityAdjustableAction { adjust($0) }
    }
}

/// Числовой ввод со «нет данных» (сон в часах).
struct OptionalStepper: View {
    let title: String
    @Binding var value: Double?
    var step: Double = 0.5
    var range: ClosedRange<Double> = 0...16
    var start: Double = 7
    var unit: String = "ч"
    var identifier: String = ""

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(Typo.headline).foregroundStyle(Palette.text)
                Text(value.map { "\(Fmt.compact($0)) \(unit)" } ?? "нет данных")
                    .font(value == nil ? Typo.caption : Typo.metric)
                    .foregroundStyle(value == nil ? Palette.text2 : Palette.focus)
            }
            Spacer(minLength: Space.xs)
            Button { value = max((value ?? start + step) - step, range.lowerBound) } label: {
                Image(systemName: "minus").frame(width: Space.touch, height: Space.touch)
            }
            .accessibilityLabel("Меньше")
            Button { value = min((value ?? start - step) + step, range.upperBound) } label: {
                Image(systemName: "plus").frame(width: Space.touch, height: Space.touch)
            }
            .accessibilityLabel("Больше")
        }
        .buttonStyle(.plain)
        .font(Typo.headline)
        .foregroundStyle(Palette.focus)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Циферблат дня (фирменный элемент)

struct DayDial: View {
    let readiness: Int?
    let mode: DayMode
    let blocks: [PlanBlock]
    let nowMin: Int
    var size: CGFloat = 248
    var animate = true
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduce

    private let track: CGFloat = 14

    static func color(for kind: BlockKind) -> Color {
        switch kind {
        case .task: Palette.focus
        case .pinned: Palette.now
        case .breakTime, .lunch, .walk: Palette.rest
        }
    }

    var ringColor: Color { mode == .gentle ? Palette.rest : Palette.focus }

    var body: some View {
        ZStack {
            // Дорожка суток.
            Circle().stroke(Palette.surface2, lineWidth: track)
            // Часовые риски.
            ForEach(0..<24, id: \.self) { h in
                Capsule()
                    .fill(Palette.text2.opacity(h % 6 == 0 ? 0.9 : 0.35))
                    .frame(width: h % 6 == 0 ? 2 : 1, height: h % 6 == 0 ? 7 : 4)
                    .offset(y: -(size / 2 - track - 9))
                    .rotationEffect(.degrees(Double(h) * 15))
            }
            // Дуги плана.
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                let from = CGFloat(b.start) / 1440
                let to = CGFloat(max(b.start + 1, b.end - 2)) / 1440
                Circle()
                    .trim(from: from, to: from + (to - from) * progress)
                    .stroke(Self.color(for: b.kind), style: StrokeStyle(lineWidth: track, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            // Кольцо готовности.
            Circle()
                .stroke(Palette.surface2, lineWidth: 10)
                .padding(track + 22)
            Circle()
                .trim(from: 0, to: CGFloat(readiness ?? 0) / 100 * progress)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(track + 22)
            // Стрелка «сейчас».
            Capsule()
                .fill(Palette.now)
                .frame(width: 3, height: track + 10)
                .offset(y: -(size / 2) + (track + 10) / 2 - 5)
                .rotationEffect(.degrees(Double(nowMin) / 1440 * 360))
            Circle().fill(Palette.now).frame(width: 8, height: 8)
                .offset(y: -(size / 2) - 9)
                .rotationEffect(.degrees(Double(nowMin) / 1440 * 360))
            // Центр.
            VStack(spacing: 0) {
                Text(readiness.map(String.init) ?? "—")
                    .font(.system(size: size * 0.24, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("готовность")
                    .font(Typo.caption)
                    .foregroundStyle(Palette.text2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(width: size * 0.5)
        }
        .frame(width: size, height: size)
        .padding(Space.s)
        .onAppear {
            if animate && !reduce {
                progress = 0
                withAnimation(Motion.sweep(reduce)) { progress = 1 }
            } else { progress = 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("rhythmDial")
    }

    var accessibilityText: String {
        var s = readiness.map { "Готовность \($0) из 100, \(mode.title.lowercased())." } ?? "Готовность: нет данных."
        let tasks = blocks.filter { $0.kind == .task || $0.kind == .pinned }
        if let next = tasks.first(where: { $0.end > nowMin }) {
            s += " В плане задач: \(tasks.count). Дальше: \(next.title) в \(Days.hm(next.start))."
        } else if tasks.isEmpty { s += " План пуст." }
        return s
    }
}

/// Маленькое кольцо (виджеты, аналитика, цели).
struct RingGauge: View {
    let value: Double // 0...1
    var color: Color = Palette.focus
    var lineWidth: CGFloat = 6
    var body: some View {
        ZStack {
            Circle().stroke(Palette.surface2, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0, min(value, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - Задача

struct TaskRow: View {
    let task: TaskItem
    var showDate = false
    var goalTitle: String? = nil
    let onToggle: () -> Void
    var onOpen: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduce

    var meta: String {
        var parts: [String] = []
        if let s = task.startMin { parts.append(task.fixed ? "в \(Days.hm(s))" : Days.hm(s)) }
        if showDate, let d = task.date { parts.append(d == Days.today() ? "сегодня" : d == Days.tomorrow() ? "завтра" : Days.short(d)) }
        parts.append("\(task.estimateMin) мин")
        if task.energy == 1 { parts.append("лёгкая") }
        if task.energy == 3 { parts.append("тяжёлая") }
        if let goalTitle { parts.append("цель: \(goalTitle)") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            Button {
                withAnimation(Motion.spring(reduce)) { onToggle() }
            } label: {
                ZStack {
                    Circle().strokeBorder(task.done ? Palette.focus : Palette.text2, lineWidth: 2)
                        .background(Circle().fill(task.done ? Palette.focus : .clear))
                        .frame(width: 26, height: 26)
                    if task.done {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.onAccent)
                    }
                }
                .frame(width: Space.touch, height: Space.touch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.done ? "Отметить невыполненной" : "Отметить выполненной")
            .accessibilityIdentifier("toggle-\(task.title)")

            Button { onOpen?() } label: {
                HStack(spacing: Space.xs) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: Space.xxs) {
                            if task.priority == 3 {
                                Image(systemName: "star.fill").font(.caption).foregroundStyle(Palette.now)
                                    .accessibilityLabel("Главная")
                            }
                            if task.fixed {
                                Image(systemName: "pin.fill").font(.caption).foregroundStyle(Palette.now)
                                    .accessibilityLabel("Время закреплено")
                            }
                            Text(task.title)
                                .font(Typo.body)
                                .foregroundStyle(task.done ? Palette.text2 : Palette.text)
                                .strikethrough(task.done, color: Palette.text2)
                                .multilineTextAlignment(.leading)
                        }
                        Text(meta).font(Typo.caption).foregroundStyle(Palette.text2).multilineTextAlignment(.leading)
                        if !task.done && !task.why.isEmpty {
                            Text(task.why).font(Typo.caption).italic().foregroundStyle(Palette.text2).multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 0)
                    if onOpen != nil {
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.text2)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: Space.touch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(onOpen == nil)
            .accessibilityIdentifier("task-\(task.title)")
        }
    }
}

// MARK: - Таймлайн плана

struct PlanTimeline: View {
    let blocks: [PlanBlock]
    let nowMin: Int
    var isToday = true
    @ScaledMetric(relativeTo: .body) private var timeColumn: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                let current = isToday && b.start <= nowMin && nowMin < b.end
                HStack(alignment: .top, spacing: Space.s) {
                    Text(Days.hm(b.start))
                        .font(Typo.caption.monospacedDigit().weight(current ? .bold : .regular))
                        .foregroundStyle(current ? Palette.now : Palette.text2)
                        .frame(width: timeColumn, alignment: .leading)
                        .padding(.top, b.isRest ? Space.xs : Space.s)
                    HStack(spacing: Space.s) {
                        RoundedRectangle(cornerRadius: 2).fill(DayDial.color(for: b.kind)).frame(width: 4)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: Space.xxs) {
                                if b.kind == .pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(Palette.now) }
                                Text(b.title).font(b.isRest ? Typo.caption : Typo.body)
                                    .foregroundStyle(b.isRest ? Palette.text2 : Palette.text)
                                    .multilineTextAlignment(.leading)
                            }
                            Text("\(Days.hm(b.start))–\(Days.hm(b.end)) · \(b.end - b.start) мин\(current ? " · сейчас" : "")")
                                .font(Typo.caption.monospacedDigit())
                                .foregroundStyle(current ? Palette.now : Palette.text2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, b.isRest ? Space.xs : Space.s)
                    .padding(.horizontal, Space.s)
                    .background(b.isRest ? Palette.restSoft.opacity(0.5) : Palette.surface,
                                in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        .strokeBorder(current ? Palette.now : .clear, lineWidth: 1.5))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Баннер безопасности

struct SafetyBanner: View {
    let alert: SafetyAlert

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.s) {
                Image(systemName: "cross.case.fill").font(.title3).foregroundStyle(Palette.danger)
                    .accessibilityHidden(true)
                Text(alert.title).font(Typo.headline).foregroundStyle(Palette.text)
            }
            Text(alert.message).font(Typo.body).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: URL(string: "tel:112")!) {
                Label("Позвонить 112", systemImage: "phone.fill")
            }
            .buttonStyle(PrimaryButtonStyle(color: Palette.danger))
            .accessibilityIdentifier("call112")
            if alert.level == .crisis {
                Link(destination: URL(string: "tel:116123")!) {
                    Label("Кризисная линия 116 123", systemImage: "phone")
                }
                .buttonStyle(SecondaryButtonStyle(color: Palette.danger))
                .accessibilityIdentifier("call116123")
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.dangerSoft, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.danger, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("safetyBanner")
    }
}

// MARK: - Пустое состояние

struct EmptyState: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Image(systemName: systemImage).font(.title2).foregroundStyle(Palette.focus).accessibilityHidden(true)
            Text(title).font(Typo.headline).foregroundStyle(Palette.text)
            Text(message).font(Typo.body).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.secondary)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }
}

// MARK: - Плитка показателя

struct MetricTile: View {
    let value: String
    let label: String
    var color: Color = Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(value).font(Typo.metric).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(Typo.caption).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Поле ввода на поверхности.
struct FieldBox<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .font(Typo.body)
            .padding(Space.s)
            .frame(minHeight: Space.touch)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }
}

/// Простая полоса прогресса.
struct ProgressBar: View {
    let value: Double
    var color: Color = Palette.focus
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.surface2)
                Capsule().fill(color).frame(width: g.size.width * max(0, min(value, 1)))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// Тост — короткое подтверждение действия.
struct Toast: View {
    let text: String
    var body: some View {
        Text(text)
            .font(Typo.body.weight(.medium))
            .foregroundStyle(Palette.background)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s)
            .background(Palette.text, in: Capsule())
            .padding(.horizontal, Space.screen)
            .accessibilityAddTraits(.isStaticText)
    }
}
