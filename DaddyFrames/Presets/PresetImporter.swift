import Foundation

/// Convierte archivos (.xmp, .dng, .lrtemplate, .zip) en presets. Sin red, sin assets de Adobe.
enum PresetImporter {
    struct Report {
        var presets: [PresetRecord] = []
        var skipped = 0
    }

    static let supportedExtensions: Set<String> = ["xmp", "dng", "lrtemplate", "zip"]

    static func report(data: Data, filename: String) -> Report {
        let ext = (filename as NSString).pathExtension.lowercased()
        let base = ((filename as NSString).lastPathComponent as NSString).deletingPathExtension
        var report = Report()
        if ext == "zip" {
            for entry in ZipReader.entries(data) {
                let entryExt = (entry.name as NSString).pathExtension.lowercased()
                guard ["xmp", "dng", "lrtemplate"].contains(entryExt) else { continue }
                let name = ((entry.name as NSString).lastPathComponent as NSString).deletingPathExtension
                if name.hasPrefix(".") { continue }
                let folder = ((entry.name as NSString).deletingLastPathComponent as NSString).lastPathComponent
                let collection = folder.isEmpty ? base : folder
                if let rec = record(data: entry.data, ext: entryExt, name: name, collection: collection) {
                    report.presets.append(rec)
                } else {
                    report.skipped += 1
                }
            }
        } else if let rec = record(data: data, ext: ext, name: base, collection: PresetRecord.defaultCollection) {
            report.presets.append(rec)
        } else {
            report.skipped += 1
        }
        return report
    }

    static func record(data: Data, ext: String, name fallbackName: String, collection: String) -> PresetRecord? {
        var raw: RawPreset?
        switch ext {
        case "xmp", "dng":
            var blocks = XMPPresetParser.packets(in: data)
            if blocks.isEmpty && ext == "xmp" { blocks = [data] }
            for block in blocks {
                if let r = XMPPresetParser.parse(block), !CRSMapper.map(r).values.isEmpty || !CRSMapper.map(r).curves.isEmpty {
                    raw = r
                    break
                }
            }
        case "lrtemplate":
            raw = LRTemplateParser.parse(data)
        default:
            return nil
        }
        guard let raw else { return nil }
        let mapped = CRSMapper.map(raw)
        guard !mapped.values.isEmpty || !mapped.curves.isEmpty else { return nil }
        let name = (raw.name?.isEmpty == false ? raw.name! : fallbackName)
        return PresetRecord(id: UUID().uuidString, name: name, collection: collection, favorite: false,
                            values: mapped.values, curves: mapped.curves, warnings: mapped.warnings,
                            source: ext, created: Date())
    }
}
