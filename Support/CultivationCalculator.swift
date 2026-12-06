import Foundation

struct CultivationLevelRange: Equatable {
    var current: Int
    var target: Int
    var currentAscended = false
    var targetAscended = false

    var normalized: CultivationLevelRange {
        CultivationLevelRange(
            current: max(current, 1),
            target: max(target, max(current, 1)),
            currentAscended: currentAscended,
            targetAscended: targetAscended
        )
    }

    func crosses(_ breakpoint: Int) -> Bool {
        (current < breakpoint || (current == breakpoint && !currentAscended))
            && (target > breakpoint || (target == breakpoint && targetAscended))
    }
}

struct CultivationMaterialStatistic: Identifiable, Equatable {
    var id: String { materialName }
    var materialName: String
    var required: Int
    var owned: Int

    var remaining: Int {
        max(required - owned, 0)
    }
}

enum BatchWeaponExperience {
    static let material = "精锻用魔矿"

    static func cost(from current: Int, to target: Int, rarity: Int) -> Int? {
        guard (1...cumulative.count).contains(rarity), current >= 1, target >= current else { return nil }
        let curve = cumulative[rarity - 1]
        guard target <= curve.count else { return nil }
        return curve[target - 1] - curve[current - 1]
    }

    // Cumulative weapon EXP by rarity and level (1-based in game).
    // https://wiki.biligame.com/ys/武器
    private static let cumulative = [
        [
            0, 125, 325, 600, 950, 1425, 2000, 2700, 3550, 4550,
            5700, 7000, 8475, 10125, 11975, 14025, 16275, 18725, 21400, 24325,
            27475, 31050, 34875, 38975, 43375, 48075, 53075, 58375, 63975, 69900,
            76175, 82775, 89725, 97050, 104725, 112775, 121200, 130025, 139250, 148875,
            158900, 169875, 181300, 193175, 205525, 218350, 231650, 245425, 259700, 274500,
            289800, 306425, 323600, 341325, 359625, 378500, 397975, 418050, 438725, 460025,
            481950, 505625, 529975, 555000, 580700, 607100, 634225, 662050, 690600, 719875,
        ],
        [
            0, 175, 450, 850, 1400, 2100, 2975, 4025, 5275, 6750,
            8450, 10400, 12625, 15100, 17875, 20925, 24300, 28000, 32025, 36400,
            41125, 46475, 52225, 58400, 65000, 72025, 79500, 87450, 95875, 104775,
            114175, 124075, 134525, 145500, 157025, 169100, 181750, 194975, 208800, 223225,
            238275, 254725, 271850, 289675, 308200, 327425, 347375, 368050, 389475, 411650,
            434600, 459525, 485275, 511875, 539325, 567650, 596875, 626975, 658000, 689950,
            722825, 758325, 794825, 832350, 870925, 910525, 951200, 992950, 1035775, 1079675,
        ],
        [
            0, 275, 700, 1300, 2100, 3125, 4400, 5950, 7800, 9975,
            12475, 15350, 18600, 22250, 26300, 30800, 35750, 41150, 47050, 53475,
            60400, 68250, 76675, 85725, 95400, 105725, 116700, 128350, 140700, 153750,
            167550, 182075, 197375, 213475, 230375, 248075, 266625, 286025, 306300, 327475,
            349525, 373675, 398800, 424925, 452075, 480275, 509525, 539850, 571275, 603825,
            637475, 674025, 711800, 750800, 791075, 832625, 875475, 919625, 965125, 1011975,
            1060200, 1112275, 1165825, 1220875, 1277425, 1335525, 1395175, 1456400, 1519200, 1583600,
            1649625, 1720700, 1793525, 1868100, 1944450, 2022600, 2102600, 2184450, 2268150, 2353725,
            2441225, 2544500, 2660575, 2791000, 2937500, 3102050, 3286825, 3494225, 3727000, 3988200,
        ],
        [
            0, 400, 1025, 1925, 3125, 4675, 6625, 8975, 11775, 15075,
            18875, 23225, 28150, 33675, 39825, 46625, 54125, 62325, 71275, 81000,
            91500, 103400, 116175, 129875, 144525, 160150, 176775, 194425, 213125, 232900,
            253800, 275825, 299025, 323400, 349000, 375825, 403925, 433325, 464050, 496125,
            529550, 566125, 604200, 643800, 684950, 727675, 772000, 817950, 865550, 914850,
            965850, 1021225, 1078450, 1137550, 1198575, 1261525, 1326450, 1393350, 1462275, 1533250,
            1606300, 1685200, 1766325, 1849725, 1935425, 2023450, 2113825, 2206575, 2301725, 2399300,
            2499350, 2607025, 2717350, 2830350, 2946050, 3064475, 3185675, 3309675, 3436500, 3566175,
            3698750, 3855225, 4031100, 4228700, 4450675, 4699975, 4979925, 5294175, 5646875, 6042650,
        ],
        [
            0, 600, 1550, 2900, 4700, 7025, 9950, 13475, 17675, 22625,
            28325, 34850, 42250, 50550, 59775, 69975, 81225, 93525, 106950, 121550,
            137300, 155150, 174325, 194875, 216850, 240300, 265250, 291725, 319775, 349450,
            380800, 413850, 448650, 485225, 523625, 563875, 606025, 650125, 696225, 744350,
            794500, 849375, 906500, 965900, 1027625, 1091725, 1158225, 1227150, 1298550, 1372500,
            1449000, 1532075, 1617925, 1706575, 1798125, 1892550, 1989950, 2090300, 2193700, 2300175,
            2409750, 2528100, 2649800, 2774900, 2903450, 3035500, 3171075, 3310200, 3452925, 3599300,
            3749375, 3910900, 4076400, 4245900, 4419450, 4597100, 4778900, 4964900, 5155150, 5349675,
            5548550, 5783275, 6047100, 6343500, 6676475, 7050425, 7470350, 7941725, 8470775, 9064450,
        ],
    ]
}

