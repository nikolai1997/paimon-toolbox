import SwiftUI
import WidgetKit

struct ToolboxWidgetContent: View {
    var size: ToolboxWidgetSize
    var layout: ToolboxWidgetLayout
    var snapshot: WidgetSnapshot

    var body: some View {
        Group {
            switch size {
            case .small: small
            case .medium: medium
            case .large: large
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(size == .large ? 18 : 16)
    }

    private var signIn: WidgetSignInSnapshot { snapshot.signIn }
    private var gacha: WidgetGachaSnapshot { snapshot.gacha }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                WidgetSymbol(name: symbol(for: layout.topic), tint: tint(for: layout.topic), theme: layout.theme)
                    .font(.system(size: 28, weight: .medium))
                Spacer(minLength: 4)
                if layout.topic == .signIn {
                    widgetText(signIn.statusText, size: 11, secondary: true)
                }
            }
            Spacer(minLength: 4)
            switch layout.topic {
            case .signIn:
                widgetText(signIn.nickname ?? "旅行者", size: 13)
                if let detail = accountDetail {
                    widgetText(detail, size: 11, secondary: true)
                }
                widgetText(signIn.isTodaySigned ? "刷新状态" : signIn.actionTitle, size: 11)
                    .padding(.top, 4)
            case .gacha:
                widgetText(layout.smallMetric.title, size: 11, secondary: true)
                if snapshot.gachaUnavailable == true {
                    unavailableText(.gacha)
                } else {
                    widgetText(layout.smallMetric.value(in: gacha), size: 20).monospacedDigit()
                }
            case .planner:
                widgetText("今日养成", size: 13)
                if let row = snapshot.planner.rows.first {
                    widgetText(row.targetName, size: 13)
                    widgetText(row.materialName, size: 11, secondary: true)
                    plannerProgress(row)
                } else if snapshot.plannerUnavailable == true {
                    unavailableText(.planner)
                } else {
                    widgetText("暂无待完成材料", size: 11, secondary: true)
                }
            }
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            moduleHeading(layout.topic, size: 13)
            switch layout.topic {
            case .signIn:
                widgetText("\(signIn.statusText) · \(signIn.nickname ?? "旅行者")", size: 12)
                if let detail = accountDetail {
                    widgetText(detail, size: 12, secondary: true)
                }
            case .gacha:
                if snapshot.gachaUnavailable == true {
                    unavailableText(.gacha)
                } else {
                    widgetText(gacha.lastFiveStarName, size: 12)
                    widgetText(gacha.totalPulls == 0 ? "同步记录后显示五星与垫数" : "最近五星", size: 12, secondary: true)
                }
            case .planner:
                if let row = snapshot.planner.rows.first {
                    widgetText("\(row.targetName) · \(row.materialName)", size: 12)
                    plannerProgress(row)
                } else if snapshot.plannerUnavailable == true {
                    unavailableText(.planner)
                } else {
                    widgetText("暂无待完成养成材料", size: 12, secondary: true)
                }
            }
            Spacer(minLength: 2)
            if !layout.metrics.isEmpty {
                metricRow(layout.metrics)
            }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .vertical) {
                largeModules(plannerRowLimit: layout.modules.count == 1 ? 4 : 2)
                largeModules(plannerRowLimit: layout.modules.count == 1 ? 2 : 1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                WidgetSymbol(name: "arrow.up.right.circle.fill", tint: .blue, theme: layout.theme)
                    .font(.system(size: 13))
                widgetText(largeActionTitle, size: 13)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .modifier(WidgetTile(tint: .blue, theme: layout.theme, strength: 0.42))
        }
    }

    private var largeActionTitle: String {
        guard layout.modules.count == 1 else { return "打开工具箱" }
        switch layout.modules.first {
        case .signIn: return signIn.isTodaySigned ? "刷新状态" : signIn.actionTitle
        case .gacha: return "打开祈愿记录"
        case .planner: return "打开养成规划"
        default: return "打开工具箱"
        }
    }

