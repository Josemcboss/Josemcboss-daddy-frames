import Foundation

/// Toda la parte de color/tono se hornea en una LUT 3D (33³) calculada en CPU.
/// Orden: temperatura/tinte → niveles → luces/sombras → contraste → fade → curvas →
/// saturación → mezclador HSL → color grading → calibración.
enum ColorLUT {
    static let size = 33
    private static let centers: [Float] = [0, 30, 60, 120, 180, 240, 275, 320]

    static func build(_ p: DevelopParams) -> Data {
        let n = size
        let k = Constants(p)
        var out = [Float](repeating: 0, count: n * n * n * 4)
        var idx = 0
        let inv = 1 / Float(n - 1)
        for bi in 0..<n {
            for gi in 0..<n {
                for ri in 0..<n {
                    let c = k.apply(SIMD3<Float>(Float(ri) * inv, Float(gi) * inv, Float(bi) * inv))
                    out[idx] = c.x
                    out[idx + 1] = c.y
                    out[idx + 2] = c.z
                    out[idx + 3] = 1
                    idx += 4
                }
            }
        }
        return out.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    private struct Constants {
        let gain: SIMD3<Float>
        let blackPoint: Float, whitePoint: Float
        let shadows: Float, highlights: Float
        let contrast: Float, fade: Float
        let master: [Float], curveR: [Float], curveG: [Float], curveB: [Float]
        let useCurves: Bool
        let saturation: Float, vibrance: Float
        let hueShift: [Float], satShift: [Float], lumShift: [Float]
        let useHSL: Bool
        let gradeTint: [SIMD3<Float>], gradeSat: [Float], gradeLum: [Float]
        let useGrade: Bool
        let calMatrix: [SIMD3<Float>] // filas
        let calShadowTint: Float
        let useCal: Bool

        init(_ p: DevelopParams) {
            let t = Float(p[P.temp]), ti = Float(p[P.tint])
            gain = SIMD3<Float>(1 + 0.18 * t + 0.04 * ti, 1 - 0.15 * ti, 1 - 0.22 * t + 0.04 * ti)
            let dehaze = Float(p[P.dehaze])
            blackPoint = -Float(p[P.blacks]) * 0.08 + dehaze * 0.05
            whitePoint = 1 - Float(p[P.whites]) * 0.10
            shadows = Float(p[P.shadows])
            highlights = Float(p[P.highlights])
            contrast = min(max(Float(p[P.contrast]) + dehaze * 0.25, -1), 1)
            fade = Float(p[P.fade])

            useCurves = ["rgb", "r", "g", "b"].contains { p.curve($0) != CurveMath.identity }
            master = CurveMath.table(p.curve("rgb"))
            curveR = CurveMath.table(p.curve("r"))
            curveG = CurveMath.table(p.curve("g"))
            curveB = CurveMath.table(p.curve("b"))
            saturation = Float(p[P.saturation]) + dehaze * 0.12
            vibrance = Float(p[P.vibrance])

            var hs = [Float](), ss = [Float](), ls = [Float]()
            var any = false
            for band in P.bands {
                let h = Float(p[P.hsl(band, "h")]), s = Float(p[P.hsl(band, "s")]), l = Float(p[P.hsl(band, "l")])
                hs.append(h); ss.append(s); ls.append(l)
                if h != 0 || s != 0 || l != 0 { any = true }
            }
            hueShift = hs; satShift = ss; lumShift = ls; useHSL = any

            var tints = [SIMD3<Float>](), sats = [Float](), lums = [Float]()
            var anyG = false
            for z in ["s", "m", "h"] {
                let hue = Float(p[P.grade(z, "hue")]), sat = Float(p[P.grade(z, "sat")]), lum = Float(p[P.grade(z, "lum")])
                let rgb = ColorLUT.hslToRGB(hue, 1, 0.5)
                let l = 0.2126 * rgb.x + 0.7152 * rgb.y + 0.0722 * rgb.z
                tints.append(rgb - SIMD3<Float>(repeating: l))
                sats.append(sat); lums.append(lum)
                if sat != 0 || lum != 0 { anyG = true }
            }
            gradeTint = tints; gradeSat = sats; gradeLum = lums; useGrade = anyG

            let rh = Float(p[P.cal("r", "hue")]), rs = Float(p[P.cal("r", "sat")])
            let gh = Float(p[P.cal("g", "hue")]), gs = Float(p[P.cal("g", "sat")])
            let bh = Float(p[P.cal("b", "hue")]), bs = Float(p[P.cal("b", "sat")])
            // Columnas = primarios; filas = salida R, G, B.
            let m00 = 1 + 0.3 * rs, m10 = max(rh, 0) * 0.3, m20 = max(-rh, 0) * 0.3
            let m11 = 1 + 0.3 * gs, m01 = max(gh, 0) * 0.3, m21 = max(-gh, 0) * 0.3
            let m22 = 1 + 0.3 * bs, m02 = max(bh, 0) * 0.3, m12 = max(-bh, 0) * 0.3
            calMatrix = [SIMD3<Float>(m00, m01, m02), SIMD3<Float>(m10, m11, m12), SIMD3<Float>(m20, m21, m22)]
            calShadowTint = Float(p[P.calShadowTint])
            useCal = rh != 0 || rs != 0 || gh != 0 || gs != 0 || bh != 0 || bs != 0 || calShadowTint != 0
        }

        @inline(__always) private func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
            let t = min(max((x - a) / (b - a), 0), 1)
            return t * t * (3 - 2 * t)
        }

        func apply(_ input: SIMD3<Float>) -> SIMD3<Float> {
            var c = input * gain

            // Niveles
            let range = max(whitePoint - blackPoint, 0.2)
            c = (c - SIMD3<Float>(repeating: blackPoint)) / range

            // Sombras / altas luces ponderadas por luminancia
            if shadows != 0 || highlights != 0 {
                let l = min(max(0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z, 0), 1)
                let wS = 1 - smooth(0, 0.55, l)
                let wH = smooth(0.45, 1, l)
                c += SIMD3<Float>(repeating: shadows * 0.28 * wS + highlights * 0.28 * wH)
            }

            // Contraste
            if contrast != 0 {
                for i in 0..<3 {
                    let x = min(max(c[i], 0), 1)
                    if contrast > 0 {
                        let s = x * x * (3 - 2 * x)
                        c[i] = x + contrast * (s - x)
                    } else {
                        c[i] = 0.5 + (x - 0.5) * (1 + contrast)
                    }
                }
            }

            // Fade
            if fade != 0 {
                c = c * (1 - fade * 0.15) + SIMD3<Float>(repeating: fade * 0.10)
            }

            c = clamp01(c)

            // Curvas
            if useCurves {
                c = SIMD3<Float>(CurveMath.eval(master, c.x), CurveMath.eval(master, c.y), CurveMath.eval(master, c.z))
                c = SIMD3<Float>(CurveMath.eval(curveR, c.x), CurveMath.eval(curveG, c.y), CurveMath.eval(curveB, c.z))
            }

            // Saturación global
            if saturation != 0 {
                let l = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
                c = SIMD3<Float>(repeating: l) + (c - SIMD3<Float>(repeating: l)) * (1 + saturation)
                c = clamp01(c)
            }

            // Vibrance: sube más los colores poco saturados
            if vibrance != 0 {
                let mx = max(c.x, max(c.y, c.z)), mn = min(c.x, min(c.y, c.z))
                let amount = vibrance * (1 - min(max(mx - mn, 0), 1))
                let l = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
                c = clamp01(SIMD3<Float>(repeating: l) + (c - SIMD3<Float>(repeating: l)) * (1 + amount))
            }

            // Mezclador HSL
            if useHSL {
                var hsl = ColorLUT.rgbToHSL(c)
                let k = min(1, hsl.y * 2.5)
                if k > 0 {
                    let hd = hsl.x * 360
                    var i = 7
                    for j in 0..<8 where hd >= ColorLUT.centers[j] { i = j }
                    let next = (i + 1) % 8
                    let c0 = ColorLUT.centers[i]
                    var c1 = ColorLUT.centers[next]
                    if next == 0 { c1 += 360 }
                    let t = min(max((hd - c0) / (c1 - c0), 0), 1)
                    let w1 = t * t * (3 - 2 * t)
                    let w0 = 1 - w1
                    let dh = w0 * hueShift[i] + w1 * hueShift[next]
                    let ds = w0 * satShift[i] + w1 * satShift[next]
                    let dl = w0 * lumShift[i] + w1 * lumShift[next]
                    var h = hsl.x + dh * 30 / 360 * k
                    h -= floor(h)
                    hsl.x = h
                    hsl.y = min(max(hsl.y * (1 + ds * k), 0), 1)
                    hsl.z = min(max(hsl.z + dl * 0.25 * k, 0), 1)
                    c = ColorLUT.hslToRGB(hsl.x, hsl.y, hsl.z)
                }
            }

            // Color grading (sombras / medios / altas)
            if useGrade {
                let l = min(max(0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z, 0), 1)
                let wS = 1 - smooth(0.0, 0.5, l)
                let wH = smooth(0.5, 1.0, l)
                let wM = max(0, 1 - wS - wH)
                let w = [wS, wM, wH]
                for z in 0..<3 {
                    c += gradeTint[z] * (gradeSat[z] * w[z] * 0.6)
                    c += SIMD3<Float>(repeating: gradeLum[z] * w[z] * 0.2)
                }
                c = clamp01(c)
            }

            // Calibración
            if useCal {
                let m = calMatrix
                let r = m[0].x * c.x + m[0].y * c.y + m[0].z * c.z
                let g = m[1].x * c.x + m[1].y * c.y + m[1].z * c.z
                let b = m[2].x * c.x + m[2].y * c.y + m[2].z * c.z
                c = SIMD3<Float>(r, g, b)
                if calShadowTint != 0 {
                    let l = min(max(0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z, 0), 1)
                    c.y -= calShadowTint * 0.06 * (1 - l)
                }
                c = clamp01(c)
            }
            return c
        }

        @inline(__always) private func clamp01(_ c: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3<Float>(min(max(c.x, 0), 1), min(max(c.y, 0), 1), min(max(c.z, 0), 1))
        }
    }

