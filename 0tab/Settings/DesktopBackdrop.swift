import AppKit
import ImageIO
import SwiftUI

/// The current desktop picture, so the live disk looks the way it will on screen.
struct DesktopBackdrop: View {
    @State private var image: NSImage? = DesktopPicture.cached

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.32), Color(white: 0.16)], startPoint: .top, endPoint: .bottom)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            }
        }
        .clipped()
        .onAppear { image = DesktopPicture.load() }
    }
}

@MainActor
private enum DesktopPicture {
    static var cached: NSImage?
    private static var cachedURL: URL?

    /// A downscaled copy of the main screen's desktop picture. Some desktop pictures, like
    /// the animated ones, are not images at all, and give nil.
    static func load() -> NSImage? {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            return nil
        }
        if url == cachedURL { return cached }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1400,
        ]
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }

        cachedURL = url
        cached = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        return cached
    }
}
