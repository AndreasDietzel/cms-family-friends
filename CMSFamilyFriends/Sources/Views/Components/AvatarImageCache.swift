import AppKit
import ImageIO
import SwiftData

/// Cache für verkleinerte Profilbilder.
///
/// Vorher wurde bei jedem Render jeder Zeile/Karte das Originalbild (bis 1,4 MB) neu
/// erzeugt und in voller Auflösung dekodiert. Jetzt wird es einmal auf Avatar-Größe
/// verkleinert, gecacht und beim Start im Hintergrund vorgewärmt.
final class AvatarImageCache: @unchecked Sendable {
    static let shared = AvatarImageCache()

    /// Reicht für den größten Avatar (80 pt) auf Retina-Displays
    private static let maxPixelSize = 192
    private let cache = NSCache<NSString, NSImage>()

    private init() { cache.countLimit = 500 }

    /// Schlüssel enthält die Datenlänge, damit ein geändertes Bild neu erzeugt wird.
    static func key(id: UUID, dataCount: Int) -> NSString { "\(id.uuidString)-\(dataCount)" as NSString }

    func image(id: UUID, data: Data) -> NSImage? {
        let key = Self.key(id: id, dataCount: data.count)
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = Self.thumbnail(from: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    static func thumbnail(from data: Data) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    /// Erzeugt alle Thumbnails im Hintergrund, bevor die erste Ansicht sie braucht.
    func warmUp(container: ModelContainer) {
        Task.detached(priority: .utility) {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<TrackedContact>(
                predicate: #Predicate { $0.profileImageData != nil }
            )
            descriptor.fetchLimit = 1000
            guard let contacts = try? context.fetch(descriptor) else { return }
            for contact in contacts {
                if let data = contact.profileImageData {
                    _ = AvatarImageCache.shared.image(id: contact.id, data: data)
                }
            }
        }
    }
}
