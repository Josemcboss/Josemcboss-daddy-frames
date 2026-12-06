import Foundation

struct MappedPreset {
    var values: [String: Double] = [:]
    var curves: [String: [CurvePoint]] = [:]
    var warnings: [String] = []
    var masks: [LocalMask] = []

    var hasContent: Bool { !values.isEmpty || !curves.isEmpty || !masks.isEmpty }
}

/// Convierte los atributos crs: de Lightroom/Camera Raw a los parámetros de nuestro motor.
enum CRSMapper {
    static let adobeProfileWarning = "Este preset usa un perfil de Adobe; el resultado es aproximado."
    static let localWarning = "Este preset incluye ajustes locales (pincel, rango o profundidad) que no se aplican."
    static let maskApproxWarning = "Las máscaras de este preset se aplican de forma aproximada."
    static let gradingWarning = "La mezcla y el balance del color grading no se replican; el resultado puede variar un poco."

    static let grainScale = 0.005
    /// Calibración medida contra Lightroom (misma foto, mismo preset): con la misma cifra, la exposición
    /// y la temperatura de Lightroom se ven unas 2.5 veces más fuertes que en nuestro motor.
    static let exposureScale = 2.5
    static let temperatureScale = 2.5

    private static func clamp(_ x: Double, _ lo: Double = -1, _ hi: Double = 1) -> Double { min(max(x, lo), hi) }