struct CultivationBossFightEstimate: Identifiable, Equatable {
    var id: String { bossMaterialName }
    var bossMaterialName: String
    var remainingMaterialCount: Int
    var estimatedFightCount: Int
    var materialDropsPerFight: Int
}

enum WeaponCultivationResult: Equatable {
    case exact([String: Int])
    case unavailable
}

enum CultivationCalculator {
    static let moraName = "摩拉"
    static let heroExperienceName = "大英雄的经验"
    static let crownName = "智识之冕"

    static func characterRequirements(
        materials: CharacterCultivationMaterials,
        levelRange: CultivationLevelRange,
        normalAttackRange: CultivationLevelRange,
        elementalSkillRange: CultivationLevelRange,
        elementalBurstRange: CultivationLevelRange
    ) -> [String: Int] {
        var totals: [String: Int] = [:]
        addCharacterLevelRequirements(to: &totals, materials: materials, range: levelRange)
        addTalentRequirements(to: &totals, materials: materials, range: normalAttackRange)
        addTalentRequirements(to: &totals, materials: materials, range: elementalSkillRange)
        addTalentRequirements(to: &totals, materials: materials, range: elementalBurstRange)
        return totals
    }

    static func materialRequirements(from totals: [String: Int]) -> [MaterialRequirement] {
        totals
            .filter { !$0.key.isEmpty && $0.value > 0 }
            .sorted { lhs, rhs in
                if lhs.key == moraName { return true }
                if rhs.key == moraName { return false }
                if lhs.key == heroExperienceName { return true }
                if rhs.key == heroExperienceName { return false }
                return lhs.key.localizedStandardCompare(rhs.key) == .orderedAscending
            }
            .map { name, required in
                MaterialRequirement(id: name, materialName: name, required: required, owned: 0)
            }
    }

    static func weaponRequirements(
        stages: [WeaponAscensionStage]?,
        levelRange: CultivationLevelRange,
        rarity: Int = 5
    ) -> WeaponCultivationResult {
        guard let stages, hasCompleteWeaponStages(stages, rarity: rarity) else {
            return .unavailable
        }

        let range = levelRange.normalized
        var totals: [String: Int] = [:]
        for stage in stages where range.crosses(stage.breakpoint) {
            for cost in stage.costs {
                add(cost.materialName, cost.count, to: &totals)
            }
        }
        return .exact(totals)
    }

