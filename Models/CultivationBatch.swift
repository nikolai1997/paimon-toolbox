import Foundation
import Observation

struct CultivationBatch: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var targets: [BatchCultivationTarget] = []
    var inventory: [String: Int] = [:]
    var farming = BatchFarmingSettings()
    var priorityTargetID: UUID?

    var priorityTarget: BatchCultivationTarget? {
        targets.first { $0.id == priorityTargetID }
    }

    mutating func setOwned(_ value: Int, for material: String) {
        inventory[material] = value > 0 ? value : nil
    }
}

struct BatchCultivationTarget: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case character, weapon
        var id: Self { self }
        var title: String { self == .character ? "角色" : "武器" }
    }

    static let breakpoints: Set<Int> = [20, 40, 50, 60, 70, 80]
    var id = UUID()
    var kind: Kind
    var targetID: Int
    var name: String
    var iconURL: URL?
    var currentLevel = 1
    var targetLevel = 90
    var currentAscended = false
    var targetAscended = false
    var normal = BatchTalentRange()
    var skill = BatchTalentRange()
    var burst = BatchTalentRange()
    var copies = 1

    var levelRange: CultivationLevelRange {
        CultivationLevelRange(
            current: currentLevel, target: targetLevel,
            currentAscended: currentAscended && Self.breakpoints.contains(currentLevel),
            targetAscended: targetAscended && Self.breakpoints.contains(targetLevel)
        )
    }

    var hasLevelChange: Bool {
        targetLevel > currentLevel || Self.breakpoints.contains(currentLevel)
            && currentLevel == targetLevel && !currentAscended && targetAscended
    }

    var isValid: Bool {
        (1...90).contains(currentLevel) && (currentLevel...90).contains(targetLevel)
            && (kind == .character ? normal.isValid && skill.isValid && burst.isValid : (1...999).contains(copies))
            && (hasLevelChange || kind == .character && [normal, skill, burst].contains { $0.target > $0.current })
    }

    var rangeLabel: String {
        let range = levelRange
        return "\(currentLevel)\(range.currentAscended ? "+" : "") → \(targetLevel)\(range.targetAscended ? "+" : "")"
    }
}

struct BatchTalentRange: Codable, Equatable {
    var current = 1
    var target = 1

    var isValid: Bool {
        (1...10).contains(current) && (current...10).contains(target)
    }

    var range: CultivationLevelRange {
        .init(current: current, target: target)
    }
}

struct BatchFarmingSettings: Codable, Equatable {
    var dailyResin = 160
    var startingResin = 0
    var bossDropsMin = 2
    var bossDropsMax = 3
    var minutesPerRun = 3
    var allDomainsOpen = false
    var weeklyClaimWeek: Date?
    var weeklyClaimed: Set<String> = []
}

@MainActor
@Observable
final class CultivationBatchLibrary {
    private(set) var batches: [CultivationBatch] = []
    private(set) var loadError: String?
    private let location: URL?
    private var loaded = false

    init(location: URL? = nil) {
        self.location = location
    }

    func load() {
        guard !loaded else { return }
        do {
            let url = try fileURL()
            if FileManager.default.fileExists(atPath: url.path) {
                batches = try JSONDecoder().decode([CultivationBatch].self, from: Data(contentsOf: url))
            }
            loaded = true
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    func save(_ batch: CultivationBatch) throws {
        var next = batches
        if let index = next.firstIndex(where: { $0.id == batch.id }) {
            next[index] = batch
        } else {
            next.insert(batch, at: 0)
        }
        try write(next)
    }

    func delete(_ id: CultivationBatch.ID) throws {
        try write(batches.filter { $0.id != id })
    }

    private func fileURL() throws -> URL {
        try location ?? AppPaths.appSupportDirectory.appending(path: "cultivation-batches.json")
    }

    private func write(_ next: [CultivationBatch]) throws {
        guard loaded else { throw CocoaError(.fileWriteUnknown) }
        let url = try fileURL()
        let data = try JSONEncoder().encode(next)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        batches = next
    }
}
