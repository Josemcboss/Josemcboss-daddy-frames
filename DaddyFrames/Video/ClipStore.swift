import Photos
import AVFoundation
import UIKit

/// Un clip grabado: el archivo original no se toca; la edición (luz, color, preset, LUT, recorte de tiempo) son parámetros.
struct ClipRecord: Codable, Identifiable, Equatable {
    var id: String
    var created: Date
    var duration: Double
    var width: Int
    var height: Int
    var fps: Double
    var codec: String
    var params: DevelopParams = DevelopParams()
    var lutName: String? = nil
    var lutAmount: Double = 1
    var trimStart: Double = 0
    var trimEnd: Double = 0     // 0 = hasta el final
    var seed: Double = Double.random(in: 0..<1)

    var effectiveEnd: Double { trimEnd > 0 ? min(trimEnd, duration) : duration }
    var trimmedDuration: Double { max(effectiveEnd - trimStart, 0) }
}

/// Almacén en Documents/Clips/<id>/ (clip.mov, clip.json, thumb.jpg).
enum ClipStore {
    static var root: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func dir(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }
    static func videoURL(_ id: String) -> URL { dir(id).appendingPathComponent("clip.mov") }

    /// Mueve el archivo grabado a la librería de clips y crea su miniatura.
    static func add(recorded url: URL, codec: String) async -> ClipRecord? {
        let id = UUID().uuidString
        let d = dir(id)
        do {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: videoURL(id))
        } catch { return nil }
        let asset = AVURLAsset(url: videoURL(id))
        guard let duration = try? await asset.load(.duration), duration.seconds > 0,
              let track = try? await asset.loadTracks(withMediaType: .video).first else {
            try? FileManager.default.removeItem(at: d)
            return nil
        }
        let size = (try? await track.load(.naturalSize)) ?? .zero
        let transform = (try? await track.load(.preferredTransform)) ?? .identity
        let fps = (try? await track.load(.nominalFrameRate)) ?? 30
        let rotated = abs(transform.b) > 0.5
        let rec = ClipRecord(id: id, created: Date(), duration: duration.seconds,
                             width: Int(rotated ? size.height : size.width), height: Int(rotated ? size.width : size.height),
                             fps: Double(fps), codec: codec)
        save(rec)
        await makeThumbnail(asset: asset, id: id)
        return rec
    }

    static func save(_ rec: ClipRecord) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(rec) else { return }
        try? data.write(to: dir(rec.id).appendingPathComponent("clip.json"), options: .atomic)
    }

    static func loadAll() -> [ClipRecord] {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return ids.compactMap { id -> ClipRecord? in
            guard let data = try? Data(contentsOf: dir(id).appendingPathComponent("clip.json")) else { return nil }
            return try? dec.decode(ClipRecord.self, from: data)
        }
        .sorted { $0.created > $1.created }
    }

    static func delete(_ rec: ClipRecord) { try? FileManager.default.removeItem(at: dir(rec.id)) }

    static func thumbnail(_ rec: ClipRecord) -> UIImage? {
        UIImage(contentsOfFile: dir(rec.id).appendingPathComponent("thumb.jpg").path)
    }

    static func makeThumbnail(asset: AVURLAsset, id: String) async {
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        if let result = try? await gen.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)),
           let data = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.8) {
            try? data.write(to: dir(id).appendingPathComponent("thumb.jpg"))
        }
    }

    static func freeSpaceGB() -> Double {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return Double(v?.volumeAvailableCapacityForImportantUsage ?? 0) / 1_000_000_000
    }
}

extension PhotoSaver {
    static func saveVideo(at url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw CameraError.noPhotoPermission }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
        }
    }
}