    static func map(_ raw: RawPreset) -> MappedPreset {
        var out = MappedPreset()

        func put(_ key: String, _ crs: [String], scale: Double, lo: Double = -1, hi: Double = 1) {
            for k in crs {
                if let x = raw.num(k) {
                    out.values[key] = clamp(x * scale, lo, hi)
                    return
                }
            }
        }

        // Básicos
        put(P.exposure, ["Exposure2012", "Exposure"], scale: exposureScale, lo: -2, hi: 2)
        put(P.contrast, ["Contrast2012", "Contrast"], scale: 0.01)
        put(P.highlights, ["Highlights2012"], scale: 0.01)
        put(P.shadows, ["Shadows2012"], scale: 0.01)
        put(P.whites, ["Whites2012"], scale: 0.01)
        put(P.blacks, ["Blacks2012"], scale: 0.01)
        put(P.texture, ["Texture"], scale: 0.01)
        put(P.clarity, ["Clarity2012", "Clarity"], scale: 0.01)
        put(P.dehaze, ["Dehaze"], scale: 0.01)
        put(P.vibrance, ["Vibrance"], scale: 0.01)
        put(P.saturation, ["Saturation"], scale: 0.01)

        // Balance de blancos: solo lo relativo. La temperatura absoluta es la de la foto original
        // (los presets .dng la traen), no una intención del preset, así que se ignora.
        if let t = raw.num("IncrementalTemperature") { out.values[P.temp] = clamp(t / 100 * temperatureScale) }
        if let t = raw.num("IncrementalTint") { out.values[P.tint] = clamp(t / 100) }

        if raw.flag("ConvertToGrayscale") { out.values[P.saturation] = -1 }

        // Curvas
        let curveKeys = [("ToneCurvePV2012", "rgb"), ("ToneCurvePV2012Red", "r"),
                         ("ToneCurvePV2012Green", "g"), ("ToneCurvePV2012Blue", "b")]
        for (crsKey, channel) in curveKeys {
            if let list = raw.lists[crsKey], let pts = curvePoints(list) { out.curves[channel] = pts }
        }
        applyParametric(raw, &out)

        // HSL
        let bandNames = ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta"]
        for (i, name) in bandNames.enumerated() {
            let band = P.bands[i]
            put(P.hsl(band, "h"), ["HueAdjustment\(name)"], scale: 0.01)
            put(P.hsl(band, "s"), ["SaturationAdjustment\(name)"], scale: 0.01)
            put(P.hsl(band, "l"), ["LuminanceAdjustment\(name)"], scale: 0.01)
        }

        mapGrading(raw, &out)

        // Efectos
        // Nuestro grano es más fuerte que el de Lightroom: 100 de Lightroom equivale a 0.5 aquí.
        put(P.grainAmount, ["GrainAmount"], scale: grainScale, lo: 0, hi: 0.5)
        put(P.grainSize, ["GrainSize"], scale: 0.01, lo: 0, hi: 1)
        if let v = raw.num("PostCropVignetteAmount") { out.values[P.vignette] = clamp(-v / 100, 0, 1) }
        put(P.sharpness, ["Sharpness"], scale: 1.0 / 150, lo: 0, hi: 1)
        put(P.noiseReduction, ["LuminanceSmoothing"], scale: 0.01, lo: 0, hi: 1)

        // Calibración
        for (crs, p) in [("Red", "r"), ("Green", "g"), ("Blue", "b")] {
            put(P.cal(p, "hue"), ["\(crs)Hue"], scale: 0.01)
            put(P.cal(p, "sat"), ["\(crs)Saturation"], scale: 0.01)
        }
        put(P.calShadowTint, ["ShadowTint"], scale: 0.01)

        // Extensiones propias (exportadas por Daddy Frames con efectos)
        let extras: [(String, String)] = [
            ("df:Fade", P.fade), ("df:ToneFusion", P.toneFusion), ("df:Halation", P.halation), ("df:Glow", P.glow),
            ("df:LeakAmount", P.leakAmount), ("df:LeakVariant", P.leakVariant), ("df:Scratches", P.scratches),
            ("df:Dust", P.dust), ("df:Motion", P.motion)
        ]
        for (key, param) in extras {
            if let x = raw.num(key) { out.values[param] = x }
        }

        // Avisos
        let profile = raw.scalars["CameraProfile"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let hasTable = raw.scalars.keys.contains { $0.hasPrefix("Table_") || $0.hasPrefix("RGBTable") || $0.hasPrefix("LookTable") }
        if raw.usesAdobeProfile || hasTable || raw.scalars["ProfileName"] != nil
            || (!profile.isEmpty && !["Adobe Standard", "Embedded"].contains(profile)) {
            out.warnings.append(adobeProfileWarning)
        }
        out.masks = raw.localMasks.map { mask in
            var m = mask
            for (k, v) in m.values { m.values[k] = clamp(v, -2, 2) }
            return m
        }
        if raw.hasLocalAdjustments {
            if raw.unsupportedLocal > 0 || out.masks.isEmpty { out.warnings.append(localWarning) }
            else { out.warnings.append(maskApproxWarning) }
        }
        return out
    }

    // MARK: Curvas

    private static func curvePoints(_ list: [String]) -> [CurvePoint]? {
        var pts: [CurvePoint] = []
        for item in list {
            let nums = item.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard nums.count == 2 else { continue }
            pts.append(CurvePoint(x: clamp(nums[0] / 255, 0, 1), y: clamp(nums[1] / 255, 0, 1)))
        }
        guard pts.count >= 2 else { return nil }
        return pts.sorted { $0.x < $1.x }
    }

    /// La curva paramétrica (sombras/oscuros/claros/altas luces) se aproxima sumándola a la curva RGB.
    private static func applyParametric(_ raw: RawPreset, _ out: inout MappedPreset) {
        let shadows = raw.num("ParametricShadows") ?? 0
        let darks = raw.num("ParametricDarks") ?? 0
        let lights = raw.num("ParametricLights") ?? 0
        let highlights = raw.num("ParametricHighlights") ?? 0
        guard shadows != 0 || darks != 0 || lights != 0 || highlights != 0 else { return }

        let s1 = (raw.num("ParametricShadowSplit") ?? 25) / 100
        let s2 = (raw.num("ParametricMidtoneSplit") ?? 50) / 100
        let s3 = (raw.num("ParametricHighlightSplit") ?? 75) / 100
        let regions: [(Double, Double, Double)] = [(0, s1, shadows), (s1, s2, darks), (s2, s3, lights), (s3, 1, highlights)]

        let base = out.curves["rgb"] ?? CurveMath.identity
        let table = CurveMath.table(base)
        var pts: [CurvePoint] = []
        for i in 0...10 {
            let x = Double(i) / 10
            var offset = 0.0
            for (a, b, value) in regions where x > a && x < b && b > a {
                offset += value / 100 * 0.12 * sin(Double.pi * (x - a) / (b - a))
            }
            let y = Double(CurveMath.eval(table, Float(x))) + offset
            pts.append(CurvePoint(x: x, y: clamp(y, 0, 1)))
        }
        out.curves["rgb"] = pts
    }

    // MARK: Color grading

    private static func mapGrading(_ raw: RawPreset, _ out: inout MappedPreset) {
        let zones: [(zone: String, hue: [String], sat: [String], lum: [String])] = [
            ("s", ["ColorGradeShadowHue", "SplitToningShadowHue"],
                  ["ColorGradeShadowSat", "SplitToningShadowSaturation"], ["ColorGradeShadowLum"]),
            ("m", ["ColorGradeMidtoneHue"], ["ColorGradeMidtoneSat"], ["ColorGradeMidtoneLum"]),
            ("h", ["ColorGradeHighlightHue", "SplitToningHighlightHue"],
                  ["ColorGradeHighlightSat", "SplitToningHighlightSaturation"], ["ColorGradeHighlightLum"])
        ]
        func first(_ keys: [String]) -> Double? {
            for k in keys { if let x = raw.num(k) { return x } }
            return nil
        }
        let gHue = raw.num("ColorGradeGlobalHue"), gSat = raw.num("ColorGradeGlobalSat") ?? 0
        let gLum = raw.num("ColorGradeGlobalLum") ?? 0

        for z in zones {
            var hue = first(z.hue)
            var sat = first(z.sat)
            var lum = first(z.lum)
            if let gHue, gSat > 0, (sat ?? 0) == 0 {
                hue = gHue
                sat = gSat
            }
            if gLum != 0 { lum = (lum ?? 0) + gLum }
            if let hue { out.values[P.grade(z.zone, "hue")] = clamp(hue / 360, 0, 1) }
            if let sat { out.values[P.grade(z.zone, "sat")] = clamp(sat / 100, 0, 1) }
            if let lum { out.values[P.grade(z.zone, "lum")] = clamp(lum / 100) }
        }

        let blending = raw.num("ColorGradeBlending") ?? 50
        let balance = raw.num("ColorGradeBalance") ?? raw.num("SplitToningBalance") ?? 0
        let usesGrading = ["s", "m", "h"].contains { (out.values[P.grade($0, "sat")] ?? 0) > 0 }
        if usesGrading && (blending != 50 || balance != 0) { out.warnings.append(gradingWarning) }
    }
}
