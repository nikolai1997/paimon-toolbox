import Foundation

struct BatchMaterial: Identifiable {
    struct Usage: Identifiable {
        var id: UUID
        var target: String
        var required: Int
    }

    var id: String { name }
    var name: String
    var owned: Int
    var usages: [Usage] = []
    var required: Int { usages.reduce(0) { $0 + $1.required } }
    var remaining: Int { max(0, required - owned) }

    var usageHelp: String {
        usages.map { "\($0.target)：\($0.required.formatted())" }.joined(separator: "\n")
    }
}

struct BatchTargetProgress: Identifiable {
    var id: UUID { target.id }
    var target: BatchCultivationTarget
    var completion: Double?
}

struct BatchRequirements {
    var rows: [BatchMaterial]
    var targets: [BatchTargetProgress]

    func materials(for targetID: UUID) -> [BatchMaterial] {
        rows.compactMap { row in
            guard let usage = row.usages.first(where: { $0.id == targetID }) else { return nil }
            let alreadyAllocated = row.usages.prefix(while: { $0.id != targetID }).reduce(0) { $0 + $1.required }
            return BatchMaterial(name: row.name, owned: max(0, row.owned - alreadyAllocated), usages: [usage])
        }
    }
}

struct BatchCultivationCatalog {
    let characters: [Int: GameCharacter]
    let weapons: [Int: Weapon]
    let materials: [String: MaterialItem]
    let gemNames: Set<String>
    private let materialsByID: [Int: MaterialItem]
    private let bossMaterials: Set<String>
    private let weeklyMaterials: Set<String>

