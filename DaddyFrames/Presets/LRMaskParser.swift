import Foundation

/// Lee las correcciones locales de un preset de Lightroom (degradados, radiales y máscaras de sujeto,
/// cielo o fondo) y las convierte en nuestras máscaras. Los pinceles, rangos y profundidad no se aplican.
final class LRMaskParser: NSObject, XMLParserDelegate {
    struct Result {
        var masks: [LocalMask] = []
        var unsupported = 0
    }

    private enum Mode { case none, group, gradient, circular, paint }

    private var mode = Mode.none
    private var modeDepth = 0
    private var depth = 0
    private var result = Result()

    // Corrección nueva (MaskGroupBasedCorrections)
    private var corrDepth: Int?
    private var corrValues: [String: Double] = [:]
    private var corrName = ""
    private var corrAmount = 1.0
    private var corrMasks: [[String: String]] = []
    private var maskDepth: Int?

    static func parse(_ data: Data) -> Result {
        let parser = XMLParser(data: data)
        let handler = LRMaskParser()
        parser.delegate = handler
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        _ = parser.parse()
        return handler.result
    }

    // MARK: Valores

    static func localValues(_ a: [String: String]) -> [String: Double] {
        var out: [String: Double] = [:]
        func num(_ keys: [String]) -> Double? {
            for k in keys { if let s = a["crs:" + k], let v = Double(s.trimmingCharacters(in: .whitespaces)) { return v } }
            return nil
        }
        func clamp(_ x: Double, _ lo: Double = -1, _ hi: Double = 1) -> Double { min(max(x, lo), hi) }
        if let v = num(["LocalExposure2012", "LocalExposure"]) { out[P.exposure] = clamp(v * CRSMapper.exposureScale, -2, 2) }
        if let v = num(["LocalContrast2012", "LocalContrast"]) { out[P.contrast] = clamp(v) }
        if let v = num(["LocalHighlights2012", "LocalHighlights"]) { out[P.highlights] = clamp(v) }
        if let v = num(["LocalShadows2012", "LocalShadows"]) { out[P.shadows] = clamp(v) }
        if let v = num(["LocalWhites2012"]) { out[P.whites] = clamp(v) }
        if let v = num(["LocalBlacks2012"]) { out[P.blacks] = clamp(v) }
        if let v = num(["LocalClarity2012", "LocalClarity"]) { out[P.clarity] = clamp(v) }
        if let v = num(["LocalTexture"]) { out[P.texture] = clamp(v) }
        if let v = num(["LocalSaturation"]) { out[P.saturation] = clamp(v) }
        if let v = num(["LocalTemperature"]) { out[P.temp] = clamp(v * CRSMapper.temperatureScale) }
        if let v = num(["LocalTint"]) { out[P.tint] = clamp(v) }
        if let v = num(["LocalSharpness"]), v > 0 { out[P.sharpness] = clamp(v, 0, 1) }
        if let v = num(["LocalDehaze"]) { out[P.dehaze] = clamp(v) }
        if let v = num(["LocalLuminanceNoise"]), v > 0 { out[P.noiseReduction] = clamp(v, 0, 1) }
        return out.filter { abs($0.value) > 1e-9 }
    }

    private static func n(_ a: [String: String], _ key: String) -> Double? {
        a["crs:" + key].flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    }

    // MARK: Máscaras

    private func linear(_ a: [String: String], values: [String: Double], amount: Double) -> LocalMask? {
        guard let zx = Self.n(a, "ZeroX"), let zy = Self.n(a, "ZeroY"),
              let fx = Self.n(a, "FullX"), let fy = Self.n(a, "FullY") else { return nil }
        var m = LocalMask(id: "m\(result.masks.count)", kind: .linear)
        m.geo = [fx, fy, zx, zy]
        m.values = values
        m.density = min(max(amount, 0), 1)
        return m
    }

