import SwiftUI
import WidgetKit

struct JournalTimeline: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let today: Day

    init(date: Date, kind: JournalWidget, snapshot: WidgetSnapshot) {
        self.date = date
        today = Clock.today(now: date)
        self.snapshot = snapshot.forWidget(kind, on: today)
    }

    func route(_ kind: JournalWidget) -> WidgetRoute {
        switch kind {
        case .today: return .today
        case .month: return .month
        case .entry: return .entry(snapshot.excerpt == nil ? nil : today)
        }
    }
}

struct JournalProvider: TimelineProvider {
    let kind: JournalWidget

    func placeholder(in context: Context) -> JournalTimeline { preview() }

    private func preview() -> JournalTimeline {
        let now = Date()
        let day = Clock.today(now: now)
        let sample = WidgetSnapshot.Excerpt(date: day.iso, text: tr("widget.example"))
        return JournalTimeline(date: now, kind: kind, snapshot: WidgetSnapshot(excerpt: sample, entryEnabled: true))
    }

    func getSnapshot(in context: Context, completion: @escaping (JournalTimeline) -> Void) {
        // The gallery never previews a personal journal.
        completion(context.isPreview ? preview() : JournalTimeline(date: Date(), kind: kind, snapshot: snapshot()))
    }

    private func snapshot() -> WidgetSnapshot {
        WidgetSnapshot.read(from: WidgetSnapshot.location) ?? WidgetSnapshot()
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<JournalTimeline>) -> Void) {
        let data = snapshot()
        let now = Date()
        let next = Clock.nextRollover(after: now)
        // Carry tomorrow's date in the timeline even if the system delays the reload.
        let entries = [now, next].map { JournalTimeline(date: $0, kind: kind, snapshot: data) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

private struct JournalWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    let kind: JournalWidget
    let entry: JournalTimeline

    @ViewBuilder var body: some View {
        let face = WidgetFace(kind: kind, today: entry.today, snapshot: entry.snapshot, dark: colorScheme == .dark)
        if #available(macOS 14, *) {
            face.containerBackground(for: .widget) { face.paper }
        } else {
            face.background { face.paper }
        }
    }
}

private extension JournalWidget {
    @MainActor var configuration: some WidgetConfiguration {
        let kind = self
        return StaticConfiguration(kind: kind.kind, provider: JournalProvider(kind: kind)) { entry in
            JournalWidgetView(kind: kind, entry: entry).widgetURL(entry.route(kind).url)
        }
        .configurationDisplayName(Text(verbatim: kind.title))
        .description(Text(verbatim: tr("widget." + kind.rawValue + ".detail")))
        .supportedFamilies(kind == .entry ? [.systemMedium] : [.systemSmall])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}

private struct TodayWidget: Widget {
    var body: some WidgetConfiguration { JournalWidget.today.configuration }
}

private struct MonthWidget: Widget {
    var body: some WidgetConfiguration { JournalWidget.month.configuration }
}

private struct EntryWidget: Widget {
    var body: some WidgetConfiguration { JournalWidget.entry.configuration }
}

@main
struct MejournalWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        MonthWidget()
        EntryWidget()
    }
}
