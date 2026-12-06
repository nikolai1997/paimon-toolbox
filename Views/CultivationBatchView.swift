import SwiftUI

struct CultivationBatchView: View {
    let store: AppStore

    @State private var selection: UUID?
    @State private var editor: CultivationBatch?
    @State private var deleting: CultivationBatch?
    @State private var error: String?
    @State private var mode: Mode = .farming
    @State private var onlyMissing = false
    @State private var selectedMaterials: FarmingEntry?
    @State private var showSettings = false
    @State private var settings = BatchFarmingSettings()
    @AppStorage("planner.batch.farmingLayout") private var farmingLayout: FarmingLayout = .list

    private enum Mode: String, CaseIterable, Identifiable {
        case farming = "刷取安排", targets = "目标进度"
        var id: Self { self }
    }

    private enum FarmingLayout: String, CaseIterable, Identifiable {
        case list, tiles
        var id: Self { self }
        var title: String { self == .list ? "列表" : "方块" }
        var icon: String { self == .list ? "list.bullet" : "square.grid.2x2" }
    }

    struct FarmingSection: Identifiable {
        enum Kind: String {
            case today = "今日可刷"
            case closed = "今日不可刷"
            case anytime = "常驻可刷"
            case manual = "其他获取方式"
            case craftable = "已有低阶库存可合成"
            case completed = "已备齐"
        }

        var id: Kind { kind }
        var title: String { kind.rawValue }
        let kind: Kind
        let entries: [FarmingEntry]
    }

    struct FarmingEntry: Identifiable {
        struct ID: Hashable {
            let section: FarmingSection.Kind
            let source: String
        }

        let id: ID
        let name: String
        let material: MaterialItem?
        let subtitle: String?
        let detail: String
        let isPrioritized: Bool
        let materialNames: [String]
    }

    private var library: CultivationBatchLibrary { store.batchLibrary }
    private var batch: CultivationBatch? { library.batches.first { $0.id == selection } ?? library.batches.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
                .padding(14)
                .glassPanel(cornerRadius: 18)
                .padding(.horizontal, 24)
                .padding(.top, 12)
            if let message = library.loadError ?? error {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 24)
            }