    private func largeModules(plannerRowLimit: Int) -> some View {
        let modules = layout.modules
        return VStack(spacing: 10) {
            if modules.count >= 2, !modules.prefix(2).contains(.planner) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(modules.prefix(2)) { module in
                        largeModule(module, expanded: false, plannerRowLimit: plannerRowLimit)
                    }
                }
                ForEach(modules.dropFirst(2)) { module in
                    largeModule(module, expanded: true, plannerRowLimit: plannerRowLimit)
                }
            } else {
                ForEach(modules) { module in
                    largeModule(module, expanded: modules.count < 3, plannerRowLimit: plannerRowLimit)
                }
            }
        }
    }

    private func largeModule(_ module: ToolboxWidgetModule, expanded: Bool, plannerRowLimit: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if expanded || module == .planner {
                moduleHeading(module, size: 13)
            } else {
                WidgetSymbol(name: symbol(for: module), tint: tint(for: module), theme: layout.theme)
                    .font(.system(size: 24, weight: .semibold))
                widgetText(module.title, size: 11, secondary: true)
            }
            switch module {
            case .signIn:
                widgetText(signIn.statusText, size: 18)
                widgetText(signIn.isSignedIn ? "本月 \(signIn.totalSignDay) 天" : signIn.actionTitle, size: 11, secondary: true)
            case .gacha:
                if snapshot.gachaUnavailable == true {
                    unavailableText(.gacha)
                } else {
                    widgetText("\(gacha.totalPulls.formatted()) 抽", size: 18).monospacedDigit()
                    if expanded {
                        widgetText(gacha.lastFiveStarName, size: 12)
                        metricRow([.activityPity, .standardPity, .fiveStarCount], showsTile: false)
                    } else {
                        widgetText("活动 \(gacha.activityPity) · 常驻 \(gacha.standardPity)", size: 11, secondary: true)
                    }
                }
            case .planner:
                if snapshot.planner.rows.isEmpty {
                    if snapshot.plannerUnavailable == true {
                        unavailableText(.planner)
                    } else {
                        widgetText("暂无待完成养成材料", size: 11, secondary: true)
                    }
                } else {
                    ForEach(snapshot.planner.rows.prefix(plannerRowLimit)) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                widgetText("\(row.targetName) · \(row.materialName)", size: 11)
                                Spacer(minLength: 4)
                                widgetText("\(row.owned.formatted())/\(row.required.formatted())", size: 11, secondary: true)
                                    .monospacedDigit()
                            }
                            plannerProgress(row)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .modifier(WidgetTile(tint: tint(for: module), theme: layout.theme, strength: 0.42))
    }

    private func plannerProgress(_ row: WidgetPlannerRow) -> some View {
        ProgressView(value: min(max(row.completion, 0), 1))
            .controlSize(.mini)
            .accessibilityLabel(row.materialName)
    }

    private func metricRow(_ metrics: [ToolboxWidgetMetric], showsTile: Bool = true) -> some View {
        HStack(spacing: 6) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        WidgetSymbol(name: metric.symbol, tint: tint(for: metric), theme: layout.theme)
                            .font(.system(size: 10))
                        widgetText(metric.title, size: 10)
                    }
                    widgetText(snapshot.gachaUnavailable == true ? "—" : metric.value(in: gacha),
                               size: metric == .lastFiveStar ? 12 : 16)
                        .monospacedDigit()
                }
                .padding(showsTile ? 8 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(WidgetTile(tint: tint(for: metric), theme: layout.theme, strength: showsTile ? 0.24 : 0))
            }
        }
    }

    private func moduleHeading(_ module: ToolboxWidgetModule, size: CGFloat) -> some View {
        HStack(spacing: 6) {
            WidgetSymbol(name: symbol(for: module), tint: tint(for: module), theme: layout.theme)
                .font(.system(size: size, weight: .medium))
            widgetText(module.title, size: size)
        }
    }

    private func unavailableText(_ module: ToolboxWidgetModule) -> some View {
        widgetText("\(module.title)暂不可用", size: 11, secondary: true)
    }

    private var accountDetail: String? {
        if !signIn.isSignedIn { return signIn.message ?? "登录后显示签到状态" }
        if layout.showUID, let uid = signIn.uid { return "UID \(uid)" }
        return nil
    }

    private func symbol(for module: ToolboxWidgetModule) -> String {
        switch module {
        case .signIn: signIn.isTodaySigned ? "checkmark.seal.fill" : "seal"
        case .gacha: "sparkles"
        case .planner: "checklist"
        }
    }

    private func tint(for module: ToolboxWidgetModule) -> Color {
        switch module {
        case .signIn: signIn.isTodaySigned ? .green : .orange
        case .gacha: .purple
        case .planner: .blue
        }
    }

    private func tint(for metric: ToolboxWidgetMetric) -> Color {
        switch metric {
        case .totalPulls: .blue
        case .activityPity: .orange
        case .standardPity: .green
        case .fiveStarCount, .lastFiveStar: .purple
        }
    }
}

// Keep text in WidgetKit's primary group with no scale, shadow, or material effect.
@MainActor
private func widgetText(_ value: String, size: CGFloat, secondary: Bool = false) -> some View {
    Text(value)
        .font(.system(size: size))
        .lineLimit(1)
        .truncationMode(.tail)
        .modifier(WidgetTextForeground(secondary: secondary))
}

private struct WidgetTextForeground: ViewModifier {
    var secondary: Bool
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        content.foregroundStyle(secondary && renderingMode == .fullColor ? .secondary : .primary)
    }
}

private struct WidgetSymbol: View {
    var name: String
    var tint: Color
    var theme: ToolboxWidgetTheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Image(systemName: name)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(renderingMode == .fullColor && theme == .classic ? tint : Color.primary)
            .accessibilityHidden(true)
    }
}

private struct WidgetTile: ViewModifier {
    var tint: Color
    var theme: ToolboxWidgetTheme
    var strength: Double
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        content.background {
            if renderingMode == .fullColor, theme == .classic, strength > 0 {
                RoundedRectangle(cornerRadius: 16)
                    .fill(tint.opacity(strength))
            }
        }
    }
}
