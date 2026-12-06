import QuickLookThumbnailing
import UIKit

final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, (any Error)?) -> Void) {
        let picture = request.fileURL
            .appendingPathComponent(DesignPackage.quickLook)
            .appendingPathComponent(DesignPackage.thumbnail)
        guard let image = UIImage(contentsOfFile: picture.path), image.size.width > 0, image.size.height > 0 else {
            handler(nil, nil)
            return
        }
        let fit = min(request.maximumSize.width / image.size.width, request.maximumSize.height / image.size.height)
        let size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
        let reply = QLThumbnailReply(contextSize: size) {
            image.draw(in: CGRect(origin: .zero, size: size))
            return true
        }
        handler(reply, nil)
    }
}
