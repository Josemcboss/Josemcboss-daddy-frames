import Foundation

/// Convierte archivos (.xmp, .dng, .lrtemplate, .zip) en presets. Sin red, sin assets de Adobe.
enum PresetImporter {
    struct Report {
        var presets: [PresetRecord] = []
        var skipped = 0
    }

    static let supportedExtensions: Set<String> = ["xmp", "dng", "lrtemplate", "zip", PresetFile.fileExtension]

    static func report(data: Data, filename: String) -> Report {
        let ext = (filename as NSString).pathExtension.lowercased()
        let base = ((filename as NSString).lastPathComponent as NSString).deletingPathExtension
        var report = Report()
        if ext == "zip" {
            for entry in ZipReader.entries(data) {
                let entryExt = (entry.name as NSString).pathExtension.lowercased()
                guard ["xmp", "dng", "lrtemplate", PresetFile.fileExtension].contains(entryExt) else { continue }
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
        if ext == PresetFile.fileExtension {
            guard var r = PresetFile.decode(data) else { return nil }
            r.collection = collection
            if r.name.isEmpty { r.name = fallbackName }
            return r
        }
        switch ext {
        case "xmp", "dng":
            var blocks = XMPPresetParser.packets(in: data)
            if blocks.isEmpty && ext == "xmp" { blocks = [data] }
            for block in blocks {
                if let r = XMPPresetParser.parse(block), CRSMapper.map(r).hasContent {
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
        guard mapped.hasContent else { return nil }
        let name = (raw.name?.isEmpty == false ? raw.name! : fallbackName)
        return PresetRecord(id: UUID().uuidString, name: name, collection: collection, favorite: false,
                            values: mapped.values, curves: mapped.curves, warnings: mapped.warnings,
                            source: ext, created: Date(), masks: mapped.masks.isEmpty ? nil : mapped.masks)
    }
}