    private func radial(_ a: [String: String], values: [String: Double], amount: Double) -> LocalMask? {
        guard let top = Self.n(a, "Top"), let left = Self.n(a, "Left"),
              let bottom = Self.n(a, "Bottom"), let right = Self.n(a, "Right") else { return nil }
        var m = LocalMask(id: "m\(result.masks.count)", kind: .radial)
        let angle = (Self.n(a, "Angle") ?? 0) * .pi / 180
        m.geo = [(left + right) / 2, (top + bottom) / 2, max((right - left) / 2, 0.01), max((bottom - top) / 2, 0.01), angle]
        m.feather = min(max((Self.n(a, "Feather") ?? 50) / 100, 0.02), 1)
        m.invert = a["crs:Flipped"]?.lowercased() == "true"
        m.values = values
        m.density = min(max(amount, 0), 1)
        return m
    }

    private func image(_ a: [String: String], name: String, values: [String: Double], amount: Double) -> LocalMask? {
        let hint = (a["crs:MaskName"] ?? name).lowercased()
        var kind = MaskKind.subject
        if hint.contains("sky") || hint.contains("cielo") { kind = .sky }
        else if hint.contains("background") || hint.contains("fondo") { kind = .background }
        else if hint.contains("subject") || hint.contains("sujeto") || hint.contains("person") { kind = .subject }
        else {
            switch Int(a["crs:MaskSubType"] ?? "") ?? 0 {
            case 1: kind = .sky
            case 2: kind = .background
            default: kind = .subject
            }
        }
        var m = LocalMask(id: "m\(result.masks.count)", kind: kind)
        m.feather = 0.15
        m.invert = a["crs:MaskInverted"]?.lowercased() == "true"
        m.values = values
        m.density = min(max(amount, 0), 1)
        return m
    }

    private func finishCorrection() {
        for spec in corrMasks {
            let what = spec["crs:What"] ?? ""
            var made: LocalMask?
            switch what {
            case "Mask/Gradient": made = linear(spec, values: corrValues, amount: corrAmount)
            case "Mask/CircularGradient": made = radial(spec, values: corrValues, amount: corrAmount)
            case "Mask/Image": made = image(spec, name: corrName, values: corrValues, amount: corrAmount)
            default: made = nil
            }
            if let made, made.hasAdjustments { result.masks.append(made) } else { result.unsupported += 1 }
        }
        corrDepth = nil
        corrMasks = []
        corrValues = [:]
    }

    // MARK: XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        depth += 1
        if mode == .none {
            switch elementName {
            case "crs:MaskGroupBasedCorrections": mode = .group; modeDepth = depth
            case "crs:GradientBasedCorrections": mode = .gradient; modeDepth = depth
            case "crs:CircularGradientBasedCorrections": mode = .circular; modeDepth = depth
            case "crs:PaintBasedCorrections": mode = .paint; modeDepth = depth
            default: break
            }
            return
        }
        guard elementName == "rdf:Description" else { return }
        switch mode {
        case .gradient:
            if let m = linear(a, values: Self.localValues(a), amount: Self.n(a, "CorrectionAmount") ?? 1), m.hasAdjustments {
                result.masks.append(m)
            }
        case .circular:
            if let m = radial(a, values: Self.localValues(a), amount: Self.n(a, "CorrectionAmount") ?? 1), m.hasAdjustments {
                result.masks.append(m)
            }
        case .paint:
            result.unsupported += 1
        case .group:
            let what = a["crs:What"] ?? ""
            if what == "Correction" {
                corrDepth = depth
                corrValues = Self.localValues(a)
                corrName = a["crs:CorrectionName"] ?? ""
                corrAmount = Self.n(a, "CorrectionAmount") ?? 1
                corrMasks = []
            } else if what.hasPrefix("Mask/"), corrDepth != nil, maskDepth == nil {
                maskDepth = depth
                corrMasks.append(a)
            }
        case .none:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if mode == .group, elementName == "rdf:Description" {
            if maskDepth == depth { maskDepth = nil }
            if corrDepth == depth { finishCorrection() }
        }
        if mode != .none, depth == modeDepth { mode = .none }
        depth -= 1
    }
}
