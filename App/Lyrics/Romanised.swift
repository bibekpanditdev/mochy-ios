import Foundation

/// How a line reads in Latin letters.
enum Romanised {
    static func isJapanese(_ text: String) -> Bool { text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) } }

    /// Nil for a line that is in Latin letters already.
    static func line(_ text: String, japanese: Bool) -> String? {
        // The second range holds Latin letters with two accents, as in Vietnamese.
        guard text.unicodeScalars.contains(where: { $0.value > 0x036F && !(0x1E00...0x1EFF).contains($0.value) && $0.properties.isAlphabetic }) else { return nil }
        let latin = japanese ? readings(text) : text.applyingTransform(.toLatin, reverse: false)
        return latin?.applyingTransform(.stripDiacritics, reverse: false)
    }

    /// The general transform reads Japanese characters as Chinese, so Japanese goes word by word through the tokenizer.
    private static func readings(_ text: String) -> String {
        let whole = text as NSString
        let words = CFStringTokenizerCreate(nil, whole as CFString, CFRange(location: 0, length: whole.length), kCFStringTokenizerUnitWord, Locale(identifier: "ja") as CFLocale)
        var out: [String] = []
        while !CFStringTokenizerAdvanceToNextToken(words).isEmpty {
            let range = CFStringTokenizerGetCurrentTokenRange(words)
            let latin = CFStringTokenizerCopyCurrentTokenAttribute(words, kCFStringTokenizerAttributeLatinTranscription) as? String
            out.append(latin ?? whole.substring(with: NSRange(location: range.location, length: range.length)))
        }
        return out.joined(separator: " ")
    }
}
