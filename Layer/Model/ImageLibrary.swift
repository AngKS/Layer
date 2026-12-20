import ImageIO
import Observation
import UIKit

enum ImageImport {
    struct Prepared: Sendable {
        var data: Data
        var image: UIImage
    }

    static let longestSide: CGFloat = 2048

    static func prepare(_ data: Data) -> Prepared? {
        guard let cgImage = downsampled(data, longestSide: longestSide) else { return nil }
        let image = UIImage(cgImage: cgImage)
        let hasAlpha: Bool = switch cgImage.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast: true
        default: false
        }
        guard let encoded = hasAlpha ? image.pngData() : image.jpegData(compressionQuality: 0.85) else { return nil }
        return Prepared(data: encoded, image: image)
    }

    nonisolated static func downsampled(_ data: Data, longestSide: CGFloat) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

@MainActor @Observable
final class ImageLibrary {
    static let decodedLongestSide: CGFloat = 1600

    @ObservationIgnored private var data: [UUID: Data] = [:]
    @ObservationIgnored private let decoded = NSCache<NSUUID, UIImage>()
    @ObservationIgnored private var decodedIDs: Set<UUID> = []
    private var revision = 0

    init(_ saved: [String: Data] = [:]) {
        for (key, picture) in saved {
            if let id = UUID(uuidString: key) { data[id] = picture }
        }
    }

    func data(for id: UUID) -> Data? {
        data[id]
    }

    func image(_ id: UUID?) -> UIImage? {
        _ = revision
        guard let id else { return nil }
        if let image = decoded.object(forKey: id as NSUUID) { return image }
        guard let picture = data[id], let cgImage = ImageImport.downsampled(picture, longestSide: Self.decodedLongestSide) else { return nil }
        let image = UIImage(cgImage: cgImage)
        decoded.setObject(image, forKey: id as NSUUID, cost: cgImage.bytesPerRow * cgImage.height)
        decodedIDs.insert(id)
        return image
    }

    func add(_ prepared: ImageImport.Prepared) -> UUID {
        let id = UUID()
        data[id] = prepared.data
        decoded.setObject(prepared.image, forKey: id as NSUUID)
        decodedIDs.insert(id)
        revision += 1
        return id
    }

    func keepDecoded(_ shown: Set<UUID>) {
        for id in decodedIDs.subtracting(shown) {
            decoded.removeObject(forKey: id as NSUUID)
        }
        decodedIDs.formIntersection(shown)
    }
}
