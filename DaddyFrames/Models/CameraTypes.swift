import AVFoundation
import CoreGraphics

/// Relaciones de aspecto (ancho / alto, en vertical).
enum FrameRatio: String, CaseIterable, Identifiable {
    case r34 = "3:4"
    case r45 = "4:5"
    case r11 = "1:1"
    case r916 = "9:16"

    var id: String { rawValue }

    var value: CGFloat {
        switch self {
        case .r34: return CGFloat(3) / CGFloat(4)
        case .r45: return CGFloat(4) / CGFloat(5)
        case .r11: return 1
        case .r916: return CGFloat(9) / CGFloat(16)
        }
    }
}

enum FlashSetting: String, CaseIterable {
    case off, auto, on

    var avMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: return .off
        case .auto: return .auto
        case .on: return .on
        }
    }

    var symbol: String {
        switch self {
        case .off: return "bolt.slash.fill"
        case .auto: return "bolt.badge.automatic.fill"
        case .on: return "bolt.fill"
        }
    }

    var next: FlashSetting {
        switch self {
        case .off: return .auto
        case .auto: return .on
        case .on: return .off
        }
    }
}

struct LensStop: Identifiable, Equatable {
    let label: String
    let displayZoom: CGFloat
    let deviceFactor: CGFloat
    var id: String { label }
}

struct CameraCapabilities {
    var position: AVCaptureDevice.Position = .back
    var lensStops: [LensStop] = []
    /// Factor de zoom del dispositivo que equivale a "1×".
    var baseFactor: CGFloat = 1
    var minZoom: CGFloat = 1
    var maxZoom: CGFloat = 1
    var minEV: Float = -2
    var maxEV: Float = 2
    var hasFlash = false
    var supportsRAW = false
    var supportsProRAW = false
    var minISO: Float = 25
    var maxISO: Float = 3200
    var minDuration: Double = 1.0 / 8000.0
    var maxDuration: Double = 1.0
}

enum CameraError: LocalizedError {
    case noPhotoPermission
    case captureFailed
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .noPhotoPermission: return "Sin permiso para guardar en Fotos. Actívalo en Ajustes."
        case .captureFailed: return "No se pudo tomar la foto."
        case .saveFailed: return "No se pudo guardar la foto."
        }
    }
}
