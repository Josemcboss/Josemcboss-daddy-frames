import Photos
import UniformTypeIdentifiers

enum PhotoSaver {
    /// Guarda la foto procesada y, si existe, el RAW (DNG) como recurso alterno del mismo asset.
    static func save(processed: Data?, raw: Data?) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw CameraError.noPhotoPermission
        }
        guard processed != nil || raw != nil else { throw CameraError.saveFailed }

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            if let processed {
                request.addResource(with: .photo, data: processed, options: nil)
                if let raw {
                    let options = PHAssetResourceCreationOptions()
                    options.uniformTypeIdentifier = "com.adobe.raw-image"
                    request.addResource(with: .alternatePhoto, data: raw, options: options)
                }
            } else if let raw {
                let options = PHAssetResourceCreationOptions()
                options.uniformTypeIdentifier = "com.adobe.raw-image"
                request.addResource(with: .photo, data: raw, options: options)
            }
        }
    }
}
