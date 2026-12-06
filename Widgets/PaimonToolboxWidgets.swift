import SwiftUI
import WidgetKit

struct ToolboxWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let layout: ToolboxWidgetLayout
}

struct ToolboxWidgetProvider: AppIntentTimelineProvider {
    private let snapshotStore: WidgetSnapshotStoring

    init(snapshotStore: WidgetSnapshotStoring? = nil) {
        if let snapshotStore {
            self.snapshotStore = snapshotStore
        } else {
            self.snapshotStore = (try? LocalWidgetSnapshotStore()) ?? EmptyWidgetSnapshotStore()
        }
    }

    func placeholder(in context: Context) -> ToolboxWidgetEntry {
        ToolboxWidgetEntry(date: Date(), snapshot: .empty, layout: .standard(for: context.family.toolboxSize))
    }

    func snapshot(for configuration: ToolboxWidgetIntent, in context: Context) async -> ToolboxWidgetEntry {
        entry(at: Date(), layout: configuration.layout(for: context.family.toolboxSize))
    }

    func timeline(for configuration: ToolboxWidgetIntent, in context: Context) async -> Timeline<ToolboxWidgetEntry> {
        let now = Date()
        let entry = entry(at: now, layout: configuration.layout(for: context.family.toolboxSize))
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }

    private func entry(at date: Date, layout: ToolboxWidgetLayout) -> ToolboxWidgetEntry {
        ToolboxWidgetEntry(
            date: date,
            snapshot: ((try? snapshotStore.load()) ?? .empty).normalized(at: date),
            layout: layout
        )
    }
}

struct EmptyWidgetSnapshotStore: WidgetSnapshotStoring {
    func load() throws -> WidgetSnapshot {
        .empty
    }

    func save(_ snapshot: WidgetSnapshot) throws {}
}

struct ToolboxWidgetEntryView: View {
    var entry: ToolboxWidgetEntry

    @Environment(\.widgetFamily) private var widgetFamily

    var body: some View {
        ToolboxWidgetContent(size: widgetFamily.toolboxSize, layout: entry.layout, snapshot: entry.snapshot)
            .widgetURL(entry.layout.destination(for: widgetFamily.toolboxSize))
            .containerBackground(for: .widget) {
                ToolboxWidgetBackground()
            }
    }
}

private extension WidgetFamily {
    var toolboxSize: ToolboxWidgetSize {
        switch self {
        case .systemSmall: .small
        case .systemMedium: .medium
        default: .large
        }
    }
}

private struct ToolboxWidgetBackground: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode != .fullColor {
            // WidgetKit supplies the glass in the desktop's accented appearance.
            Color.clear
        } else if #available(macOS 26.0, *) {
            Rectangle()
                .fill(.clear)
                .glassEffect(.regular, in: .rect(cornerRadius: 32, style: .continuous))
        } else {
            Rectangle()
                .fill(.regularMaterial)
        }
    }
}

@main
struct PaimonToolboxWidgetBundle: WidgetBundle {
    var body: some Widget {
        PaimonToolboxWidgets()
    }
}

struct PaimonToolboxWidgets: Widget {
    let kind = PaimonToolboxWidgetConfiguration.kind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: ToolboxWidgetIntent.self, provider: ToolboxWidgetProvider()) { entry in
            ToolboxWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("派蒙工具箱")
        .description("查看签到、祈愿记录和今日养成。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
