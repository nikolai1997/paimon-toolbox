import Foundation

struct WidgetPresetStore {
    let url: URL
    var mirrorURL: URL? = nil

    static func local() throws -> Self {
        let snapshotURL = try LocalWidgetSnapshotStore.defaultSnapshotURL()
        let isExtension = Bundle.main.bundleIdentifier == LocalWidgetSnapshotStore.widgetExtensionBundleIdentifier
        let mirror = isExtension ? nil : try LocalWidgetSnapshotStore.widgetExtensionContainerSnapshotURL()
        return Self(
            url: presetURL(beside: snapshotURL),
            mirrorURL: mirror.map { presetURL(beside: $0) }
        )
    }

    func load() throws -> [ToolboxWidgetPreset] {
        do {
            return try JSONDecoder().decode([ToolboxWidgetPreset].self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    func save(_ presets: [ToolboxWidgetPreset]) throws {
        let data = try JSONEncoder().encode(presets)
        guard let mirrorURL, mirrorURL != url else {
            try write(data, to: url)
            return
        }

        let previousMirror: Data?
        do {
            previousMirror = try Data(contentsOf: mirrorURL)
        } catch CocoaError.fileReadNoSuchFile {
            previousMirror = nil
        }
        try write(data, to: mirrorURL)
        do {
            try write(data, to: url)
        } catch let saveError {
            do {
                if let previousMirror {
                    try write(previousMirror, to: mirrorURL)
                } else {
                    try FileManager.default.removeItem(at: mirrorURL)
                }
            } catch {
                throw WidgetPresetRollbackError(saveError: saveError, rollbackError: error)
            }
            throw saveError
        }
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private static func presetURL(beside snapshot: URL) -> URL {
        snapshot.deletingLastPathComponent().appending(path: "widget-presets.json")
    }
}

private struct WidgetPresetRollbackError: LocalizedError {
    let saveError: Error
    let rollbackError: Error

    var errorDescription: String? {
        "方案保存失败（\(saveError.localizedDescription)），且未能恢复桌面副本（\(rollbackError.localizedDescription)）"
    }
}
