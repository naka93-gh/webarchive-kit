import Foundation

/// 一覧とmanifest.jsonに出力する、1リソース分の情報
public struct ResourceEntry: Encodable, Sendable {
    public enum Kind: String, Encodable, Sendable {
        case main
        case subresource
    }

    /// 属するフレームの位置
    ///
    /// 最上位のページは空文字列、その2番目のiframeの1番目のiframeは「2/1」
    public let frame: String
    public let kind: Kind
    public let url: String?
    public let mimeType: String?
    public let textEncodingName: String?
    public let frameName: String?
    public let filePath: String?
    public let size: Int
    public let statusCode: Int?
    public let headers: [String: String]?
    /// 展開先のフォルダーからの相対パス（展開していなければnil）
    public internal(set) var extractedPath: String?

    init(_ resource: WebResource, kind: Kind, frame: String) {
        let http = resource.response as? HTTPURLResponse
        self.frame = frame
        self.kind = kind
        url = resource.url
        mimeType = resource.mimeType
        textEncodingName = resource.textEncodingName
        frameName = resource.frameName
        filePath = resource.filePath
        size = resource.data.count
        statusCode = http?.statusCode
        headers = http.map { response in
            Dictionary(
                response.allHeaderFields.map { ("\($0.key)", "\($0.value)") },
                uniquingKeysWith: { first, _ in first })
        }
    }
}

extension WebArchive {
    /// iframeの中も含む全リソースを、格納順に列挙する
    public var entries: [ResourceEntry] {
        resourcesWithEntries().map(\.entry)
    }

    func resourcesWithEntries(frame: String = "") -> [(resource: WebResource, entry: ResourceEntry)] {
        var result = [(mainResource, ResourceEntry(mainResource, kind: .main, frame: frame))]
        result += subresources.map { ($0, ResourceEntry($0, kind: .subresource, frame: frame)) }
        for (index, subframe) in subframes.enumerated() {
            let number = String(index + 1)
            result += subframe.resourcesWithEntries(frame: frame.isEmpty ? number : "\(frame)/\(number)")
        }
        return result
    }
}

extension Encodable {
    /// 差分を比較しやすいよう、キーの順序を固定したJSONに変換する
    package func prettyJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
