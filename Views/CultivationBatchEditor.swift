import SwiftUI

struct CultivationBatchEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: CultivationBatch
    let metadata: MetadataBundle?
    let existingPlans: [CultivationPlan]
    let save: (CultivationBatch) throws -> Void

    @State private var kind: BatchCultivationTarget.Kind = .character
    @State private var query = ""
    @State private var saveError: String?
    @State private var editorScrollID: UUID?
    @FocusState private var searchFocused: Bool

    private var invalidCount: Int { draft.targets.count { !$0.isValid || $0.targetLevel > maximumLevel($0) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("养成批次").font(.title2.bold())
                    TextField("批次名称", text: $draft.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 260)
                }
                Spacer()
                if !existingPlans.isEmpty {
                    Menu {
                        ForEach(existingPlans) { plan in
                            Button("\(plan.targetName) · \(plan.currentLevel) → \(plan.targetLevel)") { importPlan(plan) }
                        }
                    } label: {
                        Label("导入单项目标", systemImage: "tray.and.arrow.down")
                    }
                    .fixedSize()
                }
            }
            .padding(16)
            Divider()
            HStack(spacing: 0) {
                targetPicker.frame(width: 238)
                Divider()
                selectedTargets
            }
            Divider()
            footer.padding(16)
        }
        .frame(minWidth: 760, idealWidth: 920, minHeight: 520, idealHeight: 650)
    }

    private var targetPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择目标").font(.headline)
            Picker("类型", selection: $kind) {
                ForEach(BatchCultivationTarget.Kind.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .onChange(of: kind) { _, _ in query = "" }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索\(kind.title)", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                if !query.isEmpty {
                    Button { query = ""; searchFocused = true } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .help("清除搜索")
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(7)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))

            let options = filteredTargets
            let selection = Set(draft.targets.filter { $0.kind == kind }.map(\.targetID))
            if options.isEmpty {
                ContentUnavailableView(metadata == nil ? "暂无资料" : "无匹配目标", systemImage: "magnifyingglass")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(options, id: \.targetID) { option in
                            let selected = selection.contains(option.targetID)
                            Button {
                                if selected {
                                    // Additional weapon ranges are removed individually on the right.
                                    if draft.targets.count(where: { $0.kind == option.kind && $0.targetID == option.targetID }) == 1 {
                                        draft.targets.removeAll { $0.kind == option.kind && $0.targetID == option.targetID }
                                    } else {
                                        editorScrollID = draft.targets.first { $0.kind == option.kind && $0.targetID == option.targetID }?.id
                                    }
                                } else {
                                    draft.targets.append(option)
                                    editorScrollID = option.id
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    MetadataArtworkView(url: option.iconURL, title: option.name, size: 28, cornerRadius: 6)
                                        .accessibilityHidden(true)
                                    Text(option.name).lineLimit(1)
                                    Spacer(minLength: 2)
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                }
                                .padding(5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .padding(12)
    }

    private var selectedTargets: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("已选目标").font(.headline)
                Text(draft.targets.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                presets
                    .disabled(draft.targets.isEmpty)
            }
            .padding([.horizontal, .top], 12)
            if draft.targets.isEmpty {
                ContentUnavailableView("尚未选择目标", systemImage: "checklist")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach($draft.targets) { $target in
                                targetRow($target)
                                    .id(target.id)
                                Divider()
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                    .onChange(of: editorScrollID) { _, id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                        editorScrollID = nil
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func targetRow(_ target: Binding<BatchCultivationTarget>) -> some View {
        let value = target.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                MetadataArtworkView(url: value.iconURL, title: value.name, size: 30, cornerRadius: 6)
                    .accessibilityHidden(true)
                Text(value.name).font(.headline).lineLimit(1)
                if !value.isValid || value.targetLevel > maximumLevel(value) {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                        .help("等级区间无效，或没有升级目标")
                }
                Spacer()
                if value.kind == .weapon {
                    iconButton("添加同款的另一等级段", icon: "plus.square.on.square") {
                        guard let index = draft.targets.firstIndex(where: { $0.id == value.id }) else { return }
                        var copy = value
                        copy.id = UUID()
                        copy.copies = 1
                        draft.targets.insert(copy, at: index + 1)
                        editorScrollID = copy.id
                    }
                }
                iconButton("移除\(value.name)", icon: "xmark") {
                    draft.targets.removeAll { $0.id == value.id }
                    if draft.priorityTargetID == value.id {
                        draft.priorityTargetID = nil
                    }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    levels(target)
                    extraControls(target)
                }
                VStack(alignment: .leading, spacing: 8) {
                    levels(target)
                    extraControls(target)
                }
            }
        }
        .padding(.vertical, 9)
    }

    private func levels(_ target: Binding<BatchCultivationTarget>) -> some View {
        let value = target.wrappedValue
        let limit = maximumLevel(value)
        let canAscendCurrent = value.currentLevel < limit && BatchCultivationTarget.breakpoints.contains(value.currentLevel)
        let canAscendTarget = value.targetLevel < limit && BatchCultivationTarget.breakpoints.contains(value.targetLevel)
        return VStack(alignment: .leading, spacing: 4) {
            range("等级", target.currentLevel, target.targetLevel)
            if canAscendCurrent || canAscendTarget {
                let current = value.levelRange.currentAscended ? " · 当前+" : ""
                let targetStatus = value.levelRange.targetAscended ? " · 目标+" : ""
                Menu("突破状态\(current)\(targetStatus)") {
                    if canAscendCurrent {
                        Toggle("当前 \(value.currentLevel) 级已突破", isOn: target.currentAscended)
                    }
                    if canAscendTarget {
                        Toggle("目标 \(value.targetLevel) 级已突破", isOn: target.targetAscended)
                    }
                }
                .controlSize(.small)
                .fixedSize()
            }
        }
        .onChange(of: value.currentLevel) { _, _ in target.currentAscended.wrappedValue = false }
        .onChange(of: value.targetLevel) { _, _ in target.targetAscended.wrappedValue = false }
    }

    @ViewBuilder
    private func extraControls(_ target: Binding<BatchCultivationTarget>) -> some View {
        if target.wrappedValue.kind == .character {
            HStack(spacing: 12) {
                range("普攻", target.normal.current, target.normal.target)
                range("战技", target.skill.current, target.skill.target)
                range("爆发", target.burst.current, target.burst.target)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("份数").font(.caption).foregroundStyle(.secondary)
                number("份数", target.copies)
            }
        }
    }

    private func range(_ title: String, _ current: Binding<Int>, _ target: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                number("\(title)当前", current)
                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                number("\(title)目标", target)
            }
        }
        .fixedSize()
    }

    private func number(_ title: String, _ value: Binding<Int>) -> some View {
        TextField(title, value: value, format: .number.grouping(.never))
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
            .monospacedDigit()
            .frame(width: 37)
            .help(title)
    }

    private var presets: some View {
        Menu {
            ForEach([70, 80, 90], id: \.self) { level in
                Button("全部目标等级设为 \(level)") {
                    for index in draft.targets.indices {
                        draft.targets[index].targetLevel = min(maximumLevel(draft.targets[index]), max(level, draft.targets[index].currentLevel))
                        draft.targets[index].targetAscended = false
                    }
                }
            }
            Divider()
            Button("角色天赋设为 1 / 8 / 8") { setTalents(1, 8, 8) }
            Button("角色天赋设为 6 / 6 / 6") { setTalents(6, 6, 6) }
            Button("角色天赋设为 10 / 10 / 10") { setTalents(10, 10, 10) }
        } label: {
            Label("批量设定", systemImage: "slider.horizontal.3")
        }
        .fixedSize()
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else if invalidCount > 0 {
                Label("\(invalidCount) 个目标需调整等级或份数", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
            } else if draft.targets.count > 12 {
                Label("目标较多，可将想先养的目标置顶", systemImage: "star")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("保存批次") { saveDraft() }
                .buttonStyle(.borderedProminent)
                .disabled(draft.targets.isEmpty || invalidCount > 0)
        }
    }

    private func iconButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 16, height: 16) }
            .buttonStyle(.borderless)
            .help(title)
            .accessibilityLabel(title)
    }

    private var filteredTargets: [BatchCultivationTarget] {
        switch kind {
        case .character:
            PlannerTargetSearch.filteredCharacters(metadata?.characters ?? [], query: query)
                .map { .init(kind: .character, targetID: $0.id, name: $0.name, iconURL: $0.iconURL ?? $0.portraitURL) }
        case .weapon:
            PlannerTargetSearch.filteredWeapons(metadata?.weapons ?? [], query: query)
                .map { .init(kind: .weapon, targetID: $0.id, name: $0.name, iconURL: $0.iconURL, targetLevel: $0.maximumCultivationLevel) }
        }
    }

    private func maximumLevel(_ target: BatchCultivationTarget) -> Int {
        guard target.kind == .weapon else { return 90 }
        return metadata?.weapons.first(where: { $0.id == target.targetID })?.maximumCultivationLevel ?? 90
    }

    private func setTalents(_ normal: Int, _ skill: Int, _ burst: Int) {
        for index in draft.targets.indices where draft.targets[index].kind == .character {
            draft.targets[index].normal.target = max(draft.targets[index].normal.current, normal)
            draft.targets[index].skill.target = max(draft.targets[index].skill.current, skill)
            draft.targets[index].burst.target = max(draft.targets[index].burst.current, burst)
        }
    }

    private func importPlan(_ plan: CultivationPlan) {
        let kind: BatchCultivationTarget.Kind = plan.targetKind == "角色" ? .character : .weapon
        let targetID = kind == .character
            ? metadata?.characters.first(where: { $0.name == plan.targetName })?.id
            : metadata?.weapons.first(where: { $0.name == plan.targetName })?.id
        guard let targetID else { saveError = "当前资料找不到\(plan.targetName)"; return }
        if let existing = draft.targets.first(where: { $0.kind == kind && $0.targetID == targetID }) {
            editorScrollID = existing.id
            return
        }
        let target = BatchCultivationTarget(
            kind: kind, targetID: targetID, name: plan.targetName, iconURL: plan.targetIconURL,
            currentLevel: plan.currentLevel, targetLevel: plan.targetLevel,
            normal: .init(current: plan.normalAttackCurrentLevel ?? 1, target: plan.normalAttackTargetLevel ?? 1),
            skill: .init(current: plan.elementalSkillCurrentLevel ?? 1, target: plan.elementalSkillTargetLevel ?? 1),
            burst: .init(current: plan.elementalBurstCurrentLevel ?? 1, target: plan.elementalBurstTargetLevel ?? 1)
        )
        draft.targets.append(target)
        editorScrollID = target.id
        saveError = nil
    }

    private func saveDraft() {
        guard !draft.targets.isEmpty, invalidCount == 0 else { return }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.name = name.isEmpty ? "养成批次" : name
        do {
            try save(draft)
            dismiss()
        } catch {
            saveError = "批次保存失败：\(error.localizedDescription)"
        }
    }
}
