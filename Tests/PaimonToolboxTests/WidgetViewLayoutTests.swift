import XCTest
@testable import PaimonToolbox

final class WidgetViewLayoutTests: XCTestCase {
    func testNamedPresetPickerKeepsIdentityAndFiltersBySize() throws {
        let id = UUID()
        let otherSize = ToolboxWidgetPreset(name: "同名方案", size: .medium, layout: .standard(for: .medium))
        var preset = ToolboxWidgetPreset(id: id, name: "同名方案", size: .small, layout: .standard(for: .small))
        let options = WidgetPresetOptions(size: .small)

        XCTAssertEqual(options.choices(from: [otherSize, preset]).items, [WidgetPresetOptions.direct, id.uuidString])
        preset.name = "祈愿"
        let choice = try XCTUnwrap(options.choices(from: [otherSize, preset]).sections.first?.items.last)
        XCTAssertEqual(choice.value, id.uuidString)
    }

    func testWidgetResolvesTheSelectedPresetAndReadsEditsWithoutReselection() {
        let signIn = ToolboxWidgetPreset(name: "签到", size: .small, layout: .standard(for: .small))
        var gacha = ToolboxWidgetPreset(name: "祈愿", size: .small, layout: .standard(for: .small))
        gacha.layout.topic = .gacha
        gacha.layout.smallMetric = .totalPulls
        gacha.layout.theme = .minimal

        let widget = ToolboxWidgetIntent(presetID: gacha.id, size: .small)
        XCTAssertEqual(widget.layout(for: .small, loadPresets: { [signIn, gacha] }), gacha.layout)
        gacha.layout.smallMetric = .fiveStarCount
        XCTAssertEqual(widget.layout(for: .small, loadPresets: { [signIn, gacha] }), gacha.layout)
        var fallback = ToolboxWidgetLayout.standard(for: .small)
        fallback.showUID = false
        XCTAssertEqual(widget.layout(for: .small, loadPresets: { [signIn] }), fallback)
        XCTAssertEqual(widget.layout(for: .small, loadPresets: { throw CocoaError(.fileReadCorruptFile) }), fallback)
    }

    #if DEBUG
    func testLegacyWidgetPresetResolvesUntilReplacedByNewSelection() {
        for size in [ToolboxWidgetSize.small, .medium, .large] {
            var legacy = ToolboxWidgetPreset(name: "旧方案", size: size, layout: .standard(for: size))
            legacy.layout.theme = .minimal
            let replacement = ToolboxWidgetPreset(name: "新方案", size: size, layout: .standard(for: size))

            let existingWidget = ToolboxWidgetIntent(legacyPreset: legacy)
            XCTAssertEqual(existingWidget.layout(for: size, loadPresets: { [legacy] }), legacy.layout)
            XCTAssertFalse(existingWidget.layout(for: size, loadPresets: { [] }).showUID)

            let updatedWidget = ToolboxWidgetIntent(legacyPreset: legacy, selection: replacement.id.uuidString)
            XCTAssertEqual(updatedWidget.layout(for: size, loadPresets: { [legacy, replacement] }), replacement.layout)
            let directWidget = ToolboxWidgetIntent(legacyPreset: legacy, selection: WidgetPresetOptions.direct)
            XCTAssertEqual(directWidget.layout(for: size, loadPresets: {
                XCTFail("Explicit direct settings should override the old preset")
                return [legacy]
            }), replacement.layout)
        }
    }
    #endif

    func testDirectWidgetSettingsDoNotReadSavedPresets() {
        var widget = ToolboxWidgetIntent()
        widget.smallTopic = .gacha
        let layout = widget.layout(for: .small) {
            XCTFail("Direct settings must not load saved schemes")
            return []
        }
        XCTAssertEqual(layout.topic, .gacha)
    }

    func testExistingDefaultLayoutsAndRoutesRemainAvailable() {
        let small = ToolboxWidgetLayout.standard(for: .small)
        let medium = ToolboxWidgetLayout.standard(for: .medium)
        let large = ToolboxWidgetLayout.standard(for: .large)

        XCTAssertEqual(small.topic, .signIn)
        XCTAssertTrue(small.showUID)
        XCTAssertEqual(small.destination(for: .small)?.absoluteString, "paimontoolbox://widget/refresh")
        XCTAssertEqual(medium.topic, .gacha)
        XCTAssertEqual(medium.metrics, [.totalPulls, .activityPity, .standardPity])
        XCTAssertEqual(medium.destination(for: .medium)?.absoluteString, "paimontoolbox://gacha")
        XCTAssertEqual(large.modules, [.signIn, .gacha, .planner])
        XCTAssertEqual(large.destination(for: .large)?.absoluteString, "paimontoolbox://overview")
    }

    func testSelectionsAreIndependentWithSizeSpecificDestinations() {
        let signIn = ToolboxWidgetLayout.standard(for: .small)
        var customized = signIn
        customized.topic = .gacha
        customized.smallMetric = .fiveStarCount
        customized.theme = .minimal
        customized.modules = [.planner]

        XCTAssertEqual(signIn.topic, .signIn)
        XCTAssertEqual(signIn.theme, .classic)
        XCTAssertEqual(customized.destination(for: .small)?.absoluteString, "paimontoolbox://gacha")
        XCTAssertEqual(customized.destination(for: .large)?.absoluteString, "paimontoolbox://planner")
    }

