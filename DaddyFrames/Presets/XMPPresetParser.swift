import Foundation

/// Lo que se lee de un preset de Lightroom antes de convertirlo a nuestros parámetros.
/// Las claves van sin el prefijo "crs:" (las extensiones propias conservan "df:").
struct RawPreset {
    var name: String?
    var scalars: [String: String] = [:]
    var lists: [String: [String]] = [:]
    var usesAdobeProfile = false
    var hasLocalAdjustments = false
    var localMasks: [LocalMask] = []
    var unsupportedLocal = 0

    func num(_ key: String) -> Double? {
        guard let s = scalars[key]?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return Double(s)
    }

    func flag(_ key: String) -> Bool {
        scalars[key]?.trimmingCharacters(in: .whitespaces).lowercased() == "true"
    }
}

/// Lee el bloque XMP (atributos y elementos crs:) de un .xmp o de un .dng con preset incrustado.
final class XMPPresetParser: NSObject, XMLParserDelegate {
    private var raw = RawPreset()
    private var skipDepth = 0
    private var currentName: String?      // nombre calificado, p. ej. "crs:ToneCurvePV2012"
    private var currentText = ""
    private var currentItems: [String] = []
    private var inItem = false
    private var itemText = ""

    private static let profileElements: Set<String> = ["crs:Look"]
    private static let localElements: Set<String> = [
        "crs:MaskGroupBasedCorrections", "crs:GradientBasedCorrections", "crs:PaintBasedCorrections",
        "crs:CircularGradientBasedCorrections", "crs:RetouchAreas", "crs:Mask"
    ]

    static func parse(_ data: Data) -> RawPreset? {
        let parser = XMLParser(data: data)
        let handler = XMPPresetParser()
        parser.delegate = handler
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else { return nil }
        var raw = handler.raw
        if raw.hasLocalAdjustments {
            let local = LRMaskParser.parse(data)
            raw.localMasks = local.masks
            raw.unsupportedLocal = local.unsupported
        }
        raw.name = raw.lists["Name"]?.first ?? raw.scalars["Name"]
        return raw
    }

    /// Todos los bloques <x:xmpmeta> de un archivo (un .dng puede traer varios).
    static func packets(in data: Data) -> [Data] {
        let open = Data("<x:xmpmeta".utf8)
        let close = Data("</x:xmpmeta>".utf8)
        var out: [Data] = []
        var cursor = data.startIndex
        while cursor < data.endIndex, let start = data.range(of: open, in: cursor..<data.endIndex) {
            guard let end = data.range(of: close, in: start.lowerBound..<data.endIndex) else { break }
            out.append(data.subdata(in: start.lowerBound..<end.upperBound))
            cursor = end.upperBound
        }
        return out
    }

    private func storeKey(_ qualified: String) -> String {
        qualified.hasPrefix("crs:") ? String(qualified.dropFirst(4)) : qualified
    }

    // MARK: XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if skipDepth > 0 { skipDepth += 1; return }
        if Self.profileElements.contains(elementName) { raw.usesAdobeProfile = true; skipDepth = 1; return }
        if Self.localElements.contains(elementName) { raw.hasLocalAdjustments = true; skipDepth = 1; return }

        for (k, v) in attributeDict {
            if k.hasPrefix("crs:") { raw.scalars[String(k.dropFirst(4))] = v }
            else if k.hasPrefix("df:") { raw.scalars[k] = v }
        }
        if elementName.hasPrefix("crs:") || elementName.hasPrefix("df:") {
            if currentName == nil {
                currentName = elementName
                currentText = ""
                currentItems = []
            }
        } else if elementName == "rdf:li", currentName != nil {
            inItem = true
            itemText = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if skipDepth > 0 { return }
        if inItem { itemText += string } else if currentName != nil { currentText += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if skipDepth > 0 { skipDepth -= 1; return }
        if elementName == "rdf:li", inItem {
            currentItems.append(itemText.trimmingCharacters(in: .whitespacesAndNewlines))
            inItem = false
        } else if let name = currentName, elementName == name {
            let key = storeKey(name)
            if !currentItems.isEmpty {
                raw.lists[key] = currentItems
            } else {
                let t = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { raw.scalars[key] = t }
            }
            currentName = nil
        }
    }
}