    // MARK: - HSL

    static func rgbToHSL(_ c: SIMD3<Float>) -> SIMD3<Float> {
        let mx = max(c.x, max(c.y, c.z))
        let mn = min(c.x, min(c.y, c.z))
        let l = (mx + mn) / 2
        var h: Float = 0
        var s: Float = 0
        let d = mx - mn
        if d > 1e-6 {
            s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
            if mx == c.x {
                h = (c.y - c.z) / d + (c.y < c.z ? 6 : 0)
            } else if mx == c.y {
                h = (c.z - c.x) / d + 2
            } else {
                h = (c.x - c.y) / d + 4
            }
            h /= 6
        }
        return SIMD3<Float>(h, s, l)
    }

    static func hslToRGB(_ h: Float, _ s: Float, _ l: Float) -> SIMD3<Float> {
        if s <= 0 { return SIMD3<Float>(repeating: l) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        return SIMD3<Float>(hue(p, q, h + 1.0 / 3.0), hue(p, q, h), hue(p, q, h - 1.0 / 3.0))
    }

    private static func hue(_ p: Float, _ q: Float, _ tIn: Float) -> Float {
        var t = tIn
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1.0 / 6.0 { return p + (q - p) * 6 * t }
        if t < 0.5 { return q }
        if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6 }
        return p
    }
}
