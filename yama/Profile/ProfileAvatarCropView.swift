@preconcurrency import Mantis
import SwiftUI
import UIKit

@MainActor
struct ProfileAvatarCropView: View {
    let image: UIImage
    let onCropped: (UIImage) -> Void
    let onCancel: () -> Void
    let onFailure: () -> Void

    var body: some View {
        let croppedHandler = onCropped
        let cancelHandler = onCancel
        let failureHandler = onFailure

        ImageCropper(image: image)
            .cropShape(.circle(maskOnly: true))
            .aspectRatio(.fixed(1))
            .appearance(.system)
            .configure { config in
                config.cropViewConfig.showAttachedRotationControlView = false
                config.cropViewConfig.enablePerspectiveCorrection = false
                config.cropViewConfig.maxImagePixelCount = 4096 * 4096
            }
            .onCrop { result in
                croppedHandler(result.croppedImage)
            }
            .onCancel {
                cancelHandler()
            }
            .onCropFailed { _ in
                failureHandler()
            }
    }
}
