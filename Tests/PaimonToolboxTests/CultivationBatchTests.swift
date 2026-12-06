import Foundation
import XCTest
@testable import PaimonToolbox

final class CultivationBatchTests: XCTestCase {
    func testMixedTargetsAllocateSharedInventoryOnlyOnce() throws {
        let catalog = makeCatalog()
        let character = makeCharacterTarget()
        let weapon = makeWeaponTarget(copies: 2)
        var batch = CultivationBatch(targets: [character, weapon])
        let initial = catalog.requirements(for: batch)
        let mora = try XCTUnwrap(initial.rows.first { $0.name == "摩拉" })
        XCTAssertEqual(mora.usages.map(\.id), [character.id, weapon.id])
        let firstMora = try XCTUnwrap(mora.usages.first?.required)
        batch.setOwned(firstMora, for: "摩拉")

        let updated = catalog.requirements(for: batch)
        XCTAssertEqual(updated.rows.first { $0.name == "摩拉" }?.remaining, mora.required - firstMora)
        XCTAssertEqual(updated.materials(for: character.id).first { $0.name == "摩拉" }?.remaining, 0)
        XCTAssertEqual(updated.materials(for: weapon.id).first { $0.name == "摩拉" }?.owned, 0)
        XCTAssertLessThan(try XCTUnwrap(updated.targets.first?.completion), 1)
        XCTAssertEqual(updated.targets.last?.completion, 0)

        batch.setOwned(0, for: "摩拉")
        let unchecked = catalog.requirements(for: batch)
        XCTAssertTrue(unchecked.targets.allSatisfy { $0.completion == 0 })
        XCTAssertEqual(unchecked.rows.first { $0.name == "摩拉" }?.remaining, mora.required)
    }

    func testWeaponLevelExperienceAndCopies() throws {
        let catalog = makeCatalog()
        let weapon = makeWeaponTarget(copies: 2)
        let costs = try XCTUnwrap(catalog.costs(for: weapon))
        XCTAssertEqual(costs["精锻用魔矿"], 2 * 605)
        XCTAssertEqual(costs["摩拉"], 2 * (604_265 + 6 * 10_000))
        XCTAssertEqual(costs["孤云寒林的光砂"], 2 * 6)

        XCTAssertEqual(BatchWeaponExperience.cost(from: 1, to: 90, rarity: 5), 9_064_450)
        XCTAssertEqual(BatchWeaponExperience.cost(from: 70, to: 80, rarity: 5), 1_750_375)
        XCTAssertEqual(BatchWeaponExperience.cost(from: 1, to: 70, rarity: 1), 719_875)
        XCTAssertNil(BatchWeaponExperience.cost(from: 70, to: 71, rarity: 2))
        XCTAssertNil(BatchWeaponExperience.cost(from: 10, to: 4, rarity: 4))
    }

    func testMaterialHoverListsAllTargetsAndTheirRequiredQuantities() {
        let character = makeCharacterTarget()
        let weapon = makeWeaponTarget(copies: 1)
        let material = BatchMaterial(name: "摩拉", owned: 5, usages: [
            .init(id: character.id, target: character.name, required: 10),
            .init(id: weapon.id, target: weapon.name, required: 20)
        ])
        XCTAssertEqual(material.usageHelp, "香菱：\(10.formatted())\n武器：\(20.formatted())")
    }

