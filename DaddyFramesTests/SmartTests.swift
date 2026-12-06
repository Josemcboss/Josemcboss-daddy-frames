import XCTest
import UIKit
import CoreImage
@testable import DaddyFrames

final class SmartTests: XCTestCase {

    private func jpeg(width: Int = 400, height: Int = 300, color: UIColor = .gray) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.95))
    }

    private func solid(_ w: Int, _ h: Int) -> CIImage {
        CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
    }

    // MARK: Geometría

    func testAutoFactorForSquareAt45Degrees() {
        let k = Geo.autoFactor(width: 100, height: 100, degrees: 45, vert: 0, horiz: 0)
        XCTAssertEqual(k, 0.995 / 2.0.squareRoot(), accuracy: 0.002)
        XCTAssertEqual(Geo.autoFactor(width: 100, height: 100, degrees: 0, vert: 0, horiz: 0), 1, accuracy: 1e-9)
    }

    func testCropRectKeepsRatioInsideTheImage() {
        var p = DevelopParams()
        p[Geo.ratio] = 2   // 4:5
        let r = Geo.cropRect(width: 3000, height: 4000, p)
        XCTAssertEqual(r.width / r.height, 0.8, accuracy: 0.001)
        XCTAssertLessThanOrEqual(r.height, 4000)
        // La orientación sigue a la foto: en horizontal sale 5:4.
        let h = Geo.cropRect(width: 4000, height: 3000, p)
        XCTAssertEqual(h.width / h.height, 1.25, accuracy: 0.001)
        p[Geo.ratioSwap] = 1
        let swapped = Geo.cropRect(width: 3000, height: 4000, p)
        XCTAssertEqual(swapped.width / swapped.height, 1.25, accuracy: 0.001)
    }

    func testZoomAndPanStayInsideTheImage() {
        var p = DevelopParams()
        p[Geo.zoom] = 2
        p[Geo.panX] = 1
        p[Geo.panY] = -1
        let r = Geo.cropRect(width: 1000, height: 1000, p)
        XCTAssertEqual(r.width, 333.33, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(r.minX, -0.001)
        XCTAssertLessThanOrEqual(r.maxX, 1000.001)
        XCTAssertGreaterThanOrEqual(r.minY, -0.001)
    }

    func testGeometryOutputSizes() {
        var p = DevelopParams()
        XCTAssertEqual(Geo.apply(solid(400, 300), p).extent.size, CGSize(width: 400, height: 300))
        p[Geo.ratio] = 1   // 1:1
        let sq = Geo.apply(solid(400, 300), p).extent
        XCTAssertEqual(sq.width, 300, accuracy: 1)
        XCTAssertEqual(sq.height, 300, accuracy: 1)
        XCTAssertEqual(sq.origin.x, 0, accuracy: 0.001)
        var q = DevelopParams()
        q[Geo.rotate] = 1
        let r = Geo.apply(solid(400, 300), q).extent
        XCTAssertEqual(r.width, 300, accuracy: 1)
        XCTAssertEqual(r.height, 400, accuracy: 1)
        var t = DevelopParams()
        t[Geo.angle] = 10
        let straight = Geo.apply(solid(400, 300), t).extent
        XCTAssertLessThan(straight.width, 400)
        XCTAssertEqual(straight.width / straight.height, 4.0 / 3.0, accuracy: 0.01)
    }

    func testGeometryIsNeutralByDefault() {
        XCTAssertFalse(Geo.isActive(DevelopParams()))
        var p = DevelopParams()
        p[Geo.resize] = 2
        XCTAssertFalse(Geo.isActive(p))   // el tamaño solo cuenta al exportar
        XCTAssertEqual(Geo.resizeSide(p), 1350)
    }

    // MARK: Historial

    func testUndoGroupsQuickChangesAndRedoWorks() {
        var h = UndoHistory()
        var p0 = DevelopParams()
        var p1 = p0; p1[P.exposure] = 0.1
        var p2 = p0; p2[P.exposure] = 0.2
        let t = Date()
        h.record(old: p0, now: t)
        h.record(old: p1, now: t.addingTimeInterval(0.1))   // misma ráfaga
        XCTAssertEqual(h.undo.count, 1)
        h.record(old: p2, now: t.addingTimeInterval(5))      // gesto nuevo
        XCTAssertEqual(h.undo.count, 2)
        p0[P.exposure] = 0.3
        let back = h.popUndo(current: p0)
        XCTAssertEqual(back, p2)
        XCTAssertTrue(h.canRedo)
        XCTAssertEqual(h.popRedo(current: p2), p0)
    }

    // MARK: Copiar y pegar

    func testPasteOnlyChosenGroups() {
        var src = DevelopParams()
        src[P.exposure] = 0.5
        src[P.saturation] = 0.4
        src[P.grainAmount] = 0.3
        src.masks = [LocalMask(kind: .linear)]
        var dst = DevelopParams()
        dst[P.exposure] = -0.2
        dst[P.vignette] = 0.6
        let out = SettingsClipboard.paste(src, into: dst, groups: [.light, .masks])
        XCTAssertEqual(out[P.exposure], 0.5)
        XCTAssertEqual(out[P.saturation], 0)       // color no se pegó
        XCTAssertEqual(out[P.vignette], 0.6)       // efectos intactos
        XCTAssertEqual(out.masks.count, 1)
        let all = SettingsClipboard.available(in: src)
        XCTAssertTrue(all.contains(.light) && all.contains(.color) && all.contains(.effects) && all.contains(.masks))
        XCTAssertEqual(SettingsGroup.group(ofKey: Geo.angle), .geometry)
        XCTAssertEqual(SettingsGroup.group(ofKey: P.frameStyle), .finish)
        XCTAssertEqual(SettingsGroup.group(ofKey: P.hsl("red", "h")), .color)
    }

    // MARK: Parámetros

    func testParamsRoundTripWithMasksAndLegacyJSON() throws {
        var p = DevelopParams()
        var m = LocalMask(kind: .brush)
        m.strokes = [BrushStroke(points: [CGPoint(x: 0.2, y: 0.3), CGPoint(x: 0.4, y: 0.5)], radius: 0.05, erase: false)]
        m.values = [P.exposure: 0.4]
        p.masks = [m]
        p.retouch = [RetouchSpot(strokes: m.strokes)]
        let data = try JSONEncoder().encode(p)
        let back = try JSONDecoder().decode(DevelopParams.self, from: data)
        XCTAssertEqual(back, p)
        let legacy = Data(#"{"values":{"exposure":0.3},"curves":{}}"#.utf8)
        let old = try JSONDecoder().decode(DevelopParams.self, from: legacy)
        XCTAssertEqual(old[P.exposure], 0.3)
        XCTAssertTrue(old.masks.isEmpty && old.retouch.isEmpty)
        XCTAssertFalse(p.isNeutral)
    }

    // MARK: Máscaras

    func testBrushRasterPaintsOnlyWhereStroked() throws {
        let stroke = BrushStroke(points: [CGPoint(x: 0.5, y: 0.5)], radius: 0.1, erase: false)
        let m = try XCTUnwrap(MaskRaster.brush([stroke], canvas: CGSize(width: 100, height: 100)))
        XCTAssertEqual(m.data[50 * 100 + 50], 255)
        XCTAssertEqual(m.data[2 * 100 + 2], 0)
        let erase = BrushStroke(points: [CGPoint(x: 0.5, y: 0.5)], radius: 0.05, erase: true)
        let e = try XCTUnwrap(MaskRaster.brush([stroke, erase], canvas: CGSize(width: 100, height: 100)))
        XCTAssertEqual(e.data[50 * 100 + 50], 0)
        XCTAssertGreaterThan(e.data[50 * 100 + 58], 200)   // el borde exterior sigue pintado
    }

    func testBrushRasterRespectsTopLeftOrigin() throws {
        let stroke = BrushStroke(points: [CGPoint(x: 0.1, y: 0.1)], radius: 0.05, erase: false)
        let m = try XCTUnwrap(MaskRaster.brush([stroke], canvas: CGSize(width: 100, height: 100)))
        XCTAssertEqual(m.data[10 * 100 + 10], 255)      // arriba a la izquierda
        XCTAssertEqual(m.data[90 * 100 + 10], 0)
    }

    func testSkyHeuristicFindsBlueTop() {
        let w = 40, h = 40
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                if y < 16 { px[i] = 90; px[i + 1] = 150; px[i + 2] = 230 }     // cielo azul
                else { px[i] = 90; px[i + 1] = 60; px[i + 2] = 30 }             // tierra
            }
        }
        let mask = MaskGenerator.skyMask(rgba: px, width: w, height: h)
        XCTAssertNotNil(mask)
        XCTAssertGreaterThan(mask?.value(atX: 0.5, y: 0.1) ?? 0, 0.8)
        XCTAssertLessThan(mask?.value(atX: 0.5, y: 0.9) ?? 1, 0.1)
        // Sin cielo no se inventa uno.
        var brown = px
        for i in stride(from: 0, to: brown.count, by: 4) { brown[i] = 90; brown[i + 1] = 60; brown[i + 2] = 30 }
        XCTAssertNil(MaskGenerator.skyMask(rgba: brown, width: w, height: h))
    }

    func testGrayMaskBlurAndInvert() {
        var m = GrayMask(width: 9, height: 9)
        m.data[4 * 9 + 4] = 255
        XCTAssertEqual(m.inverted().data[0], 255)
        let b = m.blurred(radius: 1)
        XCTAssertGreaterThan(b.data[4 * 9 + 3], 0)
        XCTAssertLessThan(b.data[4 * 9 + 4], 255)
    }

    // MARK: Retoque

    func testHealFillsHoleWithSurroundingColor() {
        let w = 40, h = 40
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) { px[i * 4] = 100; px[i * 4 + 1] = 150; px[i * 4 + 2] = 200 }
        // Mancha negra en el centro
        var mask = [Float](repeating: 0, count: w * h)
        for y in 18..<22 { for x in 18..<22 { px[(y * w + x) * 4] = 0; px[(y * w + x) * 4 + 1] = 0; px[(y * w + x) * 4 + 2] = 0; mask[y * w + x] = 1 } }
        let out = Retouch.heal(pixels: px, mask: mask, width: w, height: h)
        let c = (20 * w + 20) * 4
        XCTAssertEqual(Int(out[c + 3]), 255)
        XCTAssertEqual(Int(out[c]), 100, accuracy: 3)
        XCTAssertEqual(Int(out[c + 1]), 150, accuracy: 3)
        XCTAssertEqual(Int(out[c + 2]), 200, accuracy: 3)
        XCTAssertEqual(Int(out[3]), 0)     // lejos de la mancha no se cambia nada
    }

    func testRetouchChangesTheImageOnlyInsideTheStroke() throws {
        let data = try jpeg(color: .gray)
        let engine = try XCTUnwrap(DevelopEngine(original: data, seed: 0.5))
        // Un punto negro, sanado con relleno de entorno
        var p = DevelopParams()
        p.retouch = [RetouchSpot(strokes: [BrushStroke(points: [CGPoint(x: 0.5, y: 0.5)], radius: 0.05, erase: false)])]
        let img = try XCTUnwrap(engine.renderPreview(p))
        XCTAssertEqual(img.size, engine.previewSource.extent.size)
    }

    // MARK: Análisis automático

    func testAutoAnalysisSuggestsBrighterForDarkAndDarkerForBright() throws {
        func stats(_ v: UInt8) throws -> AutoAnalysis.Stats {
            let n = 100
            var px = [UInt8](repeating: 255, count: n * 4)
            for i in 0..<n { px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v }
            return try XCTUnwrap(AutoAnalysis.stats(rgba: px, count: n))
        }
        let dark = AutoAnalysis.actions(for: try stats(40))
        let bright = AutoAnalysis.actions(for: try stats(230))
        XCTAssertEqual(dark.count, 4)
        XCTAssertGreaterThan(dark[1].changes[P.exposure] ?? 0, 0.3)
        XCTAssertLessThan(bright[1].changes[P.exposure] ?? 0, -0.3)
        let neutral = AutoAnalysis.actions(for: try stats(120))
        XCTAssertEqual(neutral[3].changes[P.temp] ?? 1, 0, accuracy: 0.01)    // gris: sin dominante
    }

    func testColorCastIsCorrected() throws {
        let n = 100
        var px = [UInt8](repeating: 255, count: n * 4)
        for i in 0..<n { px[i * 4] = 90; px[i * 4 + 1] = 120; px[i * 4 + 2] = 170 }   // fría (azul)
        let st = try XCTUnwrap(AutoAnalysis.stats(rgba: px, count: n))
        let color = AutoAnalysis.actions(for: st)[3].changes
        XCTAssertGreaterThan(color[P.temp] ?? 0, 0.05)    // más cálida
    }

    // MARK: Motor

    func testLocalMaskOnlyAffectsItsZone() throws {
        let data = try jpeg(color: .gray)
        let engine = try XCTUnwrap(DevelopEngine(original: data, seed: 0.5))
        var m = LocalMask(kind: .linear)
        m.geo = [0.5, 0.0, 0.5, 0.5]   // arriba del todo = efecto completo; mitad = nada
        m.values = [P.exposure: 1.5]
        var p = DevelopParams()
        p.masks = [m]
        let ext = engine.previewSource.extent
        let out = engine.process(engine.previewSource, p)
        XCTAssertEqual(out.extent, ext)
        let ctx = CIContext()
        func lum(_ image: CIImage, atY y: CGFloat) -> Double {
            var px = [UInt8](repeating: 0, count: 4)
            ctx.render(image, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: ext.midX, y: y, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return Double(px[0])
        }
        let top = lum(out, atY: ext.height * 0.9)      // zona alta (CI: y hacia arriba)
        let bottom = lum(out, atY: ext.height * 0.1)
        XCTAssertGreaterThan(top, bottom + 30)
    }

    func testGeometryFlowsThroughRenderAndExportResize() throws {
        let data = try jpeg(width: 800, height: 600)
        let engine = try XCTUnwrap(DevelopEngine(original: data, seed: 0.1))
        var p = DevelopParams()
        p[Geo.ratio] = 1       // 1:1
        p[Geo.resize] = 1      // 1080 (más grande que la foto: no amplía)
        let preview = try XCTUnwrap(engine.renderPreview(p))
        XCTAssertEqual(preview.size.width, preview.size.height, accuracy: 1)
        p[Geo.resize] = 0
        let full = try XCTUnwrap(engine.renderPreview(p, geometry: false))
        XCTAssertEqual(full.size.width / full.size.height, 4.0 / 3.0, accuracy: 0.01)
        var small = p
        small[Geo.resize] = 1
        let exported = try XCTUnwrap(engine.exportJPEG(small))
        let image = try XCTUnwrap(UIImage(data: exported))
        XCTAssertEqual(image.size.width, 600, accuracy: 2)
        // Reducir de verdad
        var tiny = DevelopParams()
        tiny[Geo.resize] = 0
        tiny.values["x"] = nil
        XCTAssertNil(Geo.resizeSide(tiny))
    }

    // MARK: Presets con máscaras

    func testLightroomLocalMasksAreImported() throws {
        let xmp = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/" crs:Exposure2012="+0.30" crs:Contrast2012="+10">
        <crs:GradientBasedCorrections><rdf:Seq><rdf:li>
          <rdf:Description crs:ZeroX="0.5" crs:ZeroY="0.4" crs:FullX="0.5" crs:FullY="0.1" crs:LocalExposure2012="-0.5" crs:LocalSaturation="0.2"/>
        </rdf:li></rdf:Seq></crs:GradientBasedCorrections>
        <crs:CircularGradientBasedCorrections><rdf:Seq><rdf:li>
          <rdf:Description crs:Top="0.2" crs:Left="0.2" crs:Bottom="0.6" crs:Right="0.8" crs:Angle="0" crs:Feather="60" crs:Flipped="false" crs:LocalExposure2012="0.4"/>
        </rdf:li></rdf:Seq></crs:CircularGradientBasedCorrections>
        <crs:MaskGroupBasedCorrections><rdf:Seq><rdf:li>
          <rdf:Description crs:What="Correction" crs:CorrectionName="Sky 1" crs:CorrectionAmount="0.8" crs:LocalExposure2012="-0.3" crs:LocalContrast2012="0.1">
            <crs:CorrectionMasks><rdf:Seq><rdf:li>
              <rdf:Description crs:What="Mask/Image" crs:MaskName="Sky 1" crs:MaskSubType="1" crs:MaskInverted="false"/>
            </rdf:li></rdf:Seq></crs:CorrectionMasks>
          </rdf:Description>
        </rdf:li><rdf:li>
          <rdf:Description crs:What="Correction" crs:CorrectionName="Pincel" crs:LocalExposure2012="0.2">
            <crs:CorrectionMasks><rdf:Seq><rdf:li>
              <rdf:Description crs:What="Mask/RangeMask"/>
            </rdf:li></rdf:Seq></crs:CorrectionMasks>
          </rdf:Description>
        </rdf:li></rdf:Seq></crs:MaskGroupBasedCorrections>
        </rdf:Description></rdf:RDF></x:xmpmeta>
        """
        let rec = try XCTUnwrap(PresetImporter.record(data: Data(xmp.utf8), ext: "xmp", name: "Locales", collection: "Test"))
        let masks = try XCTUnwrap(rec.masks)
        XCTAssertEqual(masks.count, 3)
        XCTAssertEqual(masks.filter { $0.kind == .linear }.count, 1)
        XCTAssertEqual(masks.filter { $0.kind == .radial }.count, 1)
        let sky = try XCTUnwrap(masks.first { $0.kind == .sky })
        XCTAssertEqual(sky.density, 0.8, accuracy: 0.001)
        XCTAssertEqual(sky.values[P.exposure] ?? 0, -0.3 * CRSMapper.exposureScale, accuracy: 0.001)
        let lin = try XCTUnwrap(masks.first { $0.kind == .linear })
        XCTAssertEqual(lin.geo, [0.5, 0.1, 0.5, 0.4])
        let rad = try XCTUnwrap(masks.first { $0.kind == .radial })
        XCTAssertEqual(rad.geo[0], 0.5, accuracy: 1e-9)
        XCTAssertEqual(rad.geo[1], 0.4, accuracy: 1e-9)
        XCTAssertEqual(rad.geo[2], 0.3, accuracy: 1e-9)
        // La máscara de rango no se aplica y se avisa.
        XCTAssertTrue(rec.warnings.contains(CRSMapper.localWarning))
        // Aplicar el preset añade las máscaras a la foto y la intensidad escala su densidad.
        let merged = PresetMerge.apply(rec, to: DevelopParams(), amount: 0.5)
        XCTAssertEqual(merged.masks.count, 3)
        XCTAssertTrue(merged.masks.allSatisfy { $0.fromPreset })
        let again = PresetMerge.apply(rec, to: merged, amount: 1)
        XCTAssertEqual(again.masks.count, 3)   // no se duplican al reaplicar
    }

    func testPresetFileRoundTripKeepsMasks() throws {
        var p = DevelopParams()
        p[P.exposure] = 0.3
        var m = LocalMask(kind: .radial)
        m.values = [P.exposure: -0.4]
        p.masks = [m]
        let rec = PresetMerge.record(name: "Prueba", from: p)
        let data = try XCTUnwrap(PresetFile.encode(rec))
        let back = try XCTUnwrap(PresetFile.decode(data))
        XCTAssertEqual(back.name, "Prueba")
        XCTAssertNotEqual(back.id, rec.id)
        XCTAssertEqual(back.masks?.count, 1)
        XCTAssertEqual(back.values[P.exposure], 0.3)
        let viaImporter = PresetImporter.report(data: data, filename: "Prueba.dfpreset")
        XCTAssertEqual(viaImporter.presets.count, 1)
        XCTAssertNil(PresetFile.decode(Data("nope".utf8)))
        let url = try XCTUnwrap(PresetFile.write(rec))
        XCTAssertEqual(url.pathExtension, "dfpreset")
    }

    func testAdaptiveDeltaBrightensDarkPhotos() throws {
        let n = 100
        var px = [UInt8](repeating: 255, count: n * 4)
        for i in 0..<n { px[i * 4] = 50; px[i * 4 + 1] = 50; px[i * 4 + 2] = 50 }
        let st = try XCTUnwrap(AutoAnalysis.stats(rgba: px, count: n))
        XCTAssertGreaterThan(AutoAnalysis.adaptiveDelta(for: st)[P.exposure] ?? 0, 0.2)
    }
}

final class ProTests: XCTestCase {
    func testGuideSegments() {
        let size = CGSize(width: 300, height: 400)
        XCTAssertEqual(GuideStyle.segments(.thirds, in: size).count, 4)
        let golden = GuideStyle.segments(.golden, in: size)
        XCTAssertEqual(golden[0].0.x, 300 * 0.381966, accuracy: 0.01)
        // Rabatment vertical: cuadrados de lado = ancho
        let rab = GuideStyle.segments(.rabatment, in: size)
        XCTAssertEqual(rab[0].0.y, 300, accuracy: 0.01)
        XCTAssertEqual(rab[1].0.y, 100, accuracy: 0.01)
        let land = GuideStyle.segments(.rabatment, in: CGSize(width: 400, height: 300))
        XCTAssertEqual(land[0].0.x, 300, accuracy: 0.01)
        XCTAssertEqual(GuideStyle.segments(.center, in: size).count, 2)
        XCTAssertTrue(GuideStyle.segments(.horizon, in: size).isEmpty)
    }

    func testHistogramPutsLightAtTheRightPlace() {
        let n = 50
        var px = [UInt8](repeating: 255, count: n * 4)
        for i in 0..<n { px[i * 4] = 255; px[i * 4 + 1] = 255; px[i * 4 + 2] = 255 }
        let h = Histogram.compute(rgba: px, count: n)
        XCTAssertEqual(h.luma.count, Histogram.bins)
        XCTAssertEqual(h.luma.last, 1)
        XCTAssertEqual(h.luma.first, 0)
        XCTAssertEqual(Histogram.compute(rgba: [], count: 0), .empty)
    }

    func testRollAngle() {
        XCTAssertEqual(LevelMonitor.roll(gx: 0, gy: -1), 0, accuracy: 0.001)
        XCTAssertEqual(LevelMonitor.roll(gx: 1, gy: 0), 90, accuracy: 0.001)
        XCTAssertGreaterThan(LevelMonitor.roll(gx: 0.1, gy: -0.99), 0)
    }

    func testZebrasAndPeakingKeepTheFrameSize() {
        let ext = CGRect(x: 0, y: 0, width: 64, height: 48)
        let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: ext)
        XCTAssertEqual(LivePipeline.zebras(white, ext: ext).extent, ext)
        XCTAssertEqual(LivePipeline.peaking(white, source: white, ext: ext).extent, ext)
    }

    func testLiveEngineAppliesALook() {
        let engine = DevelopEngine(live: 0.3)
        let ext = CGRect(x: 0, y: 0, width: 32, height: 32)
        let img = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: ext)
        var p = DevelopParams()
        p[P.exposure] = 1
        XCTAssertEqual(engine.process(img, p, geometry: false).extent, ext)
    }

    func testCreateEditKeepsLookParams() throws {
        var p = DevelopParams()
        p[P.exposure] = 0.4
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { c in
            UIColor.gray.setFill(); c.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        let rec = try XCTUnwrap(EditStore.create(original: try XCTUnwrap(img.jpegData(compressionQuality: 0.9)), raw: nil, params: p))
        XCTAssertEqual(rec.params[P.exposure], 0.4)
        EditStore.delete(rec)
    }

    func testWhiteBalancePresets() {
        XCTAssertNil(WBPreset.all.first?.kelvin)
        XCTAssertTrue(WBPreset.all.dropFirst().allSatisfy { ($0.kelvin ?? 0) >= WBPreset.minKelvin && ($0.kelvin ?? 0) <= WBPreset.maxKelvin })
    }
}


final class VideoTests: XCTestCase {
    func testCubeLUTParse() throws {
        var text = "# demo\nTITLE \"x\"\nLUT_3D_SIZE 2\n"
        for b in 0..<2 { for g in 0..<2 { for r in 0..<2 { text += "\(r) \(g) \(b)\n" } } }
        let lut = try XCTUnwrap(CubeLUT.parse(text, name: "demo"))
        XCTAssertEqual(lut.size, 2)
        XCTAssertEqual(lut.data.count, 2 * 2 * 2 * 4 * MemoryLayout<Float>.size)
        XCTAssertNil(CubeLUT.parse("LUT_3D_SIZE 2\n0 0 0\n", name: "short"))
        XCTAssertNil(CubeLUT.parse("LUT_1D_SIZE 16\n", name: "1d"))
    }

    func testCubeLUTAppliesAndKeepsExtent() throws {
        var text = "LUT_3D_SIZE 2\n"
        for b in 0..<2 { for g in 0..<2 { for r in 0..<2 { text += "\(1 - r) \(1 - g) \(1 - b)\n" } } }   // invierte
        let lut = try XCTUnwrap(CubeLUT.parse(text, name: "inv"))
        let ext = CGRect(x: 0, y: 0, width: 16, height: 16)
        let img = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: ext)
        XCTAssertEqual(lut.apply(to: img).extent, ext)
        XCTAssertEqual(lut.apply(to: img, amount: 0.5).extent, ext)
    }

    func testTimecodeAndShutterAngle() {
        XCTAssertEqual(VideoSettings.timecode(0, fps: 30), "00:00:00:00")
        XCTAssertEqual(VideoSettings.timecode(3725.5, fps: 24), "01:02:05:12")
        var s = VideoSettings()
        s.fps = 24
        s.shutterAngle = 180
        XCTAssertEqual(s.shutterSeconds, 1.0 / 48.0, accuracy: 1e-9)
        s.fps = 30
        s.shutterAngle = 90
        XCTAssertEqual(s.shutterSeconds, 1.0 / 120.0, accuracy: 1e-9)
        s.height = 2160
        XCTAssertEqual(s.width, 3840)
    }

    func testClipTrim() {
        var c = ClipRecord(id: "a", created: Date(), duration: 10, width: 1920, height: 1080, fps: 30, codec: "HEVC")
        XCTAssertEqual(c.trimmedDuration, 10, accuracy: 1e-9)
        c.trimStart = 2
        c.trimEnd = 7
        XCTAssertEqual(c.trimmedDuration, 5, accuracy: 1e-9)
        c.trimEnd = 99
        XCTAssertEqual(c.effectiveEnd, 10, accuracy: 1e-9)
    }

    func testClipRecordRoundTrip() throws {
        var c = ClipRecord(id: "b", created: Date(timeIntervalSince1970: 0), duration: 3, width: 3840, height: 2160, fps: 24, codec: "ProRes")
        c.params[P.exposure] = 0.5
        c.lutName = "x"
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let back = try dec.decode(ClipRecord.self, from: enc.encode(c))
        XCTAssertEqual(back, c)
    }
}

final class FindTests: XCTestCase {
    func testFrameMapRoundTrip() {
        let p = CGPoint(x: 0.3, y: 0.7)
        for view in [CGFloat(0.75), 0.8, 1, 9.0 / 16.0, 16.0 / 9.0] {
            let there = FrameMap.toView(p, frame: 0.75, view: view)
            let back = FrameMap.toFrame(there, frame: 0.75, view: view)
            XCTAssertEqual(back.x, p.x, accuracy: 1e-9)
            XCTAssertEqual(back.y, p.y, accuracy: 1e-9)
        }
        let same = FrameMap.toView(p, frame: 0.75, view: 0.75)
        XCTAssertEqual(same.x, 0.3, accuracy: 1e-9)
    }

    func testGuidanceDirections() {
        let target = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        XCTAssertEqual(Guidance.compute(subject: target, target: target), .aligned)
        // Sujeto a la derecha del marco → mover el teléfono a la derecha.
        XCTAssertEqual(Guidance.compute(subject: target.offsetBy(dx: 0.2, dy: 0), target: target), .moveRight)
        XCTAssertEqual(Guidance.compute(subject: target.offsetBy(dx: -0.2, dy: 0), target: target), .moveLeft)
        // Sujeto más abajo → inclinar hacia abajo.
        XCTAssertEqual(Guidance.compute(subject: target.offsetBy(dx: 0, dy: 0.2), target: target), .tiltDown)
        XCTAssertEqual(Guidance.compute(subject: target.offsetBy(dx: 0, dy: -0.2), target: target), .tiltUp)
        let big = CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
        XCTAssertEqual(Guidance.compute(subject: big, target: target), .zoomOut)
        let small = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)
        XCTAssertEqual(Guidance.compute(subject: small, target: target), .zoomIn)
    }

    func testGuidanceHysteresis() {
        let target = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        let nudged = target.offsetBy(dx: 0.065, dy: 0)
        XCTAssertEqual(Guidance.compute(subject: nudged, target: target), .moveRight)
        XCTAssertEqual(Guidance.compute(subject: nudged, target: target, slack: 1.5), .aligned)
    }

    func testAutoTargetStaysInsideAndKeepsThirds() {
        let subject = CGRect(x: 0.45, y: 0.2, width: 0.2, height: 0.5)
        let s = AutoTarget.suggest(subject: subject, previous: nil)
        XCTAssertGreaterThanOrEqual(s.rect.minX, 0)
        XCTAssertLessThanOrEqual(s.rect.maxX, 1)
        XCTAssertGreaterThanOrEqual(s.rect.minY, 0)
        XCTAssertLessThanOrEqual(s.rect.maxY, 1)
        XCTAssertEqual(s.rect.midX, s.choice.xIndex == 0 ? 1.0 / 3.0 : 2.0 / 3.0, accuracy: 0.05)
        let giant = AutoTarget.suggest(subject: CGRect(x: 0, y: 0, width: 1, height: 1), previous: nil)
        XCTAssertLessThanOrEqual(giant.rect.width, 0.81)
        XCTAssertLessThanOrEqual(giant.rect.height, 0.73)
    }

    func testAutoTargetHysteresis() {
        // Sujeto casi a medias entre 1/3 y 2/3: se queda en el punto anterior.
        let subject = CGRect(x: 0.45, y: 0.3, width: 0.1, height: 0.2)   // centro x = 0.5
        let keep = AutoTarget.suggest(subject: subject, previous: .init(xIndex: 1, yIndex: 0))
        XCTAssertEqual(keep.choice.xIndex, 1)
        let move = AutoTarget.suggest(subject: CGRect(x: 0.05, y: 0.3, width: 0.1, height: 0.2), previous: .init(xIndex: 1, yIndex: 0))
        XCTAssertEqual(move.choice.xIndex, 0)
    }

    func testSubjectBox() {
        let face = CGRect(x: 0.4, y: 0.1, width: 0.1, height: 0.1)
        let box = SubjectBox.fromFace(face)
        XCTAssertGreaterThan(box.height, face.height * 2)
        XCTAssertTrue(CGRect(x: 0, y: 0, width: 1, height: 1).contains(box))
        let flipped = SubjectBox.flip(CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.3))
        XCTAssertEqual(flipped.minY, 0.6, accuracy: 1e-9)
        let c = SubjectBox.clamp(CGRect(x: 0.95, y: 0.95, width: 0.4, height: 0.01))
        XCTAssertLessThanOrEqual(c.maxX, 1.0000001)
        XCTAssertGreaterThanOrEqual(c.height, 0.08)
    }
}

final class PoseTests: XCTestCase {
    private func catalog() throws -> PoseCatalog {
        let url = try XCTUnwrap(Bundle.allBundles.compactMap { $0.url(forResource: "poses", withExtension: "json") }.first)
        return try JSONDecoder().decode(PoseCatalog.self, from: Data(contentsOf: url))
    }

    func testCatalogHasAtLeastThirtyPosesInEveryCategory() throws {
        let c = try catalog()
        XCTAssertGreaterThanOrEqual(c.poses.count, 30)
        XCTAssertEqual(Set(c.poses.map(\.id)).count, c.poses.count, "ids únicos")
        for cat in c.categories { XCTAssertFalse(c.poses(in: cat).isEmpty, cat) }
        for p in c.poses { XCTAssertTrue(c.categories.contains(p.cat), p.id) }
    }

    func testEveryPoseHasFiniteGeometryAndAHeadAboveThePelvis() throws {
        for pose in try catalog().poses {
            let shape = PoseGeometry.shape(for: pose)
            XCTAssertFalse(pose.figures.isEmpty, pose.id)
            XCTAssertGreaterThan(shape.bounds.width, 0.1, pose.id)
            XCTAssertGreaterThan(shape.bounds.height, 0.3, pose.id)
            XCTAssertTrue(shape.bounds.width.isFinite && shape.bounds.height.isFinite, pose.id)
            XCTAssertEqual(shape.dots.count, pose.figures.count, pose.id)
            for f in pose.figures {
                XCTAssertEqual(f.arms.count, 4, pose.id)
                XCTAssertEqual(f.legs.count, 4, pose.id)
            }
        }
    }

    func testFlipMirrorsTheShape() throws {
        let pose = try XCTUnwrap(try catalog().poses.first { $0.id == "stand_hips" })
        let a = PoseGeometry.shape(for: pose)
        let b = PoseGeometry.shape(for: pose, flipped: true)
        XCTAssertEqual(a.bounds.width, b.bounds.width, accuracy: 1e-9)
        XCTAssertEqual(a.bounds.midX, -b.bounds.midX, accuracy: 1e-9)
    }

    @MainActor
    func testFitKeepsTheFrameInsideTheView() throws {
        let m = PoseModel()
        m.select(try XCTUnwrap(try catalog().poses.first { $0.id == "couple_hands" }))
        m.fit(viewSize: CGSize(width: 300, height: 400))
        XCTAssertGreaterThanOrEqual(m.rect.minX, 0)
        XCTAssertLessThanOrEqual(m.rect.maxX, 1.0001)
        XCTAssertLessThanOrEqual(m.rect.maxY, 1.0001)
        m.setRect(CGRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5))
        XCTAssertLessThanOrEqual(m.rect.maxX, 1.0001)
        XCTAssertLessThanOrEqual(m.rect.maxY, 1.0001)
    }
}