    static func weaponUpgradeRequirements(for weapon: Weapon, levelRange: CultivationLevelRange) -> WeaponCultivationResult {
        let range = levelRange.normalized
        guard let experience = BatchWeaponExperience.cost(from: range.current, to: range.target, rarity: weapon.rarity) else {
            return .unavailable
        }
        var totals: [String: Int] = [:]
        if weaponAscensionBreakpoints(rarity: weapon.rarity).contains(where: { range.crosses($0) }) {
            guard case .exact(let ascension) = weaponRequirements(
                stages: weapon.ascensionStages, levelRange: range, rarity: weapon.rarity
            ) else { return .unavailable }
            totals = ascension
        }
        add(BatchWeaponExperience.material, (experience + 9_999) / 10_000, to: &totals)
        add(moraName, experience / 10, to: &totals)
        return .exact(totals)
    }

    static func hasCompleteWeaponStages(_ stages: [WeaponAscensionStage]?, rarity: Int) -> Bool {
        let expected = weaponAscensionBreakpoints(rarity: rarity)
        guard let stages, stages.count == expected.count, Set(stages.map(\.breakpoint)) == Set(expected) else { return false }
        return hasBoundedWeaponCosts(stages) && stages.allSatisfy { !$0.costs.isEmpty }
    }

    static func hasBoundedWeaponCosts(_ stages: [WeaponAscensionStage]) -> Bool {
        // Ascension never needs anywhere near this many entries or units per stage.
        stages.count <= 6 && stages.allSatisfy { stage in
            stage.costs.count <= 16 && stage.costs.allSatisfy {
                !$0.materialName.isEmpty && (1...1_000_000).contains($0.count)
            }
        }
    }

    private static func weaponAscensionBreakpoints(rarity: Int) -> [Int] {
        (1...2).contains(rarity) ? [20, 40, 50, 60] : [20, 40, 50, 60, 70, 80]
    }

    private static func addCharacterLevelRequirements(
        to totals: inout [String: Int],
        materials: CharacterCultivationMaterials,
        range: CultivationLevelRange
    ) {
        let range = range.normalized
        for step in ascensionSteps where range.crosses(step.breakpoint) {
            add(materials.ascensionGemNames, at: 0, count: step.gemSliver, to: &totals)
            add(materials.ascensionGemNames, at: 1, count: step.gemFragment, to: &totals)
            add(materials.ascensionGemNames, at: 2, count: step.gemChunk, to: &totals)
            add(materials.ascensionGemNames, at: 3, count: step.gemGemstone, to: &totals)
            add(materials.bossMaterialName, step.bossMaterial, to: &totals)
            add(materials.localSpecialtyName, step.localSpecialty, to: &totals)
            add(materials.commonMaterialNames, at: 0, count: step.commonLow, to: &totals)
            add(materials.commonMaterialNames, at: 1, count: step.commonMid, to: &totals)
            add(materials.commonMaterialNames, at: 2, count: step.commonHigh, to: &totals)
            add(moraName, step.mora, to: &totals)
        }

        let experience = avatarExperience(from: range.current, to: range.target)
        add(heroExperienceName, Int(ceil(Double(experience) / 20_000.0)), to: &totals)
        add(moraName, experience / 5, to: &totals)
    }

    private static func addTalentRequirements(
        to totals: inout [String: Int],
        materials: CharacterCultivationMaterials,
        range: CultivationLevelRange
    ) {
        let range = range.normalized
        guard range.current < range.target else { return }

        for step in talentSteps where range.current < step.targetLevel && range.target >= step.targetLevel {
            add(materials.talentBookNames, at: 0, count: step.bookLow, to: &totals)
            add(materials.talentBookNames, at: 1, count: step.bookMid, to: &totals)
            add(materials.talentBookNames, at: 2, count: step.bookHigh, to: &totals)
            add(materials.commonMaterialNames, at: 0, count: step.commonLow, to: &totals)
            add(materials.commonMaterialNames, at: 1, count: step.commonMid, to: &totals)
            add(materials.commonMaterialNames, at: 2, count: step.commonHigh, to: &totals)
            add(materials.weeklyBossMaterialName, step.weeklyBoss, to: &totals)
            add(crownName, step.crown, to: &totals)
            add(moraName, step.mora, to: &totals)
        }
    }

    private static func avatarExperience(from currentLevel: Int, to targetLevel: Int) -> Int {
        let currentLevel = min(max(currentLevel, 1), 90)
        let targetLevel = min(max(targetLevel, currentLevel), 90)
        guard currentLevel < targetLevel else { return 0 }
        return avatarLevelExperience[currentLevel..<targetLevel].reduce(0, +)
    }

