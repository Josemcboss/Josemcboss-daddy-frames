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

        // Foto + RAW como un solo elemento. Si Photos rechaza la pareja (error 3300: recurso no válido,
        // p. ej. cuando el JPEG se revela del RAW o se recorta y ya no coincide), se guardan por separado.
        do {
            try await PHPhotoLibrary.shared().performChanges { addAsset(processed: processed, raw: raw, paired: true) }
        } catch {
            guard processed != nil, raw != nil else { throw error }
            try await PHPhotoLibrary.shared().performChanges { addAsset(processed: processed, raw: nil, paired: false) }
            try? await PHPhotoLibrary.shared().performChanges { addAsset(processed: nil, raw: raw, paired: false) }
        }
    }

    private static func addAsset(processed: Data?, raw: Data?, paired: Bool) {
        let request = PHAssetCreationRequest.forAsset()
        let rawOptions = PHAssetResourceCreationOptions()
        rawOptions.uniformTypeIdentifier = "com.adobe.raw-image"
        if let processed {
            request.addResource(with: .photo, data: processed, options: nil)
            if let raw, paired { request.addResource(with: .alternatePhoto, data: raw, options: rawOptions) }
        } else if let raw {
            request.addResource(with: .photo, data: raw, options: rawOptions)
        }
    }
}
