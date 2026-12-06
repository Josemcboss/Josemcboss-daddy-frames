import XCTest
import UIKit
@testable import DaddyFrames

final class FinishTests: XCTestCase {

    private func photo(width: Int = 400, height: Int = 300) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            UIColor.gray.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try XCTUnwrap(image.cgImage)
    }

    private func spec(_ values: [String: Double]) -> FinishSpec {
        var p = DevelopParams()
        for (k, v) in values { p[k] = v }
        return FinishSpec(p)
    }

    func testNeutralParamsDoNotChangeThePhoto() throws {
        let cg = try photo()
        let s = spec([:])
        XCTAssertFalse(s.isActive)
        let out = FrameRenderer.render(cg, spec: s, info: PhotoInfo())
        XCTAssertEqual(out.width, cg.width)
        XCTAssertEqual(out.height, cg.height)
    }

    func testEveryFrameGrowsTheImage() throws {
        let cg = try photo()
        for style in FrameStyle.allCases where style != .none {
            let s = spec([P.frameStyle: Double(style.rawValue)])
            let out = FrameRenderer.render(cg, spec: s, info: PhotoInfo(date: Date()))
            XCTAssertGreaterThan(out.width, cg.width, "\(style)")
            XCTAssertGreaterThan(out.height, cg.height, "\(style)")
        }
    }

    func testBiggerSizeMakesThickerBorder() {
        let thin = FrameRenderer.insets(.white, short: 300, size: -1)
        let thick = FrameRenderer.insets(.white, short: 300, size: 1)
        XCTAssertGreaterThan(thick.left, thin.left)
        XCTAssertGreaterThan(thick.bottom, thin.bottom)
    }

    func testStampAloneKeepsTheSize() throws {
        let cg = try photo()
        let s = spec([P.stampOn: 1])
        let out = FrameRenderer.render(cg, spec: s, info: PhotoInfo(date: Date()))
        XCTAssertEqual(out.width, cg.width)
        XCTAssertEqual(out.height, cg.height)
    }

    func testStampFormats() {
        var c = DateComponents()
        c.year = 2024; c.month = 12; c.day = 6; c.hour = 12
        let date = Calendar.current.date(from: c)!
        XCTAssertEqual(FrameRenderer.stampText(date, format: 0), "'24 12 06")
        XCTAssertEqual(FrameRenderer.stampText(date, format: 1), "06 12 '24")
        XCTAssertEqual(FrameRenderer.stampText(date, format: 2), "2024.12.06")
    }

    func testExifDateParsing() {
        let d = PhotoInfo.parseDate("2024:12:06 18:30:00")
        XCTAssertNotNil(d)
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d!)
        XCTAssertEqual(c.year, 2024)
        XCTAssertEqual(c.month, 12)
        XCTAssertEqual(c.day, 6)
        XCTAssertEqual(c.hour, 18)
        XCTAssertEqual(c.minute, 30)
        XCTAssertNil(PhotoInfo.parseDate("no es fecha"))
    }

    func testSpecsText() {
        let info = PhotoInfo(camera: "iPhone 15 Pro", lens: "iPhone 15 Pro back camera 6.86mm f/1.78",
                             focalLength: 24, aperture: 1.78, shutter: 1.0 / 120, iso: 64)
        XCTAssertEqual(info.shutterText, "1/120 s")
        XCTAssertEqual(info.apertureText, "f/1.8")
        XCTAssertEqual(info.isoText, "ISO 64")
        XCTAssertEqual(info.specsLines[0], "iPhone 15 Pro back camera 6.86mm f/1.78")
        XCTAssertEqual(info.specsLines[1], "24 mm  ·  f/1.8  ·  1/120 s  ·  ISO 64")
        XCTAssertEqual(PhotoInfo(shutter: 2).shutterText, "2 s")
        XCTAssertEqual(PhotoInfo().specsLines[1], "Sin datos EXIF")
    }

    func testFinishKeysAreNotSavedInPresets() {
        var p = DevelopParams()
        p[P.contrast] = 0.3
        p[P.frameStyle] = 2
        p[P.stampOn] = 1
        let record = PresetMerge.record(name: "x", from: p)
        XCTAssertEqual(record.values[P.contrast], 0.3)
        XCTAssertNil(record.values[P.frameStyle])
        XCTAssertNil(record.values[P.stampOn])
    }

    func testFinishKeysDoNotRebuildTheColorLUT() {
        var a = DevelopParams()
        a[P.contrast] = 0.2
        var b = a
        b[P.frameStyle] = 3
        b[P.stampOn] = 1
        XCTAssertEqual(a.lutSignature, b.lutSignature)
    }
}
