import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

enum VideoCodec: String, CaseIterable, Identifiable, Codable {
    case h264, hevc, proRes
    var id: String { rawValue }
    var label: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        case .proRes: return "ProRes"
        }
    }
    var avCodec: AVVideoCodecType {
        switch self {
        case .h264: return .h264
        case .hevc: return .hevc
        case .proRes: return .proRes422
        }
    }
}

/// Ajustes de grabación. Se guardan en UserDefaults.
struct VideoSettings: Codable, Equatable {
    var height = 1080          // 1080 o 2160
    var fps = 30
    var codec = VideoCodec.hevc
    var pcmAudio = false       // false = AAC, true = PCM sin compresión
    var shutterAngle = 180.0   // grados (solo con exposición manual)
    var landscape = true       // 16:9 horizontal con el teléfono en vertical

    static let heights = [1080, 2160]
    static let fpsOptions = [24, 25, 30, 60]

    var width: Int { height == 2160 ? 3840 : 1920 }

    /// Tiempo de exposición según el ángulo de obturador: ángulo/360 × (1/fps).
    var shutterSeconds: Double { shutterAngle / 360 / Double(max(fps, 1)) }

    static func load() -> VideoSettings {
        guard let data = UserDefaults.standard.data(forKey: "videoSettings"),
              let s = try? JSONDecoder().decode(VideoSettings.self, from: data) else { return VideoSettings() }
        return s
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "videoSettings") }
    }

    /// 00:00:00:00 (horas, minutos, segundos, fotogramas)
    static func timecode(_ seconds: Double, fps: Int) -> String {
        let total = max(seconds, 0)
        let whole = Int(total)
        let frames = Int((total - Double(whole)) * Double(max(fps, 1)))
        return String(format: "%02d:%02d:%02d:%02d", whole / 3600, (whole / 60) % 60, whole % 60, min(frames, max(fps - 1, 0)))
    }
}

/// LUT 3D en formato .cube (Adobe/Resolve). Se aplica con Core Image, en vivo y en clips.
struct CubeLUT: Equatable {
    var name: String
    var size: Int
    var data: Data      // Float32 RGBA, rojo varía más rápido

    static func parse(_ text: String, name: String) -> CubeLUT? {
        var size = 0
        var values: [Float] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("LUT_3D_SIZE") {
                size = Int(line.split(separator: " ").last ?? "") ?? 0
                if size >= 2 { values.reserveCapacity(size * size * size * 4) }
                continue
            }
            if line.hasPrefix("LUT_1D_SIZE") { return nil }
            guard let first = line.first, first.isNumber || first == "-" || first == "." else { continue }
            let nums = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).compactMap { Float($0) }
            guard nums.count >= 3 else { continue }
            values.append(contentsOf: [nums[0], nums[1], nums[2], 1])
        }
        guard size >= 2, size <= 65, values.count == size * size * size * 4 else { return nil }
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        return CubeLUT(name: name, size: size, data: data)
    }

    func apply(to image: CIImage, amount: Double = 1) -> CIImage {
        let f = CIFilter.colorCubeWithColorSpace()
        f.inputImage = image
        f.cubeDimension = Float(size)
        f.cubeData = data
        f.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        guard let out = f.outputImage else { return image }
        if amount >= 0.999 { return out.cropped(to: image.extent) }
        // Mezcla con el original según la intensidad.
        let mix = CIFilter.dissolveTransition()
        mix.inputImage = image
        mix.targetImage = out
        mix.time = Float(min(max(amount, 0), 1))
        return (mix.outputImage ?? out).cropped(to: image.extent)
    }
}

/// LUTs importados, guardados en Documents/LUTs.
enum LUTStore {
    static var root: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LUTs", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func names() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return files.filter { $0.lowercased().hasSuffix(".cube") }
            .map { ($0 as NSString).deletingPathExtension }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    static func load(_ name: String) -> CubeLUT? {
        guard let text = try? String(contentsOf: root.appendingPathComponent("\(name).cube"), encoding: .utf8) else { return nil }
        return CubeLUT.parse(text, name: name)
    }

    /// Importa un .cube desde Archivos. Devuelve el nombre si es válido.
    static func importFile(_ url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        guard CubeLUT.parse(text, name: name) != nil else { return nil }
        do {
            try text.write(to: root.appendingPathComponent("\(name).cube"), atomically: true, encoding: .utf8)
            return name
        } catch { return nil }
    }

    static func delete(_ name: String) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent("\(name).cube"))
    }
}

struct MicOption: Identifiable, Equatable {
    let id: String
    let name: String
}

/// Lo que permite el iPhone en modo video con la lente actual.
struct VideoCaps: Equatable {
    var fpsByHeight: [Int: [Int]] = [1080: [24, 25, 30, 60]]
    var codecs: [VideoCodec] = [.h264, .hevc]
    var mics: [MicOption] = []
    var selectedMic: String?
    var hasAudio = false
    var minISO: Float = 25
    var maxISO: Float = 3200

    var heights: [Int] { fpsByHeight.keys.sorted() }
    func fps(for height: Int) -> [Int] { fpsByHeight[height] ?? [] }
}

/// Estado en vivo durante la grabación (se actualiza ~10 veces por segundo).
struct RecStatus: Equatable {
    var seconds = 0.0
    var level: Float = 0        // 0...1
    var battery = -1
    var freeGB = 0.0
}
