import Foundation

extension WebResource {
    /// HTMLのtitle要素の内容
    public var htmlTitle: String? {
        guard mimeType?.lowercased().contains("html") == true,
            let match = decodedText.firstMatch(of: /<title(?:\s[^>]*)?>(.*?)<\/title\s*>/.ignoresCase().dotMatchesNewlines())
        else { return nil }
        let raw = String(match.1)
        let unescaped = CFXMLCreateStringByUnescapingEntities(nil, raw as CFString, nil) as String? ?? raw
        let title = unescaped.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty ? nil : title
    }

    private var decodedText: String {
        if let textEncodingName {
            var encoding = CFStringConvertIANACharSetNameToEncoding(textEncodingName as CFString)
            // 厳密なShift_JISだと、「①」などの機種依存文字が1つあるだけで全体を変換できない
            if encoding == CFStringEncoding(CFStringEncodings.shiftJIS.rawValue) {
                encoding = CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)
            }
            if encoding != kCFStringEncodingInvalidId,
                let text = String(
                    data: data, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding)))
            {
                return text
            }
        }
        return String(decoding: data, as: UTF8.self)
    }
}
