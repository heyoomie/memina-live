import SwiftUI
import CoreGraphics
import ImageIO
import Synchronization

struct PersonAvatar: View {
    let recipe: AvatarRecipe
    var photoData: Data?
    var size: CGFloat = 68
    var cornerRadius: CGFloat? = nil
    @Environment(\.displayScale) private var displayScale
    @State private var photo: (key: PersonPhotoCache.Key, image: CGImage)?

    var body: some View {
        let key = photoData.map { PersonPhotoCache.key($0, pixels: Int((size * displayScale).rounded(.up))) }
        // A decoded photo is reused from the cache; nothing is decoded while drawing
        let image = key.flatMap { key in photo?.key == key ? photo?.image : PersonPhotoCache.shared.cached(key) }
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                AvatarArtwork(mark: recipe.emblem, palette: recipe.palette)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius ?? min(MeminaMobileCorners.control, size * 0.31), style: .continuous))
        .accessibilityHidden(true)
        .task(id: key) {
            guard let key, let photoData, image == nil else { return }
            let decoded = await PersonPhotoCache.shared.image(for: photoData, key: key)
            guard !Task.isCancelled, let decoded else { return }
            photo = (key, decoded)
        }
    }
}

/// Decodes each person photo once per pixel size, downsampled with ImageIO away from the main thread.
nonisolated final class PersonPhotoCache: Sendable {
    static let shared = PersonPhotoCache()
    struct Key: Hashable, Sendable {
        let fingerprint: Int
        let pixels: Int
    }
    private struct Entry {
        let image: CGImage
        var lastUsed: UInt64
    }

    private struct State {
        var images: [Key: Entry] = [:]
        var pending: [Key: Task<CGImage?, Never>] = [:]
        var clock: UInt64 = 0

        mutating func touch(_ key: Key) -> CGImage? {
            guard let image = images[key]?.image else { return nil }
            clock &+= 1
            images[key]?.lastUsed = clock
            return image
        }

        mutating func insert(_ image: CGImage, for key: Key) {
            if images.count >= PersonPhotoCache.limit,
               let oldest = images.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key {
                images.removeValue(forKey: oldest)
            }
            clock &+= 1
            images[key] = Entry(image: image, lastUsed: clock)
        }
    }

    private enum Lookup {
        case ready(CGImage)
        case waiting(Task<CGImage?, Never>)
    }

    private let state = Mutex(State())
    private static let limit = 160

    /// A constant-time fingerprint: length plus evenly sampled bytes, so large photos are never hashed in full.
    static func key(_ data: Data, pixels: Int) -> Key {
        var hasher = Hasher()
        hasher.combine(data.count)
        data.withUnsafeBytes { raw in
            guard !raw.isEmpty else { return }
            let step = max(1, raw.count / 256)
            var index = 0
            while index < raw.count { hasher.combine(raw[index]); index += step }
            hasher.combine(raw[raw.count - 1])
        }
        return Key(fingerprint: hasher.finalize(), pixels: max(1, pixels))
    }

    func cached(_ key: Key) -> CGImage? { state.withLock { $0.touch(key) } }

    @concurrent func image(for data: Data, key: Key) async -> CGImage? {
        let lookup = state.withLock { state -> Lookup in
            if let image = state.touch(key) { return .ready(image) }
            if let task = state.pending[key] { return .waiting(task) }
            // The decode belongs to this cache entry. A disappearing row must not cancel
            // work still needed by other rows displaying the same photo.
            let task = Task.detached(priority: Task.currentPriority) {
                let image = Self.decode(data, pixels: key.pixels)
                self.state.withLock { state in
                    if let image { state.insert(image, for: key) }
                    state.pending.removeValue(forKey: key)
                }
                return image
            }
            state.pending[key] = task
            return .waiting(task)
        }
        switch lookup {
        case .ready(let image): return image
        case .waiting(let task): return await task.value
        }
    }

    private static func decode(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Fill a square: the short side reaches the target size
        var longest = Double(pixels)
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Double,
           let height = properties[kCGImagePropertyPixelHeight] as? Double, min(width, height) > 0 {
            longest = min(max(width, height), Double(pixels) * max(width, height) / min(width, height))
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(longest.rounded(.up)))
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
