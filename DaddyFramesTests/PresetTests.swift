import XCTest
@testable import DaddyFrames

final class PresetTests: XCTestCase {

    // MARK: Utilidades

    private func fixture(_ name: String, _ ext: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: PresetTests.self).url(forResource: name, withExtension: ext),
                                "Falta el archivo de prueba \(name).\(ext)")
        return try Data(contentsOf: url)
    }

    private func record(_ name: String, _ ext: String) throws -> PresetRecord {
        let data = try fixture(name, ext)
        return try XCTUnwrap(PresetImporter.record(data: data, ext: ext, name: name, collection: "Test"))
    }

    private func close(_ a: Double?, _ b: Double, accuracy: Double = 0.0001, file: StaticString = #filePath, line: UInt = #line) {
        guard let a else { return XCTFail("Falta el valor (esperado \(b))", file: file, line: line) }
        XCTAssertEqual(a, b, accuracy: accuracy, file: file, line: line)
    }

    // MARK: XMP

    func testWarmFilmXMPMapsAllGroups() throws {
        let r = try record("warm_film", "xmp")
        XCTAssertEqual(r.name, "Warm Film")
        let v = r.values
        close(v[P.exposure], 0.35 * CRSMapper.exposureScale)
        close(v[P.contrast], 0.20)
        close(v[P.highlights], -0.30)
        close(v[P.shadows], 0.25)
        close(v[P.whites], 0.10)
        close(v[P.blacks], -0.15)
        close(v[P.texture], 0.10)
        close(v[P.clarity], -0.10)
        close(v[P.dehaze], 0.05)
        close(v[P.vibrance], 0.15)
        close(v[P.saturation], -0.08)
        close(v[P.temp], 0.20 * CRSMapper.temperatureScale)
        close(v[P.tint], -0.06)
        // HSL
        close(v[P.hsl("orange", "h")], 0.10)
        close(v[P.hsl("green", "s")], -0.40)
        close(v[P.hsl("blue", "l")], -0.25)
        // Color grading (SplitToning para sombras/altas luces, ColorGrade para medios)
        close(v[P.grade("s", "hue")], 210.0 / 360)
        close(v[P.grade("s", "sat")], 0.20)
        close(v[P.grade("s", "lum")], -0.10)
        close(v[P.grade("h", "hue")], 40.0 / 360)
        close(v[P.grade("h", "sat")], 0.30)
        close(v[P.grade("m", "hue")], 30.0 / 360)
        close(v[P.grade("m", "sat")], 0.12)
        // Efectos
        close(v[P.grainAmount], 0.175)
        close(v[P.grainSize], 0.30)
        close(v[P.vignette], 0.20)
        close(v[P.sharpness], 0.30)
        close(v[P.noiseReduction], 0.15)
        // Calibración
        close(v[P.cal("r", "hue")], -0.10)
        close(v[P.cal("b", "sat")], 0.20)
        close(v[P.calShadowTint], 0.05)
        // Curva
        let curve = try XCTUnwrap(r.curves["rgb"])
        XCTAssertEqual(curve.count, 4)
        close(curve[0].y, 12.0 / 255)
        close(curve[3].x, 1)
        XCTAssertTrue(r.warnings.isEmpty)
    }

    func testOldStyleXMPParametricGrayscaleAndWarnings() throws {
        let r = try record("mono_old", "xmp")
        XCTAssertEqual(r.name, "Mono Grit")
        close(r.values[P.saturation], -1)
        close(r.values[P.contrast], 0.30)
        // La temperatura absoluta (de la foto original) se ignora
        XCTAssertNil(r.values[P.temp])
        XCTAssertNil(r.values[P.tint])
        // mono_old no usa color grading, aunque traiga Blending/Balance: sin aviso
        XCTAssertFalse(r.warnings.contains(CRSMapper.gradingWarning))
        XCTAssertEqual(r.curves["r"]?.count, 3)
        let master = try XCTUnwrap(r.curves["rgb"])
        XCTAssertEqual(master.count, 11)
        let low = try XCTUnwrap(master.first { abs($0.x - 0.1) < 0.001 })
        let high = try XCTUnwrap(master.first { abs($0.x - 0.9) < 0.001 })
        XCTAssertGreaterThan(low.y, 0.1)     // sombras +20 levantan los tonos bajos
        XCTAssertLessThan(high.y, 0.9)       // altas luces -20 bajan los tonos altos
    }

    func testAdobeProfileWarnsAndIgnoresNestedLookParameters() throws {
        let r = try record("adobe_profile", "xmp")
        XCTAssertTrue(r.warnings.contains(CRSMapper.adobeProfileWarning))
        close(r.values[P.exposure], -0.20 * CRSMapper.exposureScale)     // no +4.00 del bloque Look
        close(r.values[P.contrast], 0.10)      // no +0.99 del Parameters anidado
    }

    func testPresetWithoutSettingsIsRejected() throws {
        let data = try fixture("empty", "xmp")
        XCTAssertNil(PresetImporter.record(data: data, ext: "xmp", name: "empty", collection: "Test"))
    }

    func testGarbageDoesNotCrash() {
        XCTAssertNil(PresetImporter.record(data: Data([0, 1, 2, 3, 255]), ext: "xmp", name: "x", collection: "Test"))
        XCTAssertNil(PresetImporter.record(data: Data("<xml".utf8), ext: "dng", name: "x", collection: "Test"))
        XCTAssertNil(PresetImporter.record(data: Data("{{{".utf8), ext: "lrtemplate", name: "x", collection: "Test"))
        XCTAssertTrue(ZipReader.entries(Data([1, 2, 3])).isEmpty)
    }

    // MARK: DNG con preset incrustado

    func testDNGEmbeddedXMP() throws {
        let r = try record("mobile_preset", "dng")
        XCTAssertEqual(r.name, "Mobile Fade")
        close(r.values[P.exposure], 0.50 * CRSMapper.exposureScale)
        close(r.values[P.contrast], -0.12)
        close(r.values[P.saturation], 0.10)
        close(r.values[P.grainAmount], 0.10)
        XCTAssertEqual(r.curves["rgb"]?.count, 2)
        XCTAssertEqual(r.source, "dng")
    }

    // MARK: .lrtemplate

    func testLRTemplate() throws {
        let r = try record("classic", "lrtemplate")
        XCTAssertEqual(r.name, "Cross Old")
        close(r.values[P.exposure], 0.25 * CRSMapper.exposureScale)
        close(r.values[P.contrast], 0.15)
        close(r.values[P.saturation], -0.12)
        close(r.values[P.hsl("green", "h")], -0.20)
        close(r.values[P.grade("s", "hue")], 200.0 / 360)
        close(r.values[P.grade("s", "sat")], 0.25)
        let curve = try XCTUnwrap(r.curves["rgb"])
        XCTAssertEqual(curve.count, 3)
        close(curve[1].x, 128.0 / 255)
        close(curve[1].y, 120.0 / 255)
    }

    // MARK: ZIP

    func testZipImportsEveryPresetAndSkipsJunk() throws {
        let data = try fixture("pack", "zip")
        let report = PresetImporter.report(data: data, filename: "pack.zip")
        XCTAssertEqual(report.presets.count, 3)
        XCTAssertEqual(Set(report.presets.map(\.name)), ["Warm Film", "Mono Grit", "Cross Old"])
        XCTAssertEqual(report.presets.filter { $0.collection == "Film Pack" }.count, 2)
        XCTAssertEqual(report.presets.filter { $0.collection == "Old" }.count, 1)
    }

    func testZipStoredEntries() throws {
        let data = try fixture("stored", "zip")
        let entries = ZipReader.entries(data)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.name, "adobe_profile.xmp")
        let report = PresetImporter.report(data: data, filename: "stored.zip")
        XCTAssertEqual(report.presets.count, 1)
        XCTAssertFalse(report.presets[0].warnings.isEmpty)
    }

    // MARK: Intensidad

    func testAmountBlendsTowardsPreset() throws {
        let r = try record("warm_film", "xmp")
        var base = DevelopParams()
        base[P.exposure] = -1
        let full = PresetMerge.apply(r, to: base, amount: 1)
        close(full[P.exposure], 0.35 * CRSMapper.exposureScale)
        let half = PresetMerge.apply(r, to: base, amount: 0.5)
        close(half[P.exposure], (-1 + 0.35 * CRSMapper.exposureScale) / 2)
        close(half[P.contrast], 0.10)
        let none = PresetMerge.apply(r, to: base, amount: 0)
        XCTAssertEqual(none.values, base.values)
        let curve = try XCTUnwrap(half.curves["rgb"])
        close(curve[0].y, 6.0 / 255, accuracy: 0.001)   // a medio camino entre 0 y 12/255
    }

    func testExplicitZeroResetsBaseValue() {
        var preset = PresetMerge.record(name: "x", from: DevelopParams())
        preset.values = [P.contrast: 0]
        var base = DevelopParams()
        base[P.contrast] = 0.5
        XCTAssertEqual(PresetMerge.apply(preset, to: base, amount: 1)[P.contrast], 0, accuracy: 0.0001)
    }

    // MARK: Exportar .xmp

    func testExportRoundTripWithExtras() throws {
        let look = try XCTUnwrap(FilmLooks.look(id: "cine800"))
        let xml = XMPExporter.xmp(name: "Cine <800> & co", params: look.params, includeExtras: true)
        XCTAssertTrue(xml.contains("xmlns:crs=\"http://ns.adobe.com/camera-raw-settings/1.0/\""))
        let r = try XCTUnwrap(PresetImporter.record(data: Data(xml.utf8), ext: "xmp", name: "fallback", collection: "T"))
        XCTAssertEqual(r.name, "Cine <800> & co")
        let back = PresetMerge.apply(r, to: DevelopParams(), amount: 1)
        for key in [P.temp, P.tint, P.contrast, P.saturation, P.exposure, P.grainAmount, P.grainSize, P.vignette,
                    P.halation, P.glow, P.grade("s", "sat"), P.grade("h", "sat")] {
            XCTAssertEqual(back[key], look.params[key], accuracy: 0.011, "Clave \(key)")
        }
        XCTAssertEqual(back[P.grade("s", "hue")], look.params[P.grade("s", "hue")], accuracy: 0.003)
        let curve = try XCTUnwrap(back.curves["rgb"])
        XCTAssertEqual(curve.count, look.params.curve("rgb").count)
    }

    func testExportForLightroomHasNoCustomNamespaceAndKeepsFadeAsCurve() throws {
        var p = DevelopParams()
        p[P.fade] = 0.5
        p[P.halation] = 0.5
        let xml = XMPExporter.xmp(name: "Fade", params: p, includeExtras: false)
        XCTAssertFalse(xml.contains("xmlns:df"))
        XCTAssertFalse(xml.contains(" df:"))
        XCTAssertTrue(xml.contains("crs:ToneCurvePV2012"))
        let r = try XCTUnwrap(PresetImporter.record(data: Data(xml.utf8), ext: "xmp", name: "x", collection: "T"))
        XCTAssertNil(r.values[P.halation])
        let curve = try XCTUnwrap(r.curves["rgb"])
        close(curve[0].y, 0.05, accuracy: 0.005)
    }

    // MARK: Incluidos

    func testBuiltInPresetsAreValid() {
        let all = BuiltInPresets.all
        XCTAssertEqual(all.count, 15)
        XCTAssertEqual(Set(all.map(\.id)).count, 15)
        for r in all {
            XCTAssertFalse(r.values.isEmpty, r.name)
            XCTAssertTrue(BuiltInPresets.isBuiltIn(r.id))
            for (k, v) in r.values where k != P.leakVariant { XCTAssertLessThanOrEqual(abs(v), 2, "\(r.name) \(k)") }
        }
    }
}
