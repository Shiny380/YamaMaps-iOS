import Foundation
import UIKit

let profileAvatarMaxDimension: CGFloat = 1024
let profileAvatarMaxBytes = 5 * 1024 * 1024

enum ProfileAvatarProcessingError: Error, Equatable, LocalizedError {
    case invalidImage
    case encodingFailed
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            "Unable to read the selected image."
        case .encodingFailed:
            "Unable to process the selected image."
        case .tooLarge:
            "The selected image is too large after processing."
        }
    }
}

struct ProfileAvatarProcessor: Sendable {
    func process(_ sourceData: Data) throws -> ProcessedProfileAvatar {
        guard let sourceImage = UIImage(data: sourceData) else {
            throw ProfileAvatarProcessingError.invalidImage
        }

        let targetSize = profileAvatarTargetSize(
            width: sourceImage.size.width,
            height: sourceImage.size.height
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let normalizedImage = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: targetSize))
            sourceImage.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        for quality in [0.85, 0.75, 0.65, 0.55] {
            guard let data = normalizedImage.jpegData(compressionQuality: quality) else {
                continue
            }
            if data.count <= profileAvatarMaxBytes {
                return ProcessedProfileAvatar(
                    data: data,
                    mimeType: "image/jpeg",
                    fileExtension: "jpg"
                )
            }
        }

        throw ProfileAvatarProcessingError.tooLarge
    }
}

func profileAvatarTargetSize(
    width: CGFloat,
    height: CGFloat,
    maxDimension: CGFloat = profileAvatarMaxDimension
) -> CGSize {
    precondition(width > 0 && height > 0)
    precondition(maxDimension > 0)

    let longest = max(width, height)
    guard longest > maxDimension else {
        return CGSize(width: width, height: height)
    }

    let scale = maxDimension / longest
    return CGSize(
        width: max(1, (width * scale).rounded()),
        height: max(1, (height * scale).rounded())
    )
}