    private static func add(_ name: String, _ count: Int, to totals: inout [String: Int]) {
        guard !name.isEmpty, count > 0 else { return }
        totals[name, default: 0] += count
    }

    private static func add(_ names: [String], at index: Int, count: Int, to totals: inout [String: Int]) {
        guard names.indices.contains(index) else { return }
        add(names[index], count, to: &totals)
    }

    private static let ascensionSteps: [CharacterAscensionStep] = [
        .init(breakpoint: 20, gemSliver: 1, gemFragment: 0, gemChunk: 0, gemGemstone: 0, bossMaterial: 0, localSpecialty: 3, commonLow: 3, commonMid: 0, commonHigh: 0, mora: 20_000),
        .init(breakpoint: 40, gemSliver: 0, gemFragment: 3, gemChunk: 0, gemGemstone: 0, bossMaterial: 2, localSpecialty: 10, commonLow: 15, commonMid: 0, commonHigh: 0, mora: 40_000),
        .init(breakpoint: 50, gemSliver: 0, gemFragment: 6, gemChunk: 0, gemGemstone: 0, bossMaterial: 4, localSpecialty: 20, commonLow: 0, commonMid: 12, commonHigh: 0, mora: 60_000),
        .init(breakpoint: 60, gemSliver: 0, gemFragment: 0, gemChunk: 3, gemGemstone: 0, bossMaterial: 8, localSpecialty: 30, commonLow: 0, commonMid: 18, commonHigh: 0, mora: 80_000),
        .init(breakpoint: 70, gemSliver: 0, gemFragment: 0, gemChunk: 6, gemGemstone: 0, bossMaterial: 12, localSpecialty: 45, commonLow: 0, commonMid: 0, commonHigh: 12, mora: 100_000),
        .init(breakpoint: 80, gemSliver: 0, gemFragment: 0, gemChunk: 0, gemGemstone: 6, bossMaterial: 20, localSpecialty: 60, commonLow: 0, commonMid: 0, commonHigh: 24, mora: 120_000)
    ]

    private static let talentSteps: [TalentLevelStep] = [
        .init(targetLevel: 2, bookLow: 3, bookMid: 0, bookHigh: 0, commonLow: 6, commonMid: 0, commonHigh: 0, weeklyBoss: 0, crown: 0, mora: 12_500),
        .init(targetLevel: 3, bookLow: 0, bookMid: 2, bookHigh: 0, commonLow: 0, commonMid: 3, commonHigh: 0, weeklyBoss: 0, crown: 0, mora: 17_500),
        .init(targetLevel: 4, bookLow: 0, bookMid: 4, bookHigh: 0, commonLow: 0, commonMid: 4, commonHigh: 0, weeklyBoss: 0, crown: 0, mora: 25_000),
        .init(targetLevel: 5, bookLow: 0, bookMid: 6, bookHigh: 0, commonLow: 0, commonMid: 6, commonHigh: 0, weeklyBoss: 0, crown: 0, mora: 30_000),
        .init(targetLevel: 6, bookLow: 0, bookMid: 9, bookHigh: 0, commonLow: 0, commonMid: 9, commonHigh: 0, weeklyBoss: 0, crown: 0, mora: 37_500),
        .init(targetLevel: 7, bookLow: 0, bookMid: 0, bookHigh: 4, commonLow: 0, commonMid: 0, commonHigh: 4, weeklyBoss: 1, crown: 0, mora: 120_000),
        .init(targetLevel: 8, bookLow: 0, bookMid: 0, bookHigh: 6, commonLow: 0, commonMid: 0, commonHigh: 6, weeklyBoss: 1, crown: 0, mora: 260_000),
        .init(targetLevel: 9, bookLow: 0, bookMid: 0, bookHigh: 12, commonLow: 0, commonMid: 0, commonHigh: 9, weeklyBoss: 2, crown: 0, mora: 450_000),
        .init(targetLevel: 10, bookLow: 0, bookMid: 0, bookHigh: 16, commonLow: 0, commonMid: 0, commonHigh: 12, weeklyBoss: 2, crown: 1, mora: 700_000)
    ]

