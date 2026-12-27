import Foundation
import UniformTypeIdentifiers

/// 複数のMIMEタイプをまとめた、リソースの種類
public enum ResourceCategory: String, CaseIterable, Sendable {
    case html
    case css
    case js
    case image
    case font

    init?(mimeType: String) {
        switch mimeType {
        case "text/html", "application/xhtml+xml": self = .html
        case "text/css": self = .css
        case "text/javascript", "application/javascript", "application/x-javascript": self = .js
        case _ where mimeType.hasPrefix("image/"): self = .image
        // font/*が標準になる前の表記も、サーバーによっては使われている
        case "application/vnd.ms-fontobject": self = .font
        case _ where ["font/", "application/font-", "application/x-font-"].contains(where: mimeType.hasPrefix):
            self = .font
        default: return nil
        }
    }
}

/// リソースを種類で絞り込む条件
public enum ResourceTypeFilter: Equatable, Sendable {
    case category(ResourceCategory)
    case mimeType(String)

    /// 種類の名前か、「/」を含むMIMEタイプから生成する
    /// - Returns: 種類の名前が不明ならnil
    public init?(_ text: String) {
        if text.contains("/") {
            self = .mimeType(Self.essence(of: text))
        } else if let category = ResourceCategory(rawValue: text.lowercased()) {
            self = .category(category)
        } else {
            return nil
        }
    }

    /// リソースが条件に一致するかを判定する
    public func matches(_ entry: ResourceEntry) -> Bool {
        let recorded = entry.mimeType.map(Self.essence)
        switch self {
        case .mimeType(let expected):
            return recorded == expected
        case .category(let expected):
            // フォントや画像を、種類を示さない汎用のMIMEタイプで配信するサーバーがある
            let isGeneric = ["", "application/octet-stream", "binary/octet-stream"].contains(recorded ?? "")
            let actual = isGeneric
                ? Self.category(forExtensionOf: entry.url) : recorded.flatMap(ResourceCategory.init(mimeType:))
            return actual == expected
        }
    }

    private static func essence(of mimeType: String) -> String {
        mimeType.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
    }

    private static func category(forExtensionOf url: String?) -> ResourceCategory? {
        guard let url, let path = URLComponents(string: url)?.path else { return nil }
        let pathExtension = (path as NSString).pathExtension.lowercased()
        // macOSにはWebフォントの型が登録されておらず、UTTypeでは判定できない
        if ["woff", "woff2", "eot"].contains(pathExtension) { return .font }
        return UTType(filenameExtension: pathExtension)?.preferredMIMEType
            .flatMap { ResourceCategory(mimeType: $0.lowercased()) }
    }
}
