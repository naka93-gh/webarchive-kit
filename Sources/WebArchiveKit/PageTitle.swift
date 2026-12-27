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
            let encoding = CFStringConvertIANACharSetNameToEncoding(textEncodingName as CFString)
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
