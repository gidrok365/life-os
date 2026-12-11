import SwiftUI
import Charts
import LifeOSCore

/// Тренды за 7 / 30 ночей.
struct TrendsSection: View {
    @EnvironmentObject private var model: SleepModel
    @State private var days = 7

    var body: some View {
        let trend = model.trend(days: days)
        let nights = model.nights(lastDays: days).filter { !$0.inBedOnly }.sorted { $0.id < $1.id }

        Card {
            HStack {
                Text("Тренды")
                    .font(Theme.Typography.sectionTitle)
                    .foregroundStyle(Theme.Palette.text)
                Spacer()
                Picker("Период", selection: $days) {
                    Text("7 дней").tag(7)
                    Text("30 дней").tag(30)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .accessibilityIdentifier("trendPeriod")
            }

            if nights.isEmpty {
                Text("За этот период ночей со сном нет.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            } else {
                Chart {
                    ForEach(nights) { night in
                        BarMark(x: .value("Ночь", SleepFormat.date(fromId: night.id, calendar: model.calendar) ?? Date(), unit: .day),
                                y: .value("Часы", night.asleep / 3600))
                            .foregroundStyle(night.asleep >= 7 * 3600 ? Theme.Palette.primary : Theme.Palette.secondary)
                            .cornerRadius(4)
                    }
                    RuleMark(y: .value("Цель", 8))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .chartYScale(domain: 0...max(10, (nights.map(\.asleep).max() ?? 0) / 3600 + 1))
                .chartYAxis {
                    AxisMarks(values: [0.0, 4.0, 8.0]) { value in
                        AxisGridLine().foregroundStyle(Theme.Palette.hairline)
                        AxisValueLabel { Text("\(Int(value.as(Double.self) ?? 0)) ч") }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: days == 7 ? 1 : 7)) { _ in
                        AxisValueLabel(format: .dateTime.day(), centered: true)
                    }
                }
                .frame(height: 160)
                .accessibilityLabel("График сна по ночам")
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                StatTile(title: "Средний сон", value: trend.avgAsleep.map(SleepFormat.duration) ?? "—", tint: Theme.Palette.primary)
                StatTile(title: "Средний отбой", value: trend.avgBedtimeMinutesFrom18.map(SleepTrends.clock) ?? "—", tint: Theme.Palette.secondary)
                StatTile(title: "Разброс отбоя", value: trend.bedtimeSpreadMinutes.map { "±\(Int($0.rounded())) мин" } ?? "—",
                         tint: (trend.bedtimeSpreadMinutes ?? 0) > 60 ? Theme.Palette.warning : Theme.Palette.text)
            }
            Text("Ночей с данными: \(trend.nights) из \(days)")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .accessibilityIdentifier("trends")
    }
}