    func testChangingFarmingPriorityKeepsAllTasksAndBatchTotals() throws {
        let catalog = makeCatalog()
        var character = makeCharacterTarget()
        character.normal.target = 10
        let weapon = makeWeaponTarget(copies: 1)
        var batch = CultivationBatch(targets: [character, weapon], inventory: ["摩拉": 60_000])
        let initial = catalog.requirements(for: batch)
        let now = try date("2026-06-29T08:00:00Z")
        let estimate = BatchFarmingEstimator.estimate(rows: initial.rows, catalog: catalog, settings: batch.farming, now: now)
        XCTAssertTrue(estimate.tasks.contains { $0.source.kind == .weekly })
        XCTAssertTrue(estimate.tasks.contains { $0.source.kind == .weapon })
        XCTAssertEqual(catalog.farmingPriority(for: nil, requirements: initial).orderedTasks(estimate.tasks).map(\.id),
                       estimate.tasks.map(\.id))

        batch.priorityTargetID = weapon.id
        let updated = catalog.requirements(for: batch)
        let priority = catalog.farmingPriority(for: batch.priorityTarget?.id, requirements: updated)
        let ordered = priority.orderedTasks(estimate.tasks)
        XCTAssertEqual(updated.targets.map(\.id), [character.id, weapon.id])
        XCTAssertEqual(updated.targets.map(\.completion), initial.targets.map(\.completion))
        XCTAssertEqual(updated.rows.map(\.remaining), initial.rows.map(\.remaining))
        XCTAssertTrue(priority.sourceIDs.contains("mora"))
        XCTAssertFalse(priority.sourceIDs.contains { $0.hasPrefix("weekly:") })
        XCTAssertTrue(priority.sourceIDs.contains(try XCTUnwrap(ordered.first?.id)))
        XCTAssertEqual(Set(ordered.map(\.id)), Set(estimate.tasks.map(\.id)))
        XCTAssertEqual(ordered.map(\.id), estimate.tasks.filter { priority.sourceIDs.contains($0.id) }.map(\.id)
                       + estimate.tasks.filter { !priority.sourceIDs.contains($0.id) }.map(\.id))

        let characterPriority = catalog.farmingPriority(for: character.id, requirements: updated)
        XCTAssertTrue(characterPriority.sourceIDs.contains { $0.hasPrefix("weekly:") })
        XCTAssertFalse(characterPriority.sourceIDs.contains { id in
            estimate.tasks.contains { $0.id == id && $0.source.kind == .weapon }
        })
    }

    func testPriorityIgnoresSharedMaterialsAlreadyAllocatedToSelectedTarget() {
        let first = makeCharacterTarget()
        let second = makeWeaponTarget(copies: 1)
        let mora = BatchMaterial(name: "摩拉", owned: 10, usages: [
            .init(id: first.id, target: first.name, required: 10),
            .init(id: second.id, target: second.name, required: 10)
        ])
        let requirements = BatchRequirements(rows: [mora], targets: [])
        let catalog = makeCatalog()
        XCTAssertTrue(catalog.farmingPriority(for: first.id, requirements: requirements).sourceIDs.isEmpty)
        XCTAssertEqual(catalog.farmingPriority(for: second.id, requirements: requirements).sourceIDs, ["mora"])
    }

