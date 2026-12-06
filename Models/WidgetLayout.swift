import AppIntents
import Foundation

enum ToolboxWidgetSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small, medium, large

    var id: Self { self }
    var title: String {
        switch self {
        case .small: "小尺寸"
        case .medium: "中尺寸"
        case .large: "大尺寸"
        }
    }
}

enum ToolboxWidgetTheme: String, AppEnum, CaseIterable, Identifiable, Codable {
    case classic, minimal

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "样式"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .classic: "经典彩色", .minimal: "简洁"
    ]
    var id: Self { self }
    var title: String { self == .classic ? "经典彩色" : "简洁" }
}

enum ToolboxWidgetModule: String, AppEnum, CaseIterable, Identifiable, Codable {
    case signIn, gacha, planner

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "内容"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .signIn: "签到", .gacha: "祈愿记录", .planner: "今日养成"
    ]
    var id: Self { self }
    var title: String {
        switch self {
        case .signIn: "签到"
        case .gacha: "祈愿记录"
        case .planner: "今日养成"
        }
    }
    var url: URL? {
        switch self {
        case .signIn: URL(string: "paimontoolbox://widget/refresh")
        case .gacha: URL(string: "paimontoolbox://gacha")
        case .planner: URL(string: "paimontoolbox://planner")
        }
    }
}

enum ToolboxWidgetMetric: String, AppEnum, CaseIterable, Identifiable, Codable {
    case totalPulls, activityPity, standardPity, fiveStarCount, lastFiveStar

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "祈愿指标"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .totalPulls: "总抽数", .activityPity: "活动垫数", .standardPity: "常驻垫数",
        .fiveStarCount: "五星数", .lastFiveStar: "最近五星"
    ]
    var id: Self { self }
    var title: String {
        switch self {
        case .totalPulls: "总抽数"
        case .activityPity: "活动垫数"
        case .standardPity: "常驻垫数"
        case .fiveStarCount: "五星数"
        case .lastFiveStar: "最近五星"
        }
    }
    var symbol: String {
        switch self {
        case .totalPulls: "tray.full"
        case .activityPity: "person.crop.circle.badge.clock"
        case .standardPity: "clock"
        case .fiveStarCount: "star"
        case .lastFiveStar: "sparkles"
        }
    }

    func value(in gacha: WidgetGachaSnapshot) -> String {
        switch self {
        case .totalPulls: gacha.totalPulls.formatted()
        case .activityPity: gacha.activityPity.formatted()
        case .standardPity: gacha.standardPity.formatted()
        case .fiveStarCount: gacha.fiveStarCount.formatted()
        case .lastFiveStar: gacha.lastFiveStarName
        }
    }
}

struct ToolboxWidgetLayout: Codable, Equatable, Sendable {
    var theme: ToolboxWidgetTheme = .classic
    var topic: ToolboxWidgetModule = .signIn
    var showUID = true
    var smallMetric: ToolboxWidgetMetric = .activityPity
    var metrics: [ToolboxWidgetMetric] = [.totalPulls, .activityPity, .standardPity]
    var modules: [ToolboxWidgetModule] = [.signIn, .gacha, .planner]

    static func standard(for size: ToolboxWidgetSize) -> Self {
        Self(topic: size == .medium ? .gacha : .signIn)
    }

    func normalized(for size: ToolboxWidgetSize) -> Self {
        var result = self
        var seenMetrics: Set<ToolboxWidgetMetric> = []
        result.metrics = Array(metrics.filter { seenMetrics.insert($0).inserted }.prefix(3))
        var seenModules: Set<ToolboxWidgetModule> = []
        result.modules = Array(modules.filter { seenModules.insert($0).inserted }.prefix(3))
        if size == .large, result.modules.isEmpty {
            result.modules = Self.standard(for: size).modules
        }
        return result
    }

    func destination(for size: ToolboxWidgetSize) -> URL? {
        if size != .large { return topic.url }
        let modules = normalized(for: size).modules
        if modules.count == 1 { return modules.first?.url }
        return URL(string: "paimontoolbox://overview")
    }
}

struct ToolboxWidgetPreset: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var size: ToolboxWidgetSize
    var layout: ToolboxWidgetLayout
}
