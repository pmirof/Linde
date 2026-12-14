import AppKit

enum LindeBrand {
    /// The exact application artwork produced from AppIcon.png by build-app.sh.
    private static let artwork: NSImage = {
        if let url = Bundle.main.url(forResource: "Linde", withExtension: "icns"),
           let image = NSImage(contentsOf: url) { return image }
        if let image = NSImage(contentsOfFile: "AppIcon.png") { return image }
        return NSApplication.shared.applicationIconImage
    }()

    static func icon(size: CGFloat) -> NSImage {
        let image = artwork.copy() as! NSImage
        image.size = NSSize(width: size, height: size)
        image.isTemplate = false
        image.accessibilityDescription = "Linde"
        return image
    }
}