    init(_ metadata: MetadataBundle?) {
        characters = Dictionary((metadata?.characters ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        weapons = Dictionary((metadata?.weapons ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        materials = Dictionary((metadata?.materials ?? []).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        materialsByID = Dictionary((metadata?.materials ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        gemNames = Set(characters.values.flatMap { $0.cultivation?.ascensionGemNames ?? [] })
        bossMaterials = Set(characters.values.compactMap { $0.cultivation?.bossMaterialName })
        weeklyMaterials = Set(characters.values.compactMap { $0.cultivation?.weeklyBossMaterialName })
    }

    func requirements(for batch: CultivationBatch) -> BatchRequirements {
        var rows: [String: BatchMaterial] = [:]
        var unallocated = batch.inventory
        let progress = batch.targets.map { target -> BatchTargetProgress in
            guard let totals = costs(for: target), !totals.isEmpty else {
                return .init(target: target, completion: nil)
            }
            var ratios = 0.0
            for (name, count) in totals {
                let owned = max(0, batch.inventory[name, default: 0])
                let allocated = min(count, max(0, unallocated[name, default: 0]))
                unallocated[name, default: 0] -= allocated
                ratios += Double(allocated) / Double(count)
                rows[name, default: BatchMaterial(name: name, owned: owned)].usages.append(
                    .init(id: target.id, target: target.name, required: count)
                )
            }
            return .init(target: target, completion: ratios / Double(totals.count))
        }
        let sorted = rows.values.sorted {
            if ($0.name == CultivationCalculator.moraName) != ($1.name == CultivationCalculator.moraName) {
                return $0.name == CultivationCalculator.moraName
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return .init(rows: sorted, targets: progress)
    }

    func costs(for target: BatchCultivationTarget) -> [String: Int]? {
        guard target.isValid else { return nil }
        switch target.kind {
        case .character:
            guard let data = characters[target.targetID]?.cultivation, data.hasExactMaterialTiers else { return nil }
            return CultivationCalculator.characterRequirements(
                materials: data, levelRange: target.levelRange,
                normalAttackRange: target.normal.range, elementalSkillRange: target.skill.range,
                elementalBurstRange: target.burst.range
            )
        case .weapon:
            guard let weapon = weapons[target.targetID],
                  case .exact(let costs) = CultivationCalculator.weaponUpgradeRequirements(for: weapon, levelRange: target.levelRange)
            else { return nil }
            var multiplied: [String: Int] = [:]
            for (name, count) in costs {
                let (total, overflow) = count.multipliedReportingOverflow(by: target.copies)
                guard !overflow else { return nil }
                multiplied[name] = total
            }
            return multiplied
        }
    }

    func farmingPriority(for targetID: UUID?, requirements: BatchRequirements) -> BatchFarmingPriority {
        guard let targetID else { return .init() }
        let names = requirements.materials(for: targetID).filter { $0.remaining > 0 }.map(\.name)
        return .init(sourceIDs: Set(names.compactMap { source(for: $0)?.id }), materialNames: Set(names))
    }

    fileprivate func source(for name: String) -> BatchFarmingSource? {
        if name == CultivationCalculator.moraName {
            return .init(id: "mora", name: "藏金之花", material: name, kind: .mora)
        }
        if name == CultivationCalculator.heroExperienceName {
            return .init(id: "experience", name: "启示之花", material: name, kind: .experience)
        }
        let item = materials[name]
        if weeklyMaterials.contains(name) {
            guard let boss = Self.bossName(item?.source, weekly: true) else { return nil }
            return .init(id: "weekly:\(boss)", name: boss, material: name, kind: .weekly)
        }
        if bossMaterials.contains(name), name != "星与火的基石" {
            return .init(id: "boss:\(name)", name: Self.bossName(item?.source, weekly: false) ?? name, material: name, kind: .boss)
        }
        guard let id = item?.id else { return nil }
        // Each region has three material series, each with three (talent) or four (weapon) tiers.
        let talent = (104301...104373).contains(id) && id != 104319
        let weapon = (114001...114096).contains(id)
        guard talent || weapon else { return nil }
        let first = talent ? (id < 104319 ? 104301 : 104320) : 114001
        let width = talent ? 3 : 4
        let tier = (id - first) % width
        let series = ((id - first) / width) % 3
        let region = (id - first) / width / 3 + (talent && id > 104319 ? 2 : 0)
        let domains = talent
            ? ["忘却之峡", "太山府", "堇色之庭", "昏识塔", "苍白的遗荣", "蕴火的幽墟", "无光的深都", "荒坠的圣迹"]
            : ["塞西莉亚苗圃", "震雷连山密宫", "砂流之庭", "有顶塔", "深潮的余响", "深古瞭望所", "失落的月庭", "妄念的创痕"]
        let base = materialsByID[id - tier]?.name ?? name
        return .init(id: "domain:\(id - tier)", name: base, material: base,
                     kind: talent ? .talent : .weapon, location: domains[region],
                     weekdays: [1, series + 2, series + 5], tier: tier)
    }

    private static func bossName(_ source: String?, weekly: Bool) -> String? {
        let pattern = weekly ? #"^\d+级以上(.+?)挑战奖励"# : #"^\d+级以上(.+?)掉落"#
        guard let match = source?.split(separator: "\n").first?.range(of: pattern, options: .regularExpression),
              let line = source?.split(separator: "\n").first else { return nil }
        return String(line[match]).replacingOccurrences(of: #"^\d+级以上|挑战奖励$|掉落$"#, with: "", options: .regularExpression)
    }
}

struct BatchFarmingSource: Identifiable {
    enum Kind: String {
        case weekly = "周本", boss = "普通头领", talent = "天赋秘境", weapon = "武器秘境", mora = "摩拉地脉", experience = "经验地脉"
    }

    var id: String
    var name: String
    var material: String
    var kind: Kind
    var location: String?
    var weekdays: Set<Int> = []
    var tier = 0

    var resinPerRun: Int? { kind == .weekly ? nil : (kind == .boss ? 40 : 20) }
}

struct BatchFarmingTask: Identifiable {
    var id: String { source.id }
    var source: BatchFarmingSource
    var runs: ClosedRange<Int>
    var materials: [BatchMaterial] = []
    var resin: ClosedRange<Int>? {
        source.resinPerRun.map { cost in (runs.lowerBound * cost)...(runs.upperBound * cost) }
    }
}

struct BatchFarmingPriority {
    var sourceIDs: Set<String> = []
    var materialNames: Set<String> = []

    func orderedTasks(_ tasks: [BatchFarmingTask]) -> [BatchFarmingTask] {
        guard !sourceIDs.isEmpty else { return tasks }
        return tasks.filter { sourceIDs.contains($0.id) } + tasks.filter { !sourceIDs.contains($0.id) }
    }

    func orderedCraftable(_ rows: [BatchMaterial]) -> [BatchMaterial] {
        guard !materialNames.isEmpty else { return rows }
        return rows.filter { materialNames.contains($0.name) } + rows.filter { !materialNames.contains($0.name) }
    }
}

struct BatchFarmingEstimate {
    var tasks: [BatchFarmingTask]
    var manual: [BatchMaterial]
    var craftable: [BatchMaterial]
    var days: ClosedRange<Int>?
    var resin: ClosedRange<Int>?
    var minutes: ClosedRange<Int>
    var today: [String: Int]
    var lastTask: String?
}

enum BatchFarmingEstimator {
    // Use the CN server's game day, which starts at 04:00 Beijing time.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        calendar.firstWeekday = 2
        return calendar
    }

    static func weekStart(at now: Date) -> Date? {
        calendar.dateInterval(of: .weekOfYear, for: now.addingTimeInterval(-4 * 3600))?.start
    }

    static func estimate(rows: [BatchMaterial], catalog: BatchCultivationCatalog,
                         settings: BatchFarmingSettings, now: Date = .now) -> BatchFarmingEstimate {
        var groups: [String: [(BatchFarmingSource, BatchMaterial)]] = [:]
        var manual: [BatchMaterial] = []
        var craftable: [BatchMaterial] = []
        for row in rows {
            if let source = catalog.source(for: row.name) {
                groups[source.id, default: []].append((source, row))
            } else if row.remaining > 0 {
                manual.append(row)
            }
        }
        let tasks = groups.values.compactMap { group -> BatchFarmingTask? in
            guard let source = group.first?.0 else { return nil }
            let total = group.reduce(0) { $0 + $1.1.remaining }
            guard total > 0 else { return nil }
            let runs: ClosedRange<Int>
            switch source.kind {
            case .mora: runs = ceilDiv(total, 60_000)...ceilDiv(total, 60_000)
            case .experience:
                // Highest-level blossoming rewards include both 20k and 5k EXP books.
                runs = ceilDiv(total * 20_000, 135_000)...ceilDiv(total * 20_000, 110_000)
            case .boss:
                let minimum = max(1, min(settings.bossDropsMin, settings.bossDropsMax))
                let maximum = max(minimum, settings.bossDropsMax)
                runs = ceilDiv(total, maximum)...ceilDiv(total, minimum)
            case .weekly:
                let largest = group.map { $0.1.remaining }.max() ?? 0
                runs = ceilDiv(total, 3)...max(ceilDiv(total, 2), ceilDiv(largest * 4, 3))
            case .talent, .weapon:
                // After reserving items of each tier, use lower-tier surpluses for upward crafting.
                var missing = 0
                var surplus = 0
                var weight = 1
                let tiers = Dictionary(group.map { ($0.0.tier, $0.1) }, uniquingKeysWith: { first, _ in first })
                for tier in 0..<(source.kind == .talent ? 3 : 4) {
                    let item = tiers[tier]
                    let delta = (item?.required ?? 0) - (item?.owned ?? 0)
                    let covered = min(max(0, delta), surplus)
                    missing += (max(0, delta) - covered) * weight
                    let unused = surplus - covered
                    let stored = max(0, -delta)
                    // Divide before adding: inventory and crafted surplus may not fit together in Int.
                    surplus = unused / 3 + stored / 3 + (unused % 3 + stored % 3) / 3
                    weight *= 3
                }
                guard missing > 0 else {
                    craftable.append(contentsOf: group.map(\.1).filter { $0.remaining > 0 })
                    return nil
                }
                let yields = source.kind == .talent ? (8, 13) : (12, 26)
                runs = ceilDiv(missing, yields.1)...ceilDiv(missing, yields.0)
            }
            return .init(source: source, runs: runs, materials: group.map(\.1).filter { $0.remaining > 0 })
        }.sorted {
            if ($0.source.kind == .weekly) != ($1.source.kind == .weekly) { return $0.source.kind == .weekly }
            let first = $0.source.weekdays.isEmpty ? 8 : $0.source.weekdays.count
            let second = $1.source.weekdays.isEmpty ? 8 : $1.source.weekdays.count
            if first != second { return first < second }
            return $0.id < $1.id
        }

        let early = schedule(tasks, settings: settings, now: now, upper: false)
        let late = schedule(tasks, settings: settings, now: now, upper: true)
        let minutesPerRun = max(1, settings.minutesPerRun)
        let lowerMinutes = tasks.reduce(0) { $0 + $1.runs.lowerBound } * minutesPerRun
        let upperMinutes = tasks.reduce(0) { $0 + $1.runs.upperBound } * minutesPerRun
        return .init(tasks: tasks, manual: manual, craftable: craftable.sorted {
                        $0.name.localizedStandardCompare($1.name) == .orderedAscending
                     },
                     days: early.days.flatMap { first in late.days.map { min(first, $0)...max(first, $0) } },
                     resin: early.days == nil || late.days == nil ? nil : min(early.resin, late.resin)...max(early.resin, late.resin),
                     minutes: lowerMinutes...upperMinutes, today: late.today, lastTask: late.last)
    }

    static func nextDomainDay(_ source: BatchFarmingSource, settings: BatchFarmingSettings,
                              now: Date = .now) -> Int? {
        guard !source.weekdays.isEmpty else { return nil }
        if settings.allDomainsOpen { return 0 }
        let weekday = calendar.component(.weekday, from: now.addingTimeInterval(-4 * 3600))
        return (0...6).first { source.weekdays.contains((weekday - 1 + $0) % 7 + 1) }
    }

    enum Availability: Equatable {
        case today, domainClosed(days: Int), weeklyClaimed, anytime
    }

    static func availability(of source: BatchFarmingSource, settings: BatchFarmingSettings, now: Date) -> Availability {
        if source.kind == .weekly {
            return currentWeeklyClaims(settings: settings, now: now).contains(source.id) ? .weeklyClaimed : .today
        }
        guard let opensIn = nextDomainDay(source, settings: settings, now: now) else { return .anytime }
        return opensIn == 0 ? .today : .domainClosed(days: opensIn)
    }

    static func todayResin(for tasks: [BatchFarmingTask], settings: BatchFarmingSettings, now: Date) -> ClosedRange<Int> {
        var minimum = 0
        var maximum = 0
        var weekly = 0
        for task in tasks {
            let availability = availability(of: task.source, settings: settings, now: now)
            guard availability == .today || availability == .anytime else { continue }
            if let resin = task.resin {
                minimum += resin.lowerBound
                maximum += resin.upperBound
            } else {
                // Each weekly boss can be claimed only once today, even if more runs are needed.
                weekly += 1
            }
        }
        let discounted = min(weekly, max(0, 3 - currentWeeklyClaims(settings: settings, now: now).count))
        let weeklyResin = discounted * 30 + (weekly - discounted) * 60
        return (minimum + weeklyResin)...(maximum + weeklyResin)
    }

    private static func currentWeeklyClaims(settings: BatchFarmingSettings, now: Date) -> Set<String> {
        settings.weeklyClaimWeek == weekStart(at: now) ? settings.weeklyClaimed : []
    }

    private static func schedule(_ tasks: [BatchFarmingTask], settings: BatchFarmingSettings,
                                 now: Date, upper: Bool) -> (days: Int?, resin: Int, today: [String: Int], last: String?) {
        guard !tasks.isEmpty else { return (0, 0, [:], nil) }
        var remaining = tasks.map { upper ? $0.runs.upperBound : $0.runs.lowerBound }
        var finished = 0
        var bank = min(200, max(0, settings.startingResin))
        var spent = 0
        var last: String?
        var today: [String: Int] = [:]
        let weekday = calendar.component(.weekday, from: now.addingTimeInterval(-4 * 3600))
        var claimed = currentWeeklyClaims(settings: settings, now: now)
        var weeklyRewards = claimed.count
        for offset in 0..<7300 {
            let day = (weekday - 1 + offset) % 7 + 1
            if day == 2 && offset > 0 {
                claimed.removeAll()
                weeklyRewards = 0
            }
            bank += min(180, max(20, settings.dailyResin))
            for index in tasks.indices where remaining[index] > 0 {
                let source = tasks[index].source
                if !settings.allDomainsOpen && !source.weekdays.isEmpty && !source.weekdays.contains(day) { continue }
                let weekly = source.kind == .weekly
                if weekly && claimed.contains(source.id) { continue }
                let cost = source.resinPerRun ?? (weeklyRewards < 3 ? 30 : 60)
                let count = min(remaining[index], bank / cost, weekly ? 1 : .max)
                guard count > 0 else { continue }
                bank -= count * cost
                spent += count * cost
                remaining[index] -= count
                if offset == 0 { today[source.id] = count }
                if weekly {
                    claimed.insert(source.id)
                    weeklyRewards += 1
                }
                if remaining[index] == 0 {
                    finished += 1
                    last = source.name
                    if finished == tasks.count { return (offset + 1, spent, today, last) }
                }
            }
            bank = min(bank, 200)
        }
        return (nil, spent, today, last)
    }

    private static func ceilDiv(_ value: Int, _ by: Int) -> Int { (value + by - 1) / by }
}
