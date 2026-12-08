import AppIntents
import OSLog
import WidgetKit

private enum WidgetMetricSlot: String, AppEnum {
    case hidden, totalPulls, activityPity, standardPity, fiveStarCount, lastFiveStar

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "祈愿指标"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .hidden: "不显示", .totalPulls: "总抽数", .activityPity: "活动垫数",
        .standardPity: "常驻垫数", .fiveStarCount: "五星数", .lastFiveStar: "最近五星"
    ]

    var metric: ToolboxWidgetMetric? { ToolboxWidgetMetric(rawValue: rawValue) }
}

private enum WidgetModuleSlot: String, AppEnum {
    case hidden, signIn, gacha, planner

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "内容模块"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .hidden: "不显示", .signIn: "签到", .gacha: "祈愿记录", .planner: "今日养成"
    ]

    var module: ToolboxWidgetModule? { ToolboxWidgetModule(rawValue: rawValue) }
}

// Keep the former parameter and entity identities readable on existing widgets.
private enum WidgetLayoutSource: String, AppEnum {
    case custom, preset
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "配置来源"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .custom: "直接设置", .preset: "使用已存方案"
    ]
}

private struct WidgetPresetChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "小组件方案"
    static let defaultQuery = WidgetPresetQuery()
    let id: UUID
    let name: String
    let size: ToolboxWidgetSize

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(size.title)")
    }
}

private struct WidgetPresetQuery: EntityQuery {
    var size: ToolboxWidgetSize? = nil

    func entities(for identifiers: [UUID]) async throws -> [WidgetPresetChoice] {
        let choices = try WidgetPresetStore.local().load().filter { size == nil || $0.size == size }
        return identifiers.compactMap { id in
            choices.first { $0.id == id }.map { WidgetPresetChoice(id: $0.id, name: $0.name, size: $0.size) }
        }
    }
}

// Use the saved UUID as a plain parameter value; WidgetKit doesn't need to rehydrate an entity.
struct WidgetPresetOptions: DynamicOptionsProvider {
    static let direct = "direct"
    let size: ToolboxWidgetSize

    func results() async -> IntentItemCollection<String> {
        choices(from: (try? WidgetPresetStore.local().load()) ?? [])
    }

    func choices(from presets: [ToolboxWidgetPreset]) -> IntentItemCollection<String> {
        let items = [IntentItem(Self.direct, title: "直接设置")] + presets.filter { $0.size == size }.map { preset in
            IntentItem(preset.id.uuidString, title: "\(preset.name)")
        }
        return IntentItemCollection(sections: [IntentItemSection(items: items)])
    }
}