            if let batch {
                let catalog = BatchCultivationCatalog(store.metadata)
                let requirements = catalog.requirements(for: batch)
                let pending = requirements.targets.count { $0.completion == nil }
                if pending > 0 {
                    Label("\(pending) 个目标资料不全，未计入材料和估算", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 24)
                }
                switch mode {
                case .farming:
                    if requirements.rows.isEmpty {
                        ContentUnavailableView("暂无可统计的材料", systemImage: "shippingbox")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        TimelineView(.everyMinute) { context in
                            farmingList(batch, requirements: requirements, catalog: catalog, now: context.date)
                        }
                    }
                case .targets: targetList(requirements.targets, priorityID: batch.priorityTarget?.id)
                }
            } else {
                ContentUnavailableView("暂无养成批次", systemImage: "checklist")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            store.loadCultivationBatches()
            if selection == nil { selection = library.batches.first?.id }
        }
        .sheet(item: $editor) { draft in
            CultivationBatchEditor(draft: draft, metadata: store.metadata, existingPlans: store.plans) { updated in
                try store.saveCultivationBatch(updated)
                selection = updated.id
                mode = .farming
                error = nil
            }
        }
        .sheet(item: $selectedMaterials) { entry in
            if let batch {
                materialDetails(entry, batch: batch)
            }
        }
        .confirmationDialog("删除「\(deleting?.name ?? "")」？",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let deleting {
                Button("删除批次", role: .destructive) { delete(deleting) }
            }
        } message: {
            Text("此批次的目标和库存会一并删除，单项计划不会受影响。")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    batchSelector
                    Spacer()
                    actions
                }
                VStack(alignment: .leading, spacing: 8) {
                    batchSelector
                    actions
                }
            }
            if batch != nil {
                Picker("视图", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 204)
            }
        }
    }

    @ViewBuilder
    private var batchSelector: some View {
        if library.batches.isEmpty {
            Text("批量养成").font(.headline)
        } else {
            Picker("批次", selection: Binding(get: { batch?.id }, set: { selection = $0 })) {
                ForEach(library.batches) { batch in
                    Text(batch.name).tag(Optional(batch.id))
                }
            }
            .frame(minWidth: 140, maxWidth: 280)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if let batch {
                Button { editor = batch } label: {
                    Label("编辑目标", systemImage: "pencil")
                }
                Menu {
                    Button(role: .destructive) { deleting = batch } label: {
                        Label("删除批次", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("批次操作")
                .accessibilityLabel("批次操作")
            }
            Button { editor = CultivationBatch() } label: {
                Label("新建计划", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(library.loadError != nil || store.metadata == nil)
        }
        .fixedSize()
    }

    private func materialDetails(_ entry: FarmingEntry, batch: CultivationBatch) -> some View {
        let catalog = BatchCultivationCatalog(store.metadata)
        let names = Set(entry.materialNames)
        let rows = catalog.requirements(for: batch).rows.filter { names.contains($0.name) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                farmingEntryTitle(entry, compact: false)
                Spacer()
                Button("完成") { selectedMaterials = nil }
                    .keyboardShortcut(.cancelAction)
            }
            List(rows) { row in
                materialRow(batch, row: row, item: catalog.materials[row.name])
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .padding(18)
        .frame(width: 590, height: 390)
    }

    private func materialRow(_ batch: CultivationBatch, row: BatchMaterial, item: MaterialItem?) -> some View {
        let usageHelp = row.usageHelp
        return HStack(alignment: .top, spacing: 10) {
            MetadataArtworkView(url: item?.artworkURL, title: row.name, size: 32, cornerRadius: 7,
                                fallbackURL: item?.alternateArtworkURL)
                .help(usageHelp)
                .accessibilityHidden(true)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(row.usages) { use in
                        Text("\(use.target) · \(use.required.formatted())")
                    }
                    if let source = acquisitionSource(item) {
                        Text(source)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name == BatchWeaponExperience.material ? "\(row.name)（等值）" : row.name)
                        .fontWeight(.medium)
                    Text(row.remaining > 0 ? "缺 \(row.remaining.formatted())" : "已备齐")
                        .font(.caption)
                        .foregroundStyle(row.remaining > 0 ? Color.secondary : Color.green)
                }
                .help(usageHelp)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                TextField("已有\(row.name)", value: Binding(
                    get: { library.batches.first(where: { $0.id == batch.id })?.inventory[row.name] ?? 0 },
                    set: { setOwned(batch.id, row.name, $0) }
                ), format: .number)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 94)
                .help("已有数量")
                Text("/ \(row.required.formatted())")
                    .foregroundStyle(.secondary)
                    .font(.caption.monospacedDigit())
                    .frame(width: 74, alignment: .leading)
                    .help("总需求：\(row.required.formatted())")
                Button { setOwned(batch.id, row.name, row.remaining == 0 ? 0 : row.required) } label: {
                    Image(systemName: row.remaining == 0 ? "checkmark.square.fill" : "square")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(row.remaining == 0 ? Color.accentColor : Color.secondary)
                        .frame(width: 28, height: 26)
                }
                .buttonStyle(.bordered)
                .help(row.remaining == 0 ? "取消完成并清零" : "标记已备齐")
                .accessibilityLabel(row.remaining == 0 ? "取消完成\(row.name)" : "备齐\(row.name)")
            }
        }
        .padding(.vertical, 3)
    }

    private func targetList(_ targets: [BatchTargetProgress], priorityID: UUID?) -> some View {
        List(targets) { item in
            HStack(spacing: 10) {
                MetadataArtworkView(url: item.target.iconURL, title: item.target.name, size: 36, cornerRadius: 7)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(item.target.name).font(.headline)
                        if item.id == priorityID {
                            Image(systemName: "star.fill").foregroundStyle(.secondary).help("优先目标")
                        }
                    }
                    Text(targetSubtitle(item.target)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let progress = item.completion {
                    ProgressView(value: progress).frame(width: 100)
                        .accessibilityLabel(item.target.name)
                    Text("\(progress >= 1 ? 100 : Int(progress * 100))%")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                } else {
                    Text("资料不全").foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .padding(.horizontal, 14)
    }

    private func targetSubtitle(_ target: BatchCultivationTarget) -> String {
        if target.kind == .weapon { return "武器 \(target.rangeLabel) · ×\(target.copies)" }
        return "角色 \(target.rangeLabel) · 天赋 \(target.normal.current)/\(target.skill.current)/\(target.burst.current) → \(target.normal.target)/\(target.skill.target)/\(target.burst.target)"
    }

    private func farmingList(_ batch: CultivationBatch, requirements: BatchRequirements,
                             catalog: BatchCultivationCatalog, now: Date) -> some View {
        let estimate = BatchFarmingEstimator.estimate(rows: requirements.rows, catalog: catalog, settings: batch.farming, now: now)
        let priority = catalog.farmingPriority(for: batch.priorityTarget?.id, requirements: requirements)
        let sections = Self.farmingSections(estimate, rows: requirements.rows, catalog: catalog,
                                            settings: batch.farming, now: now, priority: priority)
            .filter { !onlyMissing || $0.kind != .completed }
        let todayResin = BatchFarmingEstimator.todayResin(for: estimate.tasks, settings: batch.farming, now: now)
        let missingCount = requirements.rows.count { $0.remaining > 0 }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("刷取估算").font(.headline)
                Spacer()
                Button {
                    settings = batch.farming
                    showSettings = true
                } label: {
                    Label("估算设置", systemImage: "slider.horizontal.3")
                }
            }
            .padding(.horizontal, 24)
            // Keep native segmented controls outside List cells to avoid re-entrant AppKit accessibility layout.
            VStack(alignment: .leading, spacing: 8) {
                farmingSummary(estimate, batch: batch, todayResin: todayResin,
                               rows: requirements.rows, missingCount: missingCount)
            }
            .padding(.horizontal, 24)
            if sections.isEmpty {
                ContentUnavailableView("所有材料已备齐", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                farmingResults(sections)
            }
        }
        .sheet(isPresented: $showSettings) {
            farmingSettings(for: batch, tasks: estimate.tasks, now: now)
        }
    }

    @ViewBuilder
    private func farmingResults(_ sections: [FarmingSection]) -> some View {
        switch farmingLayout {
        case .list:
            List {
                ForEach(sections) { section in
                    Section(section.title) {
                        ForEach(section.entries) { entry in
                            Button { selectedMaterials = entry } label: { farmingRow(entry) }
                                .buttonStyle(.plain)
                                .accessibilityHint("查看材料与库存")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 14)
        case .tiles:
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8, alignment: .top)], spacing: 8) {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.entries) { entry in
                                Button { selectedMaterials = entry } label: { farmingTile(entry) }
                                    .buttonStyle(.plain)
                                    .accessibilityHint("查看材料与库存")
                            }
                        } header: {
                            Text(section.title).font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 6)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder
    private func farmingSummary(_ estimate: BatchFarmingEstimate, batch: CultivationBatch,
                                todayResin: ClosedRange<Int>, rows: [BatchMaterial], missingCount: Int) -> some View {
        metrics(estimate)
        if let last = estimate.lastTask {
            Label("按较慢估算，最后刷齐：\(last)", systemImage: "calendar")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        priorityPicker(for: batch)
        VStack(alignment: .leading, spacing: 3) {
            Label("今日可刷所需树脂：\(Self.rangeText(todayResin, unit: "点"))", systemImage: "drop")
                .font(.callout.weight(.semibold))
            Text("按材料缺口合计，含常驻来源；每个周本仅计今日可领取的一次。")
                .font(.caption).foregroundStyle(.secondary)
        }
        Divider()
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                materialSummary(rows: rows, missingCount: missingCount)
                Spacer(minLength: 12)
                farmingLayoutPicker
            }
            VStack(alignment: .leading, spacing: 8) {
                materialSummary(rows: rows, missingCount: missingCount)
                farmingLayoutPicker.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.top, 4)
    }

    private func materialSummary(rows: [BatchMaterial], missingCount: Int) -> some View {
        HStack(spacing: 12) {
            Button {
                let visible = onlyMissing ? rows.filter { $0.remaining > 0 } : rows
                selectedMaterials = .init(id: .init(section: .manual, source: "overview"), name: "材料总表",
                                          material: nil, subtitle: nil, detail: "", isPrioritized: false,
                                          materialNames: visible.map(\.name))
            } label: {
                Label("材料 \(rows.count) 种 · 未完成 \(missingCount) 种", systemImage: "list.bullet.rectangle")
            }
            .help("打开材料总表")
            .disabled(onlyMissing && missingCount == 0)
            Toggle("仅显示未完成", isOn: $onlyMissing).toggleStyle(.checkbox)
        }
    }

    private var farmingLayoutPicker: some View {
        HStack(alignment: .center, spacing: 6) {
            Text("视图：").foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Picker("视图", selection: $farmingLayout) {
                ForEach(FarmingLayout.allCases) { layout in
                    Label(layout.title, systemImage: layout.icon).tag(layout)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 150)
        }
        .fixedSize()
    }

    static func farmingSections(_ estimate: BatchFarmingEstimate, rows: [BatchMaterial], catalog: BatchCultivationCatalog,
                                 settings: BatchFarmingSettings, now: Date,
                                 priority: BatchFarmingPriority) -> [FarmingSection] {
        var groups: [FarmingSection.Kind: [FarmingEntry]] = [:]
        for task in priority.orderedTasks(estimate.tasks) {
            let kind: FarmingSection.Kind
            let status: String?
            switch BatchFarmingEstimator.availability(of: task.source, settings: settings, now: now) {
            case .today:
                kind = .today
                status = task.source.kind == .weekly ? "今日可领 1 次" : nil
            case .domainClosed(let days):
                kind = .closed
                status = "\(days) 天后开放"
            case .weeklyClaimed:
                kind = .closed
                status = "本周已领取"
            case .anytime:
                kind = .anytime
                status = nil
            }
            let resin = task.resin.map { rangeText($0, unit: "树脂") } ?? "单次 30–60 树脂"
            let detail = "\(rangeText(task.runs, unit: "次")) · \(resin)"
            groups[kind, default: []].append(farmingEntry(task, in: kind, status: status, detail: detail,
                                                          catalog: catalog, priority: priority))
        }
        let gems = estimate.manual.filter { catalog.gemNames.contains($0.name) }
        if let gem = gems.first {
            groups[.manual] = [
                FarmingEntry(id: .init(section: .manual, source: "elemental-gems"), name: "元素突破宝石",
                             material: catalog.materials[gem.name], subtitle: "随头领掉落或转换 · 不单计树脂",
                             detail: "缺 \(gems.count) 种", isPrioritized: gems.contains { priority.materialNames.contains($0.name) },
                             materialNames: gems.map(\.name))
            ]
        }
        for (kind, materials) in [
            (FarmingSection.Kind.manual, estimate.manual.filter { !catalog.gemNames.contains($0.name) }),
            (.craftable, estimate.craftable)
        ] {
            for row in priority.orderedCraftable(materials) {
                let material = catalog.materials[row.name]
                let detail = row.remaining > 0 ? "缺 \(row.remaining.formatted())" : "已备齐"
                groups[kind, default: []].append(
                    .init(id: .init(section: kind, source: row.id), name: row.name, material: material,
                          subtitle: kind == .manual ? material?.category : nil,
                          detail: detail, isPrioritized: priority.materialNames.contains(row.name), materialNames: [row.name])
                )
            }
        }
        let completed = rows.filter { $0.remaining == 0 }
        if let row = completed.first {
            groups[.completed] = [
                .init(id: .init(section: .completed, source: "all"), name: "已备齐材料",
                      material: catalog.materials[row.name], subtitle: nil, detail: "\(completed.count) 种",
                      isPrioritized: false, materialNames: completed.map(\.name))
            ]
        }
        return [FarmingSection.Kind.today, .closed, .anytime, .craftable, .manual, .completed].compactMap { kind in
            guard let entries = groups[kind], !entries.isEmpty else { return nil }
            let ordered = entries.filter(\.isPrioritized) + entries.filter { !$0.isPrioritized }
            return FarmingSection(kind: kind, entries: ordered)
        }
    }

    private func metrics(_ estimate: BatchFarmingEstimate) -> some View {
        HStack(spacing: 0) {
            metric("预计刷取天数", value: estimate.days.map { Self.rangeText($0, unit: "天") } ?? "超出估算范围")
            Divider().frame(height: 36).accessibilityHidden(true)
            metric("预计消耗树脂", value: estimate.resin.map { Self.rangeText($0, unit: "点") } ?? "未估算")
            Divider().frame(height: 36).accessibilityHidden(true)
            metric("实际刷取用时", value: Self.rangeText(estimate.minutes, unit: "分钟"))
        }
        .padding(.vertical, 6)
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func priorityPicker(for batch: CultivationBatch) -> some View {
        let targets = Array(batch.targets.enumerated())
        let counts = Dictionary(grouping: batch.targets, by: \.name).mapValues(\.count)
        return HStack(spacing: 8) {
            Picker("优先养成", selection: Binding<UUID?>(
                get: { batch.priorityTarget?.id },
                set: { id in
                    guard var updated = library.batches.first(where: { $0.id == batch.id }),
                          id == nil || updated.targets.contains(where: { $0.id == id }) else { return }
                    updated.priorityTargetID = id
                    _ = save(updated)
                }
            )) {
                Text("不设优先").tag(nil as UUID?)
                ForEach(targets, id: \.element.id) { index, target in
                    let name = counts[target.name, default: 0] > 1
                        ? "\(target.name) · \(target.rangeLabel)（目标 \(index + 1)）"
                        : target.name
                    Text(name).tag(Optional(target.id))
                }
            }
            .pickerStyle(.menu)
            .help("标记该目标需要的刷取来源并置前，不改变整批估算")
            if let target = batch.priorityTarget {
                MetadataArtworkView(url: target.iconURL, title: target.name, size: 26, cornerRadius: 6)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 26, alignment: .leading)
    }

    private func farmingRow(_ entry: FarmingEntry) -> some View {
        HStack(spacing: 8) {
            farmingEntryTitle(entry, compact: false)
            if entry.isPrioritized { priorityBadge }
            Spacer(minLength: 8)
            farmingEntryDetail(entry)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private func farmingTile(_ entry: FarmingEntry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return VStack(alignment: .leading, spacing: 4) {
            farmingEntryTitle(entry, compact: true)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                farmingEntryDetail(entry)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            if entry.isPrioritized { priorityBadge }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(Color.primary.opacity(0.045), in: shape)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.10)) }
        .accessibilityElement(children: .combine)
    }

    private var priorityBadge: some View {
        Label("优先", systemImage: "star.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.orange.opacity(0.22), in: RoundedRectangle(cornerRadius: 4))
            .fixedSize()
    }

    private static func farmingEntry(_ task: BatchFarmingTask, in section: FarmingSection.Kind,
                                     status: String?, detail: String, catalog: BatchCultivationCatalog,
                                     priority: BatchFarmingPriority) -> FarmingEntry {
        let subtitle = [task.source.kind.rawValue, task.source.location, status].compactMap { $0 }.joined(separator: " · ")
        return .init(id: .init(section: section, source: task.id), name: task.source.name,
                     material: catalog.materials[task.source.material],
                     subtitle: subtitle, detail: detail, isPrioritized: priority.sourceIDs.contains(task.id),
                     materialNames: task.materials.map(\.name))
    }

    private func farmingEntryTitle(_ entry: FarmingEntry, compact: Bool) -> some View {
        HStack(spacing: 8) {
            MetadataArtworkView(url: entry.material?.artworkURL, title: entry.name, size: 30, cornerRadius: 7,
                                lightweight: compact, fallbackURL: entry.material?.alternateArtworkURL)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .lineLimit(compact ? 2 : 1)
                    .help(entry.name)
                if let subtitle = entry.subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        .help(subtitle)
                }
            }
        }
    }

    private func farmingEntryDetail(_ entry: FarmingEntry) -> some View {
        Text(entry.detail).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
    }

    private func farmingSettings(for batch: CultivationBatch, tasks: [BatchFarmingTask], now: Date) -> some View {
        let week = BatchFarmingEstimator.weekStart(at: now)
        return VStack(alignment: .leading, spacing: 14) {
            Text("估算设置").font(.title2.bold())
            Form {
                settingNumber("每天分给此批次的树脂", $settings.dailyResin, allowed: 20...180)
                settingNumber("当前可用树脂", $settings.startingResin, allowed: 0...200)
                settingNumber("平均每场用时（分钟）", $settings.minutesPerRun, allowed: 1...60)
                Picker("普通头领每场掉落", selection: $settings.bossDropsMin) {
                    Text("1–2 个").tag(1)
                    Text("2–3 个").tag(2)
                    Text("3–4 个").tag(3)
                }
                Toggle("全部素材秘境限时开放", isOn: $settings.allDomainsOpen)
                ForEach(tasks.filter { $0.source.kind == .weekly }) { task in
                    Toggle("本周已领取：\(task.source.name)", isOn: Binding(
                        get: { settings.weeklyClaimWeek == week && settings.weeklyClaimed.contains(task.id) },
                        set: { claimed in
                            if settings.weeklyClaimWeek != week {
                                settings.weeklyClaimed.removeAll()
                                settings.weeklyClaimWeek = week
                            }
                            if claimed { settings.weeklyClaimed.insert(task.id) } else { settings.weeklyClaimed.remove(task.id) }
                        }
                    ))
                }
            }
            HStack {
                Spacer()
                Button("取消") { showSettings = false }.keyboardShortcut(.cancelAction)
                Button("应用") {
                    guard var updated = library.batches.first(where: { $0.id == batch.id }) else { return }
                    settings.bossDropsMax = settings.bossDropsMin + 1
                    updated.farming = settings
                    if save(updated) { showSettings = false }
                }
                .buttonStyle(.borderedProminent)
            }
            if let error { Text(error).foregroundStyle(.orange) }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func settingNumber(_ label: String, _ binding: Binding<Int>, allowed: ClosedRange<Int>) -> some View {
        LabeledContent(label) {
            TextField(label, value: Binding(get: { binding.wrappedValue }, set: {
                binding.wrappedValue = min(allowed.upperBound, max(allowed.lowerBound, $0))
            }), format: .number)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
        }
    }

    private func acquisitionSource(_ item: MaterialItem?) -> String? {
        let lines = item?.source.split(separator: "\n").filter { !$0.contains("占位") }
        return lines?.isEmpty == false ? lines?.prefix(2).joined(separator: " · ") : nil
    }

    private static func rangeText(_ range: ClosedRange<Int>, unit: String) -> String {
        let lower = range.lowerBound.formatted()
        return range.lowerBound == range.upperBound ? "\(lower) \(unit)" : "\(lower)–\(range.upperBound.formatted()) \(unit)"
    }

    private func setOwned(_ id: UUID, _ material: String, _ quantity: Int) {
        guard var updated = library.batches.first(where: { $0.id == id }) else { return }
        updated.setOwned(quantity, for: material)
        _ = save(updated)
    }

    private func save(_ batch: CultivationBatch) -> Bool {
        do {
            try store.saveCultivationBatch(batch)
            error = nil
            return true
        } catch {
            self.error = "批次保存失败：\(error.localizedDescription)"
            return false
        }
    }

    private func delete(_ batch: CultivationBatch) {
        do {
            try store.deleteCultivationBatch(batch.id)
            selection = library.batches.first?.id
            error = nil
        } catch {
            self.error = "批次删除失败：\(error.localizedDescription)"
        }
        deleting = nil
    }
}
