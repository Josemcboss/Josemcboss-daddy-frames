import Foundation

/// Exporta parámetros como .xmp compatible con Lightroom / Camera Raw.
enum XMPExporter {
    /// `includeExtras`: añade nuestros efectos (halación, light leaks, polvo...) en un espacio de nombres propio `df:`.
    /// Lightroom los ignora; Daddy Frames los recupera al importar.
    static func xmp(name: String, params: DevelopParams, includeExtras: Bool) -> String {
        var attrs: [(String, String)] = []
        func v(_ key: String) -> Double { params[key] }
        func signed(_ x: Double) -> String { x >= 0 ? "+\(Int(x.rounded()))" : "\(Int(x.rounded()))" }
        func add(_ crs: String, _ value: Double, scale: Double = 100) {
            if value != 0 { attrs.append((crs, signed(value * scale))) }
        }

        if v(P.exposure) != 0 { attrs.append(("Exposure2012", String(format: "%+.2f", v(P.exposure) / CRSMapper.exposureScale))) }
        add("Contrast2012", v(P.contrast))
        add("Highlights2012", v(P.highlights))
        add("Shadows2012", v(P.shadows))
        add("Whites2012", v(P.whites))
        add("Blacks2012", v(P.blacks))
        add("Texture", v(P.texture))
        add("Clarity2012", v(P.clarity))
        add("Dehaze", v(P.dehaze))
        add("Vibrance", v(P.vibrance))
        add("Saturation", v(P.saturation))
        add("IncrementalTemperature", v(P.temp) / CRSMapper.temperatureScale)
        add("IncrementalTint", v(P.tint))

        let bandNames = ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta"]
        for (i, n) in bandNames.enumerated() {
            let b = P.bands[i]
            add("HueAdjustment\(n)", v(P.hsl(b, "h")))
            add("SaturationAdjustment\(n)", v(P.hsl(b, "s")))
            add("LuminanceAdjustment\(n)", v(P.hsl(b, "l")))
        }

        // Color grading: sombras y altas luces usan las claves SplitToning, como Lightroom.
        func grade(_ zone: String, hue: String, sat: String, lum: String?) {
            let s = v(P.grade(zone, "sat"))
            if s != 0 {
                attrs.append((hue, String(Int((v(P.grade(zone, "hue")) * 360).rounded()))))
                attrs.append((sat, String(Int((s * 100).rounded()))))
            }
            if let lum { add(lum, v(P.grade(zone, "lum"))) }
        }
        grade("s", hue: "SplitToningShadowHue", sat: "SplitToningShadowSaturation", lum: "ColorGradeShadowLum")
        grade("m", hue: "ColorGradeMidtoneHue", sat: "ColorGradeMidtoneSat", lum: "ColorGradeMidtoneLum")
        grade("h", hue: "SplitToningHighlightHue", sat: "SplitToningHighlightSaturation", lum: "ColorGradeHighlightLum")

        if v(P.grainAmount) > 0 {
            attrs.append(("GrainAmount", String(Int(min(v(P.grainAmount) / CRSMapper.grainScale, 100).rounded()))))
            attrs.append(("GrainSize", String(Int((v(P.grainSize) * 100).rounded()))))
            attrs.append(("GrainFrequency", "50"))
        }
        if v(P.vignette) > 0 {
            attrs.append(("PostCropVignetteAmount", String(Int((-v(P.vignette) * 100).rounded()))))
            attrs.append(("PostCropVignetteMidpoint", "50"))
            attrs.append(("PostCropVignetteFeather", "50"))
            attrs.append(("PostCropVignetteRoundness", "0"))
            attrs.append(("PostCropVignetteStyle", "1"))
        }
        if v(P.sharpness) > 0 { attrs.append(("Sharpness", String(Int((v(P.sharpness) * 150).rounded())))) }
        if v(P.noiseReduction) > 0 { attrs.append(("LuminanceSmoothing", String(Int((v(P.noiseReduction) * 100).rounded())))) }

        for (crs, p) in [("Red", "r"), ("Green", "g"), ("Blue", "b")] {
            add("\(crs)Hue", v(P.cal(p, "hue")))
            add("\(crs)Saturation", v(P.cal(p, "sat")))
        }
        add("ShadowTint", v(P.calShadowTint))

        var extraAttrs: [(String, String)] = []
        if includeExtras {
            let extras: [(String, String)] = [
                ("df:Fade", P.fade), ("df:ToneFusion", P.toneFusion), ("df:Halation", P.halation), ("df:Glow", P.glow),
                ("df:LeakAmount", P.leakAmount), ("df:LeakVariant", P.leakVariant), ("df:Scratches", P.scratches),
                ("df:Dust", P.dust), ("df:Motion", P.motion)
            ]
            for (key, param) in extras where v(param) != 0 { extraAttrs.append((key, String(format: "%.4f", v(param)))) }
        }

        // Curvas. Sin extras, el fade se aproxima levantando los negros de la curva RGB.
        var curves: [(String, [CurvePoint])] = []
        var master = params.curve("rgb")
        if !includeExtras && v(P.fade) > 0 {
            let lift = v(P.fade) * 0.10
            var pts = master
            if let first = pts.first, first.x == 0 { pts[0] = CurvePoint(x: 0, y: max(first.y, lift)) }
            else { pts.insert(CurvePoint(x: 0, y: lift), at: 0) }
            master = pts
        }
        for (crs, pts) in [("ToneCurvePV2012", master), ("ToneCurvePV2012Red", params.curve("r")),
                           ("ToneCurvePV2012Green", params.curve("g")), ("ToneCurvePV2012Blue", params.curve("b"))]
        where pts != CurveMath.identity {
            curves.append((crs, pts))
        }

        let uuid = UUID().uuidString
        var x = "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n"
        x += "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\" x:xmptk=\"Daddy Frames\">\n"
        x += " <rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\n"
        x += "  <rdf:Description rdf:about=\"\"\n"
        x += "   xmlns:crs=\"http://ns.adobe.com/camera-raw-settings/1.0/\"\n"
        if includeExtras { x += "   xmlns:df=\"http://daddyframes.app/ns/1.0/\"\n" }
        x += "   crs:PresetType=\"Normal\"\n   crs:Cluster=\"\"\n   crs:UUID=\"\(uuid)\"\n"
        x += "   crs:SupportsAmount=\"True\"\n   crs:SupportsColor=\"True\"\n   crs:SupportsMonochrome=\"True\"\n"
        x += "   crs:SupportsHighDynamicRange=\"True\"\n   crs:SupportsNormalDynamicRange=\"True\"\n"
        x += "   crs:SupportsSceneReferred=\"True\"\n   crs:SupportsOutputReferred=\"True\"\n"
        x += "   crs:Version=\"15.4\"\n   crs:ProcessVersion=\"11.0\"\n   crs:HasSettings=\"True\""
        for (k, val) in attrs { x += "\n   crs:\(k)=\"\(val)\"" }
        for (k, val) in extraAttrs { x += "\n   \(k)=\"\(val)\"" }
        x += ">\n"
        let safe = escape(name)
        x += "   <crs:Name><rdf:Alt><rdf:li xml:lang=\"x-default\">\(safe)</rdf:li></rdf:Alt></crs:Name>\n"
        x += "   <crs:ShortName><rdf:Alt><rdf:li xml:lang=\"x-default\"/></rdf:Alt></crs:ShortName>\n"
        x += "   <crs:SortName><rdf:Alt><rdf:li xml:lang=\"x-default\"/></rdf:Alt></crs:SortName>\n"
        x += "   <crs:Group><rdf:Alt><rdf:li xml:lang=\"x-default\">Daddy Frames</rdf:li></rdf:Alt></crs:Group>\n"
        for (crs, pts) in curves {
            x += "   <crs:\(crs)>\n    <rdf:Seq>\n"
            for p in pts {
                x += "     <rdf:li>\(Int((p.x * 255).rounded())), \(Int((p.y * 255).rounded()))</rdf:li>\n"
            }
            x += "    </rdf:Seq>\n   </crs:\(crs)>\n"
        }
        x += "  </rdf:Description>\n </rdf:RDF>\n</x:xmpmeta>\n<?xpacket end=\"w\"?>\n"
        return x
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Escribe el .xmp en una carpeta temporal y devuelve su URL (para la hoja de compartir).
    static func write(name: String, params: DevelopParams, includeExtras: Bool) -> URL? {
        let safeName = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|")).joined(separator: "-")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(safeName.isEmpty ? "Preset" : safeName).xmp")
        do {
            try xmp(name: name, params: params, includeExtras: includeExtras).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { return nil }
    }
}
