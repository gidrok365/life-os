import SwiftUI

/// Карточка — базовая поверхность.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) { content }
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Palette.hairline, lineWidth: 1))
    }
}

/// Фирменное кольцо ночи: доля от цели сна.
struct NightRing<Center: View>: View {
    var progress: Double
    var tint: Color = Theme.Palette.primary
    var lineWidth: CGFloat = 16
    @ViewBuilder var center: Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(Theme.Palette.surfaceRaised, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, shown)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center
        }
        .onAppear { animate(to: progress) }
        .onChange(of: progress) { _, value in animate(to: value) }
    }

    private func animate(to value: Double) {
        if reduceMotion { shown = value } else { withAnimation(.easeOut(duration: 0.9)) { shown = value } }
    }
}

/// Горизонтальная полоса фаз сна с легендой.
struct StageBar: View {
    struct Segment: Identifiable {
        let id: String
        let title: String
        let seconds: TimeInterval
        let color: Color
    }

    let segments: [Segment]

    var body: some View {
        let total = max(1, segments.map(\.seconds).reduce(0, +))
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(segments) { s in
                        Rectangle().fill(s.color)
                            .frame(width: max(2, (geo.size.width - CGFloat(segments.count - 1) * 2) * s.seconds / total))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 12)
            .accessibilityHidden(true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.m) { legend }
                VStack(alignment: .leading, spacing: Theme.Space.xs) { legend }
            }
        }
    }

    @ViewBuilder private var legend: some View {
        ForEach(segments) { s in
            HStack(spacing: Theme.Space.xs) {
                Circle().fill(s.color).frame(width: 8, height: 8)
                Text("\(s.title) \(SleepFormat.duration(s.seconds))")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Плитка с показателем.
struct StatTile: View {
    let title: String
    let value: String
    var tint: Color = Theme.Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text(title)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(Theme.Typography.metric)
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.s)
        .background(Theme.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Небольшая метка.
struct Chip: View {
    let text: String
    var tint: Color = Theme.Palette.textSecondary

    var body: some View {
        Text(text)
            .font(Theme.Typography.caption)
            .foregroundStyle(tint)
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, Theme.Space.xxs + 2)
            .background(Theme.Palette.surfaceRaised, in: Capsule())
    }
}

/// Основная кнопка на всю ширину.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.Palette.onPrimary)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap)
            .padding(.horizontal, Theme.Space.m)
            .background(Theme.Palette.primary, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.Palette.text)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap)
            .padding(.horizontal, Theme.Space.m)
            .background(Theme.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
