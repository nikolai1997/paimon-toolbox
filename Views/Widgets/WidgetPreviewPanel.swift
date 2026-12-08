import SwiftUI

struct WidgetPreviewPanel: View {
    var snapshot: WidgetSnapshot

    @State private var size: ToolboxWidgetSize = .small
    @State private var presets: [ToolboxWidgetPreset] = []
    @State private var selectedPreset: UUID?
    @State private var name = ""
    @State private var layout = ToolboxWidgetLayout.standard(for: .small)
    @State private var storageAvailable = false
    @State private var errorMessage: String?
    @State private var confirmingDeletion = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("尺寸", selection: $size) {
                ForEach(ToolboxWidgetSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: size) { _, _ in select(nil) }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    preview
                    editor.frame(minWidth: 230, idealWidth: 260)
                }
                VStack(alignment: .leading, spacing: 12) {
                    preview
                    editor
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .font(.caption)
            }
        }
        .task {
            do {
                presets = try WidgetPresetStore.local().load()
                storageAvailable = true
            } catch {
                errorMessage = "无法读取已存方案：\(error.localizedDescription)"
            }
        }
        .confirmationDialog("删除「\(name)」？", isPresented: $confirmingDeletion, titleVisibility: .visible) {
            Button("删除方案", role: .destructive) { deleteSelectedPreset() }
        } message: {
            Text("使用这个方案的桌面小组件将恢复为该尺寸的默认内容。")
        }
    }

    private var preview: some View {
        ToolboxWidgetContent(size: size, layout: layout.normalized(for: size),
                             snapshot: PresentationPrivacy.widgetPreview(snapshot))
            .frame(width: size == .small ? 158 : 338, height: size == .large ? 338 : 158)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("方案", selection: Binding(get: { selectedPreset }, set: { select($0) })) {
                Text("新方案").tag(nil as UUID?)
                ForEach(presets.filter { $0.size == size }) { preset in
                    Text(preset.name).tag(Optional(preset.id))
                }
            }
            TextField("方案名称", text: $name)
            Picker("样式", selection: $layout.theme) {
                ForEach(ToolboxWidgetTheme.allCases) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            if size != .large {
                Picker(size == .small ? "显示内容" : "主内容", selection: $layout.topic) {
                    ForEach(ToolboxWidgetModule.allCases) { module in
                        Text(module.title).tag(module)
                    }
                }
                if layout.topic == .signIn {
                    Toggle("显示 UID", isOn: $layout.showUID)
                }
            }
            if size == .small, layout.topic == .gacha {
                Picker("祈愿指标", selection: $layout.smallMetric) {
                    ForEach(ToolboxWidgetMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
            }
            if size == .medium {
                WidgetOrderEditor(title: "底部祈愿指标", items: $layout.metrics, options: ToolboxWidgetMetric.allCases,
                                  name: \.title, minimum: 0)
            }
            if size == .large {
                WidgetOrderEditor(title: "显示模块", items: $layout.modules, options: ToolboxWidgetModule.allCases,
                                  name: \.title, minimum: 1)
            }
            HStack {
                Button("保存方案") { save() }
                    .disabled(!storageAvailable || trimmedName.isEmpty)
                if selectedPreset != nil {
                    Button(role: .destructive) {
                        confirmingDeletion = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .help("删除方案")
                    .accessibilityLabel("删除方案")
                    .disabled(!storageAvailable)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func select(_ id: UUID?) {
        let preset = presets.first { $0.id == id && $0.size == size }
        selectedPreset = preset?.id
        name = preset?.name ?? ""
        layout = preset?.layout.normalized(for: size) ?? .standard(for: size)
    }

    private func save() {
        let id = selectedPreset ?? UUID()
        let preset = ToolboxWidgetPreset(id: id, name: trimmedName, size: size, layout: layout.normalized(for: size))
        var updated = presets
        if let index = updated.firstIndex(where: { $0.id == id }) {
            updated[index] = preset
        } else {
            updated.append(preset)
        }
        if persist(updated) { select(id) }
    }

    private func deleteSelectedPreset() {
        guard let id = selectedPreset else { return }
        if persist(presets.filter { $0.id != id }) { select(nil) }
    }

    private func persist(_ updated: [ToolboxWidgetPreset]) -> Bool {
        do {
            try WidgetPresetStore.local().save(updated)
            presets = updated
            errorMessage = nil
            WidgetTimelineReloader().reloadTimelines(ofKind: PaimonToolboxWidgetConfiguration.kind)
            return true
        } catch {
            errorMessage = "无法更新小组件方案：\(error.localizedDescription)"
            return false
        }
    }
}

private struct WidgetOrderEditor<Item: Hashable>: View {
    var title: String
    @Binding var items: [Item]
    var options: [Item]
    var name: (Item) -> String
    var minimum: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(.secondary)
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                HStack(spacing: 8) {
                    Text(name(item))
                    Spacer(minLength: 4)
                    iconButton("上移", symbol: "chevron.up") { items.swapAt(index, index - 1) }
                        .disabled(index == 0)
                    iconButton("下移", symbol: "chevron.down") { items.swapAt(index, index + 1) }
                        .disabled(index == items.count - 1)
                    iconButton("移除", symbol: "minus.circle") { items.remove(at: index) }
                        .disabled(items.count <= minimum)
                }
            }
            Menu {
                ForEach(options.filter { !items.contains($0) }, id: \.self) { option in
                    Button(name(option)) { items.append(option) }
                }
            } label: {
                Image(systemName: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("添加\(title)")
            .accessibilityLabel("添加\(title)")
            .disabled(items.count >= 3 || items.count == options.count)
        }
    }

    private func iconButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 16, height: 16)
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }
}
