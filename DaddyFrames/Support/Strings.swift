import Foundation

/// Texto localizado (los textos viven en Resources/es.lproj/Localizable.strings).
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}