struct ToolboxWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "桌面小组件"
    static let description = IntentDescription("设置此小组件的内容和样式。")
    private static let logger = Logger(subsystem: "com.nikolai.paimon-toolbox", category: "WidgetPreset")

    @Parameter(title: "小尺寸方案", optionsProvider: WidgetPresetOptions(size: .small))
    private var smallPresetID: String?

    @Parameter(title: "中尺寸方案", optionsProvider: WidgetPresetOptions(size: .medium))
    private var mediumPresetID: String?

    @Parameter(title: "大尺寸方案", optionsProvider: WidgetPresetOptions(size: .large))
    private var largePresetID: String?

    @Parameter(title: "配置来源", default: .custom)
    private var source: WidgetLayoutSource

    @Parameter(title: "小尺寸方案", query: WidgetPresetQuery(size: .small))
    private var smallPreset: WidgetPresetChoice?

    @Parameter(title: "中尺寸方案", query: WidgetPresetQuery(size: .medium))
    private var mediumPreset: WidgetPresetChoice?

    @Parameter(title: "大尺寸方案", query: WidgetPresetQuery(size: .large))
    private var largePreset: WidgetPresetChoice?

    @Parameter(title: "样式", default: .classic)
    var theme: ToolboxWidgetTheme

    @Parameter(title: "显示 UID", default: true)
    var showUID: Bool

    @Parameter(title: "显示内容", default: .signIn)
    var smallTopic: ToolboxWidgetModule

    @Parameter(title: "祈愿指标", default: .activityPity)
    var smallMetric: ToolboxWidgetMetric

    @Parameter(title: "主内容", default: .gacha)
    var mediumTopic: ToolboxWidgetModule

    @Parameter(title: "祈愿指标 1", default: .totalPulls)
    private var metricOne: WidgetMetricSlot
    @Parameter(title: "祈愿指标 2", default: .activityPity)
    private var metricTwo: WidgetMetricSlot
    @Parameter(title: "祈愿指标 3", default: .standardPity)
    private var metricThree: WidgetMetricSlot

    @Parameter(title: "模块 1", default: .signIn)
    var moduleOne: ToolboxWidgetModule
    @Parameter(title: "模块 2", default: .gacha)
    private var moduleTwo: WidgetModuleSlot
    @Parameter(title: "模块 3", default: .planner)
    private var moduleThree: WidgetModuleSlot

    static var parameterSummary: some ParameterSummary {
        // The metadata extractor needs shorthand widget-family cases and literal string conditions.
        Switch(.widgetFamily) {
            Case(.systemSmall) {
                When(\.$smallPresetID, .hasNoValue) {
                    When(\.$source, .equalTo, .custom) {
                        Switch(\.$smallTopic) {
                            Case(.signIn) { Summary { \.$smallPresetID; \.$smallTopic; \.$theme; \.$showUID } }
                            Case(.gacha) { Summary { \.$smallPresetID; \.$smallTopic; \.$theme; \.$smallMetric } }
                            DefaultCase { Summary { \.$smallPresetID; \.$smallTopic; \.$theme } }
                        }
                    } otherwise: { Summary { \.$smallPresetID } }
                } otherwise: {
                    When(\.$smallPresetID, .equalTo, "direct") {
                        Switch(\.$smallTopic) {
                            Case(.signIn) { Summary { \.$smallPresetID; \.$smallTopic; \.$theme; \.$showUID } }
                            Case(.gacha) { Summary { \.$smallPresetID; \.$smallTopic; \.$theme; \.$smallMetric } }
                            DefaultCase { Summary { \.$smallPresetID; \.$smallTopic; \.$theme } }
                        }
                    } otherwise: {
                        Summary { \.$smallPresetID }
                    }
                }
            }
            Case(.systemMedium) {
                When(\.$mediumPresetID, .hasNoValue) {
                    When(\.$source, .equalTo, .custom) {
                        When(\.$mediumTopic, .equalTo, .signIn) {
                            Summary { \.$mediumPresetID; \.$mediumTopic; \.$theme; \.$showUID; \.$metricOne; \.$metricTwo; \.$metricThree }
                        } otherwise: {
                            Summary { \.$mediumPresetID; \.$mediumTopic; \.$theme; \.$metricOne; \.$metricTwo; \.$metricThree }
                        }
                    } otherwise: { Summary { \.$mediumPresetID } }
                } otherwise: {
                    When(\.$mediumPresetID, .equalTo, "direct") {
                        When(\.$mediumTopic, .equalTo, .signIn) {
                            Summary { \.$mediumPresetID; \.$mediumTopic; \.$theme; \.$showUID; \.$metricOne; \.$metricTwo; \.$metricThree }
                        } otherwise: {
                            Summary { \.$mediumPresetID; \.$mediumTopic; \.$theme; \.$metricOne; \.$metricTwo; \.$metricThree }
                        }
                    } otherwise: {
                        Summary { \.$mediumPresetID }
                    }
                }
            }
            Case(.systemLarge) {
                When(\.$largePresetID, .hasNoValue) {
                    When(\.$source, .equalTo, .custom) {
                        Summary { \.$largePresetID; \.$theme; \.$moduleOne; \.$moduleTwo; \.$moduleThree }
                    } otherwise: { Summary { \.$largePresetID } }
                } otherwise: {
                    When(\.$largePresetID, .equalTo, "direct") {
                        Summary { \.$largePresetID; \.$theme; \.$moduleOne; \.$moduleTwo; \.$moduleThree }
                    } otherwise: {
                        Summary { \.$largePresetID }
                    }
                }
            }
            DefaultCase { Summary() }
        }
    }

    func layout(for size: ToolboxWidgetSize, loadPresets: () throws -> [ToolboxWidgetPreset] = {
        try WidgetPresetStore.local().load()
    }) -> ToolboxWidgetLayout {
        let selection = switch size {
        case .small: smallPresetID
        case .medium: mediumPresetID
        case .large: largePresetID
        }
        let legacyID = switch size {
        case .small: smallPreset?.id
        case .medium: mediumPreset?.id
        case .large: largePreset?.id
        }
        let usesPreset = selection.map { $0 != WidgetPresetOptions.direct } ?? (source == .preset)
        if usesPreset {
            let id = selection.map { UUID(uuidString: $0) } ?? legacyID
            if let id {
                do {
                    if let preset = try loadPresets().first(where: { $0.id == id && $0.size == size }) {
                        let layout = preset.layout.normalized(for: size)
                        Self.logger.notice("Applied \(size.rawValue, privacy: .public) preset: topic=\(layout.topic.rawValue, privacy: .public), style=\(layout.theme.rawValue, privacy: .public)")
                        return layout
                    }
                    Self.logger.notice("Saved preset no longer exists for \(size.rawValue, privacy: .public)")
                } catch {
                    Self.logger.error("Unable to load saved preset: \(error.localizedDescription, privacy: .private)")
                }
            }
            var fallback = ToolboxWidgetLayout.standard(for: size)
            fallback.showUID = false
            return fallback
        }
        return ToolboxWidgetLayout(
            theme: theme,
            topic: size == .medium ? mediumTopic : smallTopic,
            showUID: showUID,
            smallMetric: smallMetric,
            metrics: [metricOne, metricTwo, metricThree].compactMap(\.metric),
            modules: [moduleOne] + [moduleTwo, moduleThree].compactMap(\.module)
        ).normalized(for: size)
    }

    init() {}

    init(presetID: UUID, size: ToolboxWidgetSize) {
        switch size {
        case .small: smallPresetID = presetID.uuidString
        case .medium: mediumPresetID = presetID.uuidString
        case .large: largePresetID = presetID.uuidString
        }
    }

    #if DEBUG
    init(legacyPreset preset: ToolboxWidgetPreset, selection: String? = nil) {
        source = .preset
        let choice = WidgetPresetChoice(id: preset.id, name: preset.name, size: preset.size)
        switch preset.size {
        case .small: smallPreset = choice; smallPresetID = selection
        case .medium: mediumPreset = choice; mediumPresetID = selection
        case .large: largePreset = choice; largePresetID = selection
        }
    }
    #endif
}
