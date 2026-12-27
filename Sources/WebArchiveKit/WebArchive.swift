import Foundation

/// webarchiveに格納された1ページ分の内容
public struct WebArchive: Sendable {
    public let mainResource: WebResource
    public let subresources: [WebResource]
    public let subframes: [WebArchive]
}

/// HTML、画像、CSSなど、1つのファイルに相当する内容
public struct WebResource: Sendable {
    public let data: Data
    public let url: String?
    public let mimeType: String?
    public let textEncodingName: String?
    public let frameName: String?
    /// Safariが保存時に割り当てた相対パス
    public let filePath: String?
    public let response: URLResponse?
}

/// WebKitがアーカイブ全体を無効とみなす問題
public struct InvalidArchiveError: Error, Equatable, CustomStringConvertible {
    public let location: String
    public let reason: String

    public var description: String {
        location.isEmpty ? reason : "\(location): \(reason)"
    }
}

/// アーカイブは読めるが、一部が失われるか不完全になる問題
public struct ArchiveWarning: Equatable, Sendable, CustomStringConvertible {
    public let location: String
    public let reason: String

    public var description: String { "\(location): \(reason)" }
}
