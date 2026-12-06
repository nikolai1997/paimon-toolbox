import Foundation

extension GameCharacter {
    var inspectorArtworkURL: URL? {
        iconURL ?? portraitURL
    }
}

extension MaterialItem {
    var artworkURL: URL? {
        let bundle = Bundle.module
        return bundle.url(forResource: artworkName, withExtension: "png", subdirectory: "MaterialArtwork")
            ?? bundle.url(forResource: artworkName, withExtension: "png")
            ?? iconURL
            ?? alternateArtworkURL
    }

    var alternateArtworkURL: URL? {
        guard id > 0, iconURL == nil || iconURL?.host == "enka.network" else { return nil }
        return URL(string: "https://gi.yatta.moe/assets/UI/")?.appending(path: "\(artworkName).png")
    }

    private var artworkName: String {
        if let name = iconURL?.deletingPathExtension().lastPathComponent, name.hasPrefix("UI_ItemIcon_") {
            return name
        }
        return "UI_ItemIcon_\(id)"
    }
}
