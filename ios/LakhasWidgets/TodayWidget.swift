import LakhasKit
import SwiftUI
import WidgetKit

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LakhasToday", provider: TodayProvider()) { entry in
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("widget.daily").font(.headline).foregroundStyle(Theme.Palette.primary)
                if let snapshot = entry.snapshot, snapshot.day == DayKey.make(entry.date) {
                    Label(snapshot.calories.formatted(), systemImage: "flame.fill").font(.title2.bold())
                    Text("widget.kcal").font(.caption)
                    Label(snapshot.water.formatted(), systemImage: "drop.fill").font(.headline)
                    Text("widget.water").font(.caption)
                } else { Text("widget.probe.openApp") }
            }.privacySensitive().containerBackground(Theme.Palette.surface, for: .widget)
        }.configurationDisplayName("widget.daily").description("widget.summary").supportedFamilies([.systemSmall])
    }
}

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: DailySnapshot?
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let tomorrow = Calendar.current.dateInterval(of: .day, for: .now)?.end ?? Date.now.addingTimeInterval(86400)
        completion(Timeline(entries: [read(), TodayEntry(date: tomorrow, snapshot: nil)], policy: .atEnd))
    }
    private func read() -> TodayEntry {
        let data = try? Data(contentsOf: DailySnapshot.url)
        return TodayEntry(date: .now, snapshot: data.flatMap { try? JSONDecoder().decode(DailySnapshot.self, from: $0) })
    }
}