    func testNormalizationKeepsOrderDeduplicatesAndAvoidsAnEmptyLargeWidget() {
        var layout = ToolboxWidgetLayout(metrics: [.fiveStarCount, .fiveStarCount, .lastFiveStar, .totalPulls, .activityPity],
                                         modules: [.planner, .planner, .gacha])
        XCTAssertEqual(layout.normalized(for: .medium).metrics, [.fiveStarCount, .lastFiveStar, .totalPulls])
        XCTAssertEqual(layout.normalized(for: .large).modules, [.planner, .gacha])
        layout.metrics = []
        layout.modules = []
        XCTAssertEqual(layout.normalized(for: .medium).metrics, [])
        XCTAssertEqual(layout.normalized(for: .large).modules, [.signIn, .gacha, .planner])
    }

    func testPresetChangesAndDeletionReachTheWidgetReaderWithoutChangingIdentity() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let appURL = root.appending(path: "app/widget-presets.json")
        let extensionURL = root.appending(path: "extension/widget-presets.json")
        let appStore = WidgetPresetStore(url: appURL, mirrorURL: extensionURL)
        let widgetStore = WidgetPresetStore(url: extensionURL)
        XCTAssertEqual(try widgetStore.load(), [])

        var small = ToolboxWidgetPreset(name: "签到", size: .small, layout: .standard(for: .small))
        let large = ToolboxWidgetPreset(name: "总览", size: .large, layout: .standard(for: .large))
        try appStore.save([small, large])
        XCTAssertEqual(try widgetStore.load(), [small, large])

        let originalID = small.id
        small.name = "祈愿"
        small.layout.topic = .gacha
        small.layout.theme = .minimal
        try appStore.save([small, large])
        XCTAssertEqual(try widgetStore.load().first?.id, originalID)
        XCTAssertEqual(try widgetStore.load().first?.layout, small.layout)
        try appStore.save([large])
        XCTAssertEqual(try widgetStore.load(), [large])
        XCTAssertEqual(try appStore.load(), [large])
    }

    func testWidgetRenderingKeepsBackgroundOutOfTheForegroundLayer() throws {
        let content = try source("Views/Widgets/ToolboxWidgetViews.swift")
        let widget = try source("Widgets/PaimonToolboxWidgets.swift")

        XCTAssertTrue(content.contains(".symbolRenderingMode(.monochrome)"))
        XCTAssertTrue(content.contains("renderingMode == .fullColor, theme == .classic"))
        for modifier in [".shadow(", ".overlay(", ".drawingGroup(", ".glassEffect(", ".widgetAccentable(", ".scaleEffect(", ".minimumScaleFactor("] {
            XCTAssertFalse(content.contains(modifier), "Widget foreground must not use \(modifier)")
        }
        XCTAssertEqual(widget.components(separatedBy: ".glassEffect(").count - 1, 1)
        XCTAssertTrue(widget.contains("if renderingMode != .fullColor"))
        XCTAssertFalse(widget.contains(".containerBackgroundRemovable(false)"))
        XCTAssertFalse(content.contains("Link(destination:"))
    }

    func testPresetMirrorFailureDoesNotChangePrimaryStore() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let appURL = root.appending(path: "primary.json")
        let primary = WidgetPresetStore(url: appURL)
        let original = ToolboxWidgetPreset(name: "原方案", size: .small, layout: .standard(for: .small))
        try primary.save([original])
        let blocked = root.appending(path: "blocked")
        try Data().write(to: blocked)
        let store = WidgetPresetStore(url: appURL, mirrorURL: blocked.appending(path: "mirror.json"))
        XCTAssertThrowsError(try store.save([]))
        XCTAssertEqual(try primary.load(), [original])
    }

    func testPresetPrimaryFailureRestoresPreviousMirror() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let extensionURL = root.appending(path: "mirror.json")
        let widget = WidgetPresetStore(url: extensionURL)
        let original = ToolboxWidgetPreset(name: "原方案", size: .small, layout: .standard(for: .small))
        try widget.save([original])
        let blocked = root.appending(path: "blocked")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let store = WidgetPresetStore(url: blocked, mirrorURL: extensionURL)
        XCTAssertThrowsError(try store.save([]))
        XCTAssertEqual(try widget.load(), [original])
    }

    func testPrivacyModeRedactsOnlyTheWidgetPreviewCopy() {
        var snapshot = WidgetSnapshot.empty
        snapshot.signIn = WidgetSignInSnapshot(isSignedIn: true, nickname: "测试昵称", uid: "100000001",
            isTodaySigned: true, totalSignDay: 6, statusText: "已签到", actionTitle: "查看账号", message: nil)
        let preview = PresentationPrivacy.widgetPreview(snapshot, hidePrivateInfo: true)

        XCTAssertNil(preview.signIn.nickname)
        XCTAssertNil(preview.signIn.uid)
        XCTAssertTrue(preview.signIn.isSignedIn)
        XCTAssertEqual(preview.signIn.totalSignDay, 6)
        XCTAssertEqual(snapshot.signIn.uid, "100000001")
        XCTAssertEqual(snapshot.signIn.nickname, "测试昵称")
        XCTAssertEqual(PresentationPrivacy.widgetPreview(snapshot, hidePrivateInfo: false), snapshot)
    }

    func testPreviewSharesTheDesktopLayoutWithoutDependingOnWidgetURL() throws {
        let preview = try source("Views/Widgets/WidgetPreviewPanel.swift")
        XCTAssertTrue(preview.contains("PresentationPrivacy.widgetPreview(snapshot)"))
        let extensionSource = try source("Widgets/PaimonToolboxWidgets.swift")
        let settings = try source("Views/SettingsView.swift")

        XCTAssertTrue(settings.contains("WidgetPreviewPanel(snapshot:"))
        XCTAssertTrue(preview.contains("ToolboxWidgetContent("))
        XCTAssertTrue(preview.contains("ViewThatFits(in: .horizontal)"))
        XCTAssertFalse(preview.contains(".widgetURL("))
        XCTAssertTrue(extensionSource.contains(".widgetURL(entry.layout.destination("))
    }

    private func source(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