    private static let avatarLevelExperience: [Int] = [
        0,
        1_000, 1_325, 1_700, 2_150, 2_625, 3_150, 3_725, 4_350, 5_000, 5_700,
        6_450, 7_225, 8_050, 8_925, 9_825, 10_750, 11_725, 12_725, 13_775, 14_875,
        16_800, 18_000, 19_250, 20_550, 21_875, 23_250, 24_650, 26_100, 27_575, 29_100,
        30_650, 32_250, 33_875, 35_550, 37_250, 38_975, 40_750, 42_575, 44_425, 46_300,
        50_625, 52_700, 54_775, 56_900, 59_075, 61_275, 63_525, 65_800, 68_125, 70_475,
        76_500, 79_050, 81_650, 84_275, 86_950, 89_650, 92_400, 95_175, 98_000, 100_875,
        108_950, 112_050, 115_175, 118_325, 121_525, 124_775, 128_075, 131_400, 134_775, 138_175,
        148_700, 152_375, 156_075, 159_825, 163_600, 167_425, 171_300, 175_225, 179_175, 183_175,
        216_225, 243_025, 273_100, 306_800, 344_600, 386_950, 434_425, 487_625, 547_200, 0
    ]
}

enum CultivationStatistics {
    static func aggregate(plans: [CultivationPlan], targetKind: String? = nil) -> [CultivationMaterialStatistic] {
        var totals: [String: (required: Int, owned: Int)] = [:]
        for plan in plans where targetKind == nil || plan.targetKind == targetKind {
            for requirement in plan.requirements {
                var value = totals[requirement.materialName, default: (required: 0, owned: 0)]
                value.required += requirement.required
                value.owned += requirement.owned
                totals[requirement.materialName] = value
            }
        }

        return totals
            .map { name, value in
                CultivationMaterialStatistic(materialName: name, required: value.required, owned: value.owned)
            }
            .sorted { lhs, rhs in
                if lhs.remaining != rhs.remaining {
                    return lhs.remaining > rhs.remaining
                }
                return lhs.materialName.localizedStandardCompare(rhs.materialName) == .orderedAscending
            }
    }

    static func bossFightEstimates(
        plans: [CultivationPlan],
        characters: [GameCharacter],
        materialDropsPerFight: Int = 2
    ) -> [CultivationBossFightEstimate] {
        guard materialDropsPerFight > 0 else { return [] }

        let characterByName = Dictionary(characters.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var remainingByBossMaterial: [String: Int] = [:]

        for plan in plans where plan.targetKind == "角色" {
            guard let bossMaterialName = characterByName[plan.targetName]?.cultivation?.bossMaterialName,
                  !bossMaterialName.isEmpty,
                  let requirement = plan.requirements.first(where: { $0.materialName == bossMaterialName }) else {
                continue
            }
            remainingByBossMaterial[bossMaterialName, default: 0] += requirement.remaining
        }

        return remainingByBossMaterial
            .filter { $0.value > 0 }
            .map { bossMaterialName, remainingMaterialCount in
                CultivationBossFightEstimate(
                    bossMaterialName: bossMaterialName,
                    remainingMaterialCount: remainingMaterialCount,
                    estimatedFightCount: (remainingMaterialCount + materialDropsPerFight - 1) / materialDropsPerFight,
                    materialDropsPerFight: materialDropsPerFight
                )
            }
            .sorted { lhs, rhs in
                if lhs.estimatedFightCount != rhs.estimatedFightCount {
                    return lhs.estimatedFightCount > rhs.estimatedFightCount
                }
                return lhs.bossMaterialName.localizedStandardCompare(rhs.bossMaterialName) == .orderedAscending
            }
    }
}

private struct CharacterAscensionStep {
    var breakpoint: Int
    var gemSliver: Int
    var gemFragment: Int
    var gemChunk: Int
    var gemGemstone: Int
    var bossMaterial: Int
    var localSpecialty: Int
    var commonLow: Int
    var commonMid: Int
    var commonHigh: Int
    var mora: Int
}

private struct TalentLevelStep {
    var targetLevel: Int
    var bookLow: Int
    var bookMid: Int
    var bookHigh: Int
    var commonLow: Int
    var commonMid: Int
    var commonHigh: Int
    var weeklyBoss: Int
    var crown: Int
    var mora: Int
}
