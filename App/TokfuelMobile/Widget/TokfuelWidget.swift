import AppIntents
import SwiftUI
import WidgetKit
import TokfuelSync

struct AccountEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "アカウント"
    static let defaultQuery = AccountQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct AccountQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [AccountEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [AccountEntity] {
        let macs = Sync.repository.cached()
        return AccountLine.all(macs).map {
            AccountEntity(id: $0.id, name: macs.count > 1 ? "\($0.account.name)（\($0.macName)）" : $0.account.name)
        }
    }
}

struct AccountIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "アカウント"

    @Parameter(title: "アカウント")
    var account: AccountEntity?
}

struct Entry: TimelineEntry {
    let date: Date
    let lines: [AccountLine]
    let selected: String?

    /// 選んでいなければ、残りが一番少ないもの。
    var focus: AccountLine? {
        if let selected, let line = lines.first(where: { $0.id == selected }) { return line }
        return ordered.first
    }

    var ordered: [AccountLine] {
        lines.sorted { ($0.window(at: date)?.remaining(at: date) ?? 101) < ($1.window(at: date)?.remaining(at: date) ?? 101) }
    }
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, lines: [], selected: nil) }

    func snapshot(for configuration: AccountIntent, in context: Context) async -> Entry {
        Entry(date: .now, lines: AccountLine.all(Sync.repository.cached()), selected: configuration.account?.id)
    }

    func timeline(for configuration: AccountIntent, in context: Context) async -> Timeline<Entry> {
        let macs = await Sync.repository.refresh().macs
        let now = Date.now
        let entries = WidgetTimeline.dates(for: macs, now: now, calendar: .current).map {
            Entry(date: $0, lines: AccountLine.all(macs), selected: configuration.account?.id)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(900)))
    }
}

struct TokfuelWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TokfuelWidget", intent: AccountIntent.self, provider: Provider()) { entry in
            WidgetContent(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("上限の残り")
        .description("Mac の Tokfuel が集計した残りを表示します。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct TokfuelWidgetBundle: WidgetBundle {
    var body: some Widget { TokfuelWidget() }
}