    func testPriorityDefaultsOffAndRoundTripsByTargetID() throws {
        let character = makeCharacterTarget()
        let weapon = makeWeaponTarget(copies: 1)
        let batch = CultivationBatch(targets: [character, weapon])
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let oldData = try encoder.encode(batch)
        let oldPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: oldData) as? [String: Any])
        XCTAssertNil(oldPayload["priorityTargetID"])
        var restored = try decoder.decode(CultivationBatch.self, from: oldData)
        XCTAssertNil(restored.priorityTarget)

        restored.priorityTargetID = weapon.id
        restored = try decoder.decode(CultivationBatch.self, from: encoder.encode(restored))
        XCTAssertEqual(restored.priorityTarget, weapon)
        restored.targets.removeAll { $0.id == weapon.id }
        XCTAssertNil(restored.priorityTarget)
    }

    @MainActor
    func testMergedFarmingSectionsCoverEveryMaterialOnceAndIgnoreBudgetForAvailability() throws {
        let catalog = makeCatalog()
        let now = try date("2026-06-30T08:00:00Z")
        let rows = [row("摩拉", 120_000), row("常燃火种", 6), row("东风之爪", 12),
                    row("「勤劳」的教导", 50), row("「荣光」的哲学", 1),
                    row("碎屑", 1), row("断片", 2), row("绝云椒椒", 3), row("低", 1, owned: 1)]
        var settings = BatchFarmingSettings(dailyResin: 20)
        let estimate = BatchFarmingEstimator.estimate(rows: rows, catalog: catalog, settings: settings, now: now)
        let priority = BatchFarmingPriority(sourceIDs: ["domain:104313"], materialNames: ["碎屑"])
        let sections = CultivationBatchView.farmingSections(estimate, rows: rows, catalog: catalog, settings: settings,
                                                           now: now, priority: priority)
        let entries = sections.flatMap(\.entries)
        XCTAssertEqual(sections.map(\.kind), [.today, .closed, .anytime, .manual, .completed])
        XCTAssertEqual(sections.first?.entries.map(\.id.source), ["domain:104313", "weekly:风魔龙"])
        XCTAssertTrue(sections.first?.entries.first?.isPrioritized == true)
        XCTAssertNil(estimate.today["weekly:风魔龙"])
        XCTAssertEqual(entries.first { $0.name == "元素突破宝石" }?.materialNames, ["碎屑", "断片"])
        XCTAssertEqual(entries.flatMap(\.materialNames).sorted(), rows.map(\.name).sorted())
        XCTAssertEqual(Set(entries.map(\.id)).count, entries.count)
        XCTAssertEqual(BatchFarmingEstimator.todayResin(for: estimate.tasks, settings: settings, now: now), 230...330)

        settings.weeklyClaimWeek = BatchFarmingEstimator.weekStart(at: now)
        settings.weeklyClaimed = ["weekly:风魔龙"]
        let refreshed = CultivationBatchView.farmingSections(estimate, rows: rows, catalog: catalog, settings: settings,
                                                            now: now, priority: priority)
        XCTAssertTrue(refreshed.first { $0.kind == .closed }?.entries.contains { $0.id.source == "weekly:风魔龙" } == true)
        XCTAssertEqual(BatchFarmingEstimator.todayResin(for: estimate.tasks, settings: settings, now: now), 200...300)
    }

    func testTodayResinCountsAvailableWeeklyClaimsOnceAndSharesDiscounts() throws {
        let now = try date("2026-06-30T08:00:00Z")
        var settings = BatchFarmingSettings()
        settings.weeklyClaimWeek = BatchFarmingEstimator.weekStart(at: now)
        settings.weeklyClaimed = ["weekly:one", "weekly:two"]
        let tasks = (1...4).map {
            BatchFarmingTask(source: .init(id: "weekly:\($0)", name: "", material: "", kind: .weekly), runs: 5...7)
        }
        XCTAssertEqual(BatchFarmingEstimator.todayResin(for: tasks, settings: settings, now: now), 210...210)
    }

    @MainActor
    func testDownloadedCatalogWithoutStagesCanPlanDaybreakChroniclesAndLowRarityWeapons() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "metadata.json")
        let service = BundledMetadataService(metadataCacheURL: url, metadataFallbackURLs: [])
        var oldCatalog = try await service.loadMetadata()
        oldCatalog.version = "legacy-online-catalog"
        for index in oldCatalog.weapons.indices {
            oldCatalog.weapons[index].ascensionStages = nil
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let raw = try encoder.encode(oldCatalog)
        try raw.write(to: url)
        let restored = try await service.loadMetadata()
        XCTAssertEqual(restored.version, oldCatalog.version)
        XCTAssertEqual(try Data(contentsOf: url), raw)
        XCTAssertEqual(restored.weapons.count(where: { $0.ascensionStages != nil }), restored.weapons.count - 1)

        let catalog = BatchCultivationCatalog(restored)
        let costs = try XCTUnwrap(catalog.costs(for: .init(kind: .weapon, targetID: 15515, name: "黎明破晓之史", iconURL: nil)))
        XCTAssertEqual(costs, [
            "狮牙斗士的枷锁": 5, "狮牙斗士的铁链": 14, "狮牙斗士的镣铐": 14, "狮牙斗士的理想": 6,
            "沉重号角": 23, "黑铜号角": 27, "黑晶号角": 41, "寻宝鸦印": 15, "藏银鸦印": 23, "攫金鸦印": 27,
            "精锻用魔矿": 907, "摩拉": 1_131_445,
        ])

        let hunter = try XCTUnwrap(catalog.weapons[15101])
        XCTAssertEqual(hunter.ascensionStages?.map(\.breakpoint), [20, 40, 50, 60])
        let lowCosts = try XCTUnwrap(catalog.costs(for: .init(kind: .weapon, targetID: hunter.id, name: hunter.name,
                                                           iconURL: nil, targetLevel: 70)))
        XCTAssertEqual(lowCosts["寻宝鸦印"], 3)
        XCTAssertEqual(lowCosts["精锻用魔矿"], 72)
    }

    @MainActor
    func testBundledFallbackPreservesCompleteRemoteTablesAndRefusesMismatchedMaterials() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "metadata.json")
        let service = BundledMetadataService(metadataCacheURL: url, metadataFallbackURLs: [])
        var oldCatalog = try await service.loadMetadata()
        var complete = try XCTUnwrap(oldCatalog.weapons.first { $0.id == 15515 })
        complete.ascensionStages?[0].costs[0].count += 1
        var mismatched = try XCTUnwrap(oldCatalog.weapons.first { $0.id == 14525 })
        mismatched.ascensionStages = nil
        mismatched.materials = ["不同的材料"]
        oldCatalog.weapons = [complete, mismatched]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(oldCatalog).write(to: url)
        let restored = try await service.loadMetadata()
        XCTAssertEqual(restored.weapons, [complete, mismatched])
    }

    func testChangingLevelsUpdatesBossRunsAndAllowsAscensionOnly() throws {
        let catalog = makeCatalog()
        var target = makeCharacterTarget()
        target.currentLevel = 40
        target.targetLevel = 40
        target.targetAscended = true
        let now = Date(timeIntervalSince1970: 1_785_105_600)
        var batch = CultivationBatch(targets: [target])
        let first = catalog.requirements(for: batch)
        XCTAssertEqual(first.rows.first { $0.name == "常燃火种" }?.required, 2)
        XCTAssertNil(first.rows.first { $0.name == "大英雄的经验" })
        let previous = BatchFarmingEstimator.estimate(rows: first.rows, catalog: catalog, settings: batch.farming, now: now)
        XCTAssertEqual(previous.tasks.first { $0.source.kind == .boss }?.runs, 1...1)

        batch.targets[0].targetLevel = 80
        batch.targets[0].targetAscended = false
        batch.targets[0].currentAscended = true
        let second = catalog.requirements(for: batch)
        XCTAssertEqual(second.rows.first { $0.name == "常燃火种" }?.required, 24)
        let updated = BatchFarmingEstimator.estimate(rows: second.rows, catalog: catalog, settings: batch.farming, now: now)
        XCTAssertEqual(updated.tasks.first { $0.source.kind == .boss }?.runs, 8...12)
        XCTAssertGreaterThan(try XCTUnwrap(updated.days?.upperBound), try XCTUnwrap(previous.days?.upperBound))
    }

    func testSchedulesDomainAfterResetAndHonorsLimitedAllOpenSetting() throws {
        let monday = try date("2026-06-29T05:00:00+08:00")
        let rows = [row("「勤劳」的教导", 1)]
        let catalog = makeCatalog()
        var settings = BatchFarmingSettings(dailyResin: 100)
        let normal = BatchFarmingEstimator.estimate(rows: rows, catalog: catalog, settings: settings, now: monday)
        XCTAssertEqual(normal.days, 2...2)
        XCTAssertTrue(normal.today.isEmpty)
        let task = try XCTUnwrap(normal.tasks.first)
        XCTAssertEqual(task.source.location, "太山府")
        XCTAssertEqual(BatchFarmingEstimator.nextDomainDay(task.source, settings: settings, now: monday), 1)
        XCTAssertEqual(BatchFarmingEstimator.nextDomainDay(task.source, settings: settings,
                                                          now: try date("2026-06-30T03:00:00+08:00")), 1)
        settings.allDomainsOpen = true
        let allOpen = BatchFarmingEstimator.estimate(rows: rows, catalog: catalog, settings: settings, now: monday)
        XCTAssertEqual(allOpen.days, 1...1)
        XCTAssertEqual(allOpen.today[task.id], 1)
        XCTAssertEqual(allOpen.resin, 20...20)
    }

    func testLastTalentSeriesUsesLastDomainAfterCrownGap() throws {
        let catalog = makeCatalog()
        let result = BatchFarmingEstimator.estimate(rows: [row("「荣光」的哲学", 1)], catalog: catalog, settings: .init())
        let task = try XCTUnwrap(result.tasks.first)
        XCTAssertEqual(task.source.location, "荒坠的圣迹")
        XCTAssertEqual(task.source.weekdays, [1, 4, 7])
    }

    func testWeeklyRewardsGroupByBossAndWaitWhenAlreadyClaimed() throws {
        let monday = try date("2026-06-29T05:00:00+08:00")
        let rows = [row("东风之爪", 1), row("东风之翎", 1), row("智识之冕", 1)]
        let catalog = makeCatalog()
        var settings = BatchFarmingSettings()
        let result = BatchFarmingEstimator.estimate(rows: rows, catalog: catalog, settings: settings, now: monday)
        XCTAssertEqual(result.tasks.count, 1)
        XCTAssertEqual(result.manual.map(\.name), ["智识之冕"])
        let task = try XCTUnwrap(result.tasks.first)
        XCTAssertEqual(task.source.name, "风魔龙")
        XCTAssertEqual(result.days, 1...8)
        XCTAssertEqual(result.resin, 30...60)
        settings.weeklyClaimWeek = BatchFarmingEstimator.weekStart(at: monday)
        settings.weeklyClaimed.insert(task.id)
        let alreadyClaimed = BatchFarmingEstimator.estimate(rows: rows, catalog: catalog, settings: settings, now: monday)
        XCTAssertEqual(alreadyClaimed.days, 8...15)
        XCTAssertTrue(alreadyClaimed.today.isEmpty)
        let nextWeek = try date("2026-07-06T05:00:00+08:00")
        XCTAssertEqual(BatchFarmingEstimator.estimate(rows: rows, catalog: catalog, settings: settings, now: nextWeek).days, 1...8)
    }

    func testCraftingUsesOnlySurplusLowerTierMaterials() throws {
        let rows = [row("「勤劳」的教导", 2, owned: 5), row("「勤劳」的指引", 1)]
        let catalog = makeCatalog()
        let estimated = BatchFarmingEstimator.estimate(rows: rows, catalog: catalog, settings: .init())
        XCTAssertTrue(estimated.tasks.isEmpty)
        XCTAssertEqual(estimated.craftable.map(\.name), ["「勤劳」的指引"])
        let insufficient = BatchFarmingEstimator.estimate(
            rows: [row("「勤劳」的教导", 3, owned: 5), row("「勤劳」的指引", 1)],
            catalog: catalog, settings: .init()
        )
        XCTAssertEqual(insufficient.tasks.first?.runs, 1...1)
    }

    func testCraftingCarriesVeryLargeStockWithoutOverflow() {
        let rows = [
            row("「勤劳」的教导", 2, owned: Int.max),
            row("「勤劳」的指引", 2, owned: Int.max),
            row("「勤劳」的哲学", 2)
        ]
        let result = BatchFarmingEstimator.estimate(rows: rows, catalog: makeCatalog(), settings: .init())
        XCTAssertTrue(result.tasks.isEmpty)
        XCTAssertEqual(result.craftable.map(\.name), ["「勤劳」的哲学"])
    }

    func testMissingMetadataIsNotCountedAsReady() {
        let target = makeWeaponTarget(copies: 1)
        let result = BatchCultivationCatalog(nil).requirements(for: .init(targets: [target]))
        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertNil(result.targets.first?.completion)
    }

    @MainActor
    func testBatchLibraryPersistsAndDoesNotOverwriteUnreadableFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString).appending(path: "batches.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let library = CultivationBatchLibrary(location: url)
        library.load()
        let batch = CultivationBatch(name: "测试批次", targets: [makeWeaponTarget(copies: 2)], inventory: ["摩拉": 50])
        try library.save(batch)
        let reopened = CultivationBatchLibrary(location: url)
        reopened.load()
        XCTAssertEqual(reopened.batches, [batch])
        try reopened.delete(batch.id)
        XCTAssertEqual(reopened.batches, [])

        let invalid = Data("broken".utf8)
        try invalid.write(to: url)
        let corrupt = CultivationBatchLibrary(location: url)
        corrupt.load()
        XCTAssertNotNil(corrupt.loadError)
        XCTAssertThrowsError(try corrupt.save(batch))
        XCTAssertEqual(try Data(contentsOf: url), invalid)
    }

    private func row(_ name: String, _ count: Int, owned: Int = 0) -> BatchMaterial {
        .init(name: name, owned: owned, usages: [.init(id: UUID(), target: "目标", required: count)])
    }

    private func date(_ value: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: value))
    }

    private func makeCharacterTarget() -> BatchCultivationTarget {
        .init(kind: .character, targetID: 1, name: "香菱", iconURL: nil)
    }

    private func makeWeaponTarget(copies: Int) -> BatchCultivationTarget {
        .init(kind: .weapon, targetID: 1, name: "武器", iconURL: nil, copies: copies)
    }

    private func makeCatalog() -> BatchCultivationCatalog {
        let character = GameCharacter(id: 1, name: "香菱", element: "火", weaponType: "长柄武器",
                                      rarity: 4, region: "璃月", materials: [],
                                      cultivation: .init(ascensionGemNames: ["碎屑", "断片", "块", "宝石"],
                                                         bossMaterialName: "常燃火种", localSpecialtyName: "绝云椒椒",
                                                         commonMaterialNames: ["低", "中", "高"],
                                                         talentBookNames: ["「勤劳」的教导", "「勤劳」的指引", "「勤劳」的哲学"],
                                                         weeklyBossMaterialName: "东风之爪"))
        var second = character
        second.id = 2
        second.cultivation?.weeklyBossMaterialName = "东风之翎"
        let weapon = Weapon(id: 1, name: "武器", type: "长柄武器", rarity: 4, stat: "",
                            materials: [], ascensionStages: [20, 40, 50, 60, 70, 80].map {
                                .init(breakpoint: $0, costs: [.init(materialName: "摩拉", count: 10_000),
                                                               .init(materialName: "孤云寒林的光砂", count: 1)])
                            })
        let materials = [
            MaterialItem(id: 113011, name: "常燃火种", category: "", source: "30级以上爆炎树掉落"),
            .init(id: 113003, name: "东风之翎", category: "", source: "70级以上风魔龙挑战奖励"),
            .init(id: 113004, name: "东风之爪", category: "", source: "70级以上风魔龙挑战奖励"),
            .init(id: 104313, name: "「勤劳」的教导", category: "", source: ""),
            .init(id: 104314, name: "「勤劳」的指引", category: "", source: ""),
            .init(id: 104315, name: "「勤劳」的哲学", category: "", source: ""),
            .init(id: 104373, name: "「荣光」的哲学", category: "", source: ""),
            .init(id: 114013, name: "孤云寒林的光砂", category: "", source: ""),
        ]
        return BatchCultivationCatalog(.init(version: "test", updatedAt: .now, characters: [character, second],
                                             weapons: [weapon], materials: materials))
    }
}
