import CoreImage

/// Análisis rápido de la foto para las acciones automáticas y los presets adaptativos.
enum AutoAnalysis {
    struct Stats: Equatable {
        var median = 0.45          // luminosidad mediana (0...1, en gamma)
        var p1 = 0.0               // negro (percentil 1)
        var p99 = 1.0              // blanco (percentil 99)
        var clippedHighlights = 0.0 // fracción de píxeles casi blancos
        var crushedShadows = 0.0    // fracción de píxeles casi negros
        var meanR = 0.5, meanG = 0.5, meanB = 0.5   // medios tonos
        var saturation = 0.3
    }

    struct Action: Identifiable, Equatable {
        let id: String
        var changes: [String: Double]
        var title: String { L("auto.\(id).title") }
        var detail: String { L("auto.\(id).detail") }
    }

    static func stats(of image: CIImage, context: CIContext) -> Stats? {
        let ext = image.extent
        guard ext.width > 1, ext.height > 1 else { return nil }
        let s = 128.0 / Double(max(ext.width, ext.height))
        let small = image.transformed(by: CGAffineTransform(scaleX: s, y: s))
        guard let cg = context.createCGImage(small, from: small.extent),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? stats(rgba: px, count: w * h) : nil
    }

    static func stats(rgba px: [UInt8], count n: Int) -> Stats? {
        guard n > 0, px.count >= n * 4 else { return nil }
        var hist = [Int](repeating: 0, count: 256)
        var sumR = 0.0, sumG = 0.0, sumB = 0.0, mid = 0.0, sat = 0.0
        var highs = 0, lows = 0
        for i in 0..<n {
            let r = Double(px[i * 4]) / 255, g = Double(px[i * 4 + 1]) / 255, b = Double(px[i * 4 + 2]) / 255
            let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
            hist[min(Int(l * 255), 255)] += 1
            if l > 0.97 { highs += 1 }
            if l < 0.06 { lows += 1 }
            let mx = max(r, g, b), mn = min(r, g, b)
            sat += mx > 0 ? (mx - mn) / mx : 0
            if l > 0.25 && l < 0.75 { sumR += r; sumG += g; sumB += b; mid += 1 }
        }
        func percentile(_ q: Double) -> Double {
            let target = Int(Double(n) * q)
            var acc = 0
            for (v, c) in hist.enumerated() {
                acc += c
                if acc >= target { return Double(v) / 255 }
            }
            return 1
        }
        var st = Stats()
        st.median = percentile(0.5)
        st.p1 = percentile(0.01)
        st.p99 = percentile(0.99)
        st.clippedHighlights = Double(highs) / Double(n)
        st.crushedShadows = Double(lows) / Double(n)
        st.saturation = sat / Double(n)
        if mid > 0 { st.meanR = sumR / mid; st.meanG = sumG / mid; st.meanB = sumB / mid }
        return st
    }

    private static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(max(x, lo), hi) }

    /// Cuatro sugerencias con los valores que propone el análisis.
    static func actions(for st: Stats) -> [Action] {
        // Exposición: acerca la mediana a un tono medio agradable.
        let target = 0.46
        let ev = log2(pow(target, 2.2) / pow(max(st.median, 0.02), 2.2))
        let exposure = clamp(ev * 0.8, -1.2, 1.2)
        var balance: [String: Double] = [P.exposure: exposure]
        if st.p99 < 0.96 { balance[P.whites] = clamp((0.98 - st.p99) * 2.5, 0, 0.5) }
        if st.p1 > 0.05 { balance[P.blacks] = -clamp(st.p1 * 3, 0, 0.5) }
        let range = st.p99 - st.p1
        if range < 0.85 { balance[P.contrast] = clamp((0.85 - range) * 0.8, 0, 0.35) }

        var recover: [String: Double] = [:]
        if st.clippedHighlights > 0.01 { recover[P.highlights] = -clamp(0.3 + st.clippedHighlights * 8, 0.3, 0.8) }
        if st.crushedShadows > 0.08 { recover[P.shadows] = clamp(0.25 + st.crushedShadows * 2, 0.25, 0.7) }
        recover[P.toneFusion] = clamp(0.25 + st.clippedHighlights * 4 + st.crushedShadows, 0.25, 0.6)

        var color: [String: Double] = [:]
        // Gris medio: si hay más azul que rojo la foto es fría (se sube la temperatura), y al revés.
        color[P.temp] = clamp((st.meanB - st.meanR) * 1.4, -0.4, 0.4)
        color[P.tint] = clamp(-((st.meanR + st.meanB) / 2 - st.meanG) * 1.6, -0.3, 0.3)
        if st.saturation < 0.35 { color[P.vibrance] = clamp((0.35 - st.saturation) * 1.6, 0, 0.45) }

        var all = balance
        for (k, v) in recover { all[k] = v }
        for (k, v) in color { all[k] = v }

        return [
            Action(id: "all", changes: all),
            Action(id: "balance", changes: balance),
            Action(id: "recover", changes: recover),
            Action(id: "color", changes: color)
        ]
    }

    /// Correcciones que adaptan un preset a esta foto: exposición y balance de color relativos.
    static func adaptiveDelta(for st: Stats) -> [String: Double] {
        let acts = actions(for: st)
        var d: [String: Double] = [:]
        if let balance = acts.first(where: { $0.id == "balance" })?.changes, let e = balance[P.exposure] { d[P.exposure] = e * 0.7 }
        if let color = acts.first(where: { $0.id == "color" })?.changes {
            if let t = color[P.temp] { d[P.temp] = t * 0.6 }
            if let t = color[P.tint] { d[P.tint] = t * 0.6 }
        }
        return d
    }
}
