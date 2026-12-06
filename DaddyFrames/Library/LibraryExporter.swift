import UIKit

/// Revela una edición de la librería partiendo siempre de su original y sus parámetros.
enum LibraryExporter {
    static func render(_ record: EditRecord) -> Data? {
        guard let data = EditStore.originalData(record),
              let engine = DevelopEngine(original: data, seed: record.seed) else { return nil }
        engine.maskDir = EditStore.maskDir(record.id)
        return engine.exportJPEG(record.params)
    }

    /// JPEG revelado en un archivo temporal (para la hoja de compartir).
    static func tempFile(_ record: EditRecord) -> URL? {
        guard let data = render(record) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DaddyFrames-\(record.id.prefix(8)).jpg")
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }

    /// Instagram Stories no admite la hoja de compartir con foto directa; usamos su esquema.
    @MainActor
    static func openInstagramStories(_ jpeg: Data) -> Bool {
        guard let url = URL(string: "instagram-stories://share"),
              UIApplication.shared.canOpenURL(url) else { return false }
        UIPasteboard.general.setItems(
            [["com.instagram.sharedSticker.backgroundImage": jpeg]],
            options: [.expirationDate: Date().addingTimeInterval(300)])
        UIApplication.shared.open(url)
        return true
    }
}
