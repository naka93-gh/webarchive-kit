import Foundation

extension WebResource {
    /// HTMLのtitle要素の内容
    public var htmlTitle: String? {
        guard mimeType?.lowercased().contains("html") == true, let raw = Self.titleContent(in: decodedText)
        else { return nil }
        let title = Self.decodingCharacterReferences(in: raw).split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return title.isEmpty ? nil : title
    }

    private static func titleContent(in html: String) -> String? {
        // コメントやスクリプト内のタグを読み飛ばし、SVGやテンプレートの入れ子を追跡する
        let pattern = #/
            <!--.*?-->
            | <(script|style|textarea)(?:\s[^>]*)?>.*?</\1\s*>
            | <(/?)(svg|template)(?=[\s/>])(?:[^>"']|"[^"]*"|'[^']*')*>
            | <title(?:\s[^>]*)?>(.*?)</title\s*>
            /#.ignoresCase().dotMatchesNewlines()
        var rest = html[...]
        var containers: [String] = []
        while let match = rest.firstMatch(of: pattern) {
            if let tag = match.3?.lowercased() {
                if match.2 == "/" {
                    if containers.last == tag { containers.removeLast() }
                } else if !match.0.hasSuffix("/>") {
                    containers.append(tag)
                }
            } else if containers.isEmpty, let title = match.4 {
                return String(title)
            }
            rest = rest[match.range.upperBound...]
        }
        return nil
    }

    private static func decodingCharacterReferences(in text: String) -> String {
        // CFXMLCreateStringByUnescapingEntitiesは、「&nbsp;」などのHTMLの名前や、単独の「&」より後ろを変換できない
        text.replacing(/&(?:#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);/) { match in
            // 空白に変換される文字が前後の整形で失われないよう、「x」と「y」で挟む
            let document = try? XMLDocument(xmlString: "<p>x\(match.output)y</p>", options: .documentTidyHTML)
            guard let text = document?.rootElement()?.stringValue, text.hasPrefix("x"), text.hasSuffix("y\n") else {
                return String(match.output)
            }
            return String(String.UnicodeScalarView(text.unicodeScalars.dropFirst().dropLast(2)))
        }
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
