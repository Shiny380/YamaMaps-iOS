import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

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
        guard let imageSource = CGImageSourceCreateWithData(sourceData as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil)
                as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0,
              height > 0 else {
            throw ProfileAvatarProcessingError.invalidImage
        }

        let targetSize = profileAvatarTargetSize(
            width: CGFloat(width),
            height: CGFloat(height)
        )
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(
                max(targetSize.width, targetSize.height).rounded(.up)
            ),
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(
            imageSource,
            0,
            thumbnailOptions as CFDictionary
        ) else {
            throw ProfileAvatarProcessingError.invalidImage
        }

        let flattenedImage = try flattenOnWhiteBackground(thumbnail)
        var encodedAnyImage = false

        for quality in [0.85, 0.75, 0.65, 0.55] {
            guard let data = jpegData(
                for: flattenedImage,
                quality: CGFloat(quality)
            ) else {
                continue
            }
            encodedAnyImage = true
            if data.count <= profileAvatarMaxBytes {
                return ProcessedProfileAvatar(
                    data: data,
                    mimeType: "image/jpeg",
                    fileExtension: "jpg"
                )
            }
        }

        if !encodedAnyImage {
            throw ProfileAvatarProcessingError.encodingFailed
        }
        throw ProfileAvatarProcessingError.tooLarge
    }

    private func flattenOnWhiteBackground(
        _ image: CGImage
    ) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ProfileAvatarProcessingError.encodingFailed
        }

        let bounds = CGRect(
            x: 0,
            y: 0,
            width: image.width,
            height: image.height
        )
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.interpolationQuality = .high
        context.draw(image, in: bounds)

        guard let flattenedImage = context.makeImage() else {
            throw ProfileAvatarProcessingError.encodingFailed
        }
        return flattenedImage
    }

    private func jpegData(
        for image: CGImage,
        quality: CGFloat
    ) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        CGImageDestinationAddImage(
            destination,
            image,
            [
                kCGImageDestinationLossyCompressionQuality: quality,
            ] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return output as Data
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
