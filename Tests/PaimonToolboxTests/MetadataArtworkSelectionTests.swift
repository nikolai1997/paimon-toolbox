import XCTest
import AppKit
@testable import PaimonToolbox

final class MetadataArtworkSelectionTests: XCTestCase {
    @MainActor
    func testKnownMissingMaterialsUseDecodableBundledArtwork() throws {
        let ids = [101266, 104356, 104357, 104358, 104362, 104363, 104364, 112122, 112123, 112124,
                   112125, 112126, 112127, 113073, 113074, 113079, 113081, 113082, 113083, 113088]
        for id in ids {
            let material = MaterialItem(id: id, name: "", category: "", source: "",
                                        iconURL: URL(string: "https://enka.network/ui/UI_ItemIcon_\(id).png"))
            let artwork = try XCTUnwrap(material.artworkURL)
            guard artwork.isFileURL else {
                XCTFail("Material \(id) should not rely on the failed CDN")
                continue
            }
            XCTAssertGreaterThan(try XCTUnwrap(NSImage(contentsOf: artwork)).size.width, 0)
        }
    }

    func testMaterialArtworkKeepsRemoteURLAndProvidesAlternateForEnka() {
        let original = URL(string: "https://enka.network/ui/UI_ItemIcon_104302.png")
        var material = MaterialItem(id: 104302, name: "", category: "", source: "", iconURL: original)
        XCTAssertEqual(material.artworkURL, original)
        XCTAssertEqual(material.alternateArtworkURL?.absoluteString,
                       "https://gi.yatta.moe/assets/UI/UI_ItemIcon_104302.png")

        material.iconURL = URL(string: "https://example.com/verified.png")
        XCTAssertEqual(material.artworkURL, material.iconURL)
        XCTAssertNil(material.alternateArtworkURL)

        material.iconURL = nil
        XCTAssertEqual(material.artworkURL, material.alternateArtworkURL)
    }

    func testCharacterInspectorUsesFrontIconBeforeSidePortrait() {
        let iconURL = URL(string: "https://static.example.com/avatar.png")
        let portraitURL = URL(string: "https://static.example.com/side.png")
        let character = GameCharacter(
            id: 1,
            name: "莉奈娅",
            element: "岩",
            weaponType: "法器",
            rarity: 5,
            region: "冒险家协会",
            iconURL: iconURL,
            portraitURL: portraitURL,
            materials: []
        )

        XCTAssertEqual(character.inspectorArtworkURL, iconURL)
    }

    func testCharacterInspectorFallsBackToPortraitWhenIconIsMissing() {
        let portraitURL = URL(string: "https://static.example.com/side.png")
        let character = GameCharacter(
            id: 1,
            name: "莉奈娅",
            element: "岩",
            weaponType: "法器",
            rarity: 5,
            region: "冒险家协会",
            iconURL: nil,
            portraitURL: portraitURL,
            materials: []
        )

        XCTAssertEqual(character.inspectorArtworkURL, portraitURL)
    }
}
