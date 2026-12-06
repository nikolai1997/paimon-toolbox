import XCTest

final class PlannerViewLayoutTests: XCTestCase {
    func testPlannerHeaderAdaptsInsteadOfForcingSidebarCompression() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Views/PlannerView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("private var plannerHeader: some View"))
        XCTAssertTrue(source.contains("private var plannerTargetControls: some View"))
        XCTAssertTrue(source.contains("private var plannerLevelControls: some View"))
        XCTAssertGreaterThanOrEqual(source.components(separatedBy: "ViewThatFits(in: .horizontal)").count - 1, 2)
    }

    func testLevelRangePickerKeepsVisibleTitleAboveControls() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Views/PlannerView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("HStack(alignment: .top, spacing: 12)"))
        XCTAssertTrue(source.contains("VStack(alignment: .leading, spacing: 5)"))
        XCTAssertTrue(source.contains(".frame(width: 132, alignment: .leading)"))
    }

    func testStatisticsViewShowsBossFightEstimateSummary() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Views/PlannerView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("bossFightEstimates"))
        XCTAssertTrue(source.contains("头领预计"))
        XCTAssertTrue(source.contains("bossFightEstimateView"))
    }

    func testPlannerMaterialRowsResolveArtworkFromMetadata() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Views/PlannerView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("let url = material.artworkURL"))
        XCTAssertTrue(source.contains("materialArtwork(name: requirement.materialName"))
        XCTAssertTrue(source.contains("materialArtwork(name: estimate.bossMaterialName"))
        XCTAssertTrue(source.contains("name: item.materialName"))
    }

    func testPlannerUsesCompactAdaptiveGridForMultiplePlans() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Views/PlannerView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("private var plannerGridColumns: [GridItem]"))
        XCTAssertTrue(source.contains("GridItem(.adaptive(minimum: 420, maximum: 560)"))
        XCTAssertTrue(source.contains("LazyVGrid(columns: plannerGridColumns"))
        XCTAssertTrue(source.contains("private var plansGrid: some View"))
    }

    func testPlannerMaterialRowsSupportCompletionToggleAndDirectInput() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Views/PlannerView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("private func requirementRow(plan: CultivationPlan, requirement: MaterialRequirement) -> some View"))
        XCTAssertTrue(source.contains("Button"))
        XCTAssertTrue(source.contains("completionSystemImage(for: requirement)"))
        XCTAssertTrue(source.contains("completionTint(for: requirement)"))
        XCTAssertTrue(source.contains("TextField(\"拥有\", value: binding(for: plan, requirement: requirement), format: .number)"))
        XCTAssertTrue(source.contains("private func toggleRequirementCompletion(plan: CultivationPlan, requirement: MaterialRequirement)"))
        XCTAssertTrue(source.contains("? 0"))
    }

    func testPlannerShowsExactWeaponDataFailureInsteadOfFixedQuantities() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Stores/AppStore.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("CultivationCalculator.weaponUpgradeRequirements"))
        XCTAssertTrue(source.contains("当前资料缺少完整武器突破数量"))
        XCTAssertFalse(source.contains("suggestedRequired: [5, 23, 27]"))
    }

    func testFarmingSummaryKeepsNativeControlsOutOfResultRows() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Views/CultivationBatchView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let results = try XCTUnwrap(source.range(of: "switch farmingLayout {"))
        let summaryDefinition = try XCTUnwrap(source.range(of: "private func farmingSummary("))
        XCTAssertTrue(source[..<results.lowerBound].contains("farmingSummary(estimate,"))
        XCTAssertFalse(source[results.lowerBound..<summaryDefinition.lowerBound].contains("farmingSummary("))
        XCTAssertFalse(source.contains("expandedManualTargetID"))
    }

    func testFarmingArrangementIncludesMaterialInventoryAndOtherSources() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Views/CultivationBatchView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        XCTAssertFalse(source.contains("case materials ="))
        XCTAssertTrue(source.contains("acquisitionSource(item)"))
        XCTAssertTrue(source.contains("其他获取方式"))
        XCTAssertTrue(source.contains("materialDetails(entry, batch: batch)"))
        XCTAssertTrue(source.contains("setOwned(batch.id, row.name, $0)"))
        XCTAssertFalse(source.contains("manualMaterialsDetails"))
        XCTAssertFalse(source.contains("待获取材料（未计入估算）"))
    }
}
