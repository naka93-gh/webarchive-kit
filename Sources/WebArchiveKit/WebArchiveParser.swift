import Foundation

/// webarchiveを、WebKitのLegacyWebArchive.cppと同じ受理条件で読み込む
public struct WebArchiveParser {
    public private(set) var warnings: [ArchiveWarning] = []

    public init() {}

    public mutating func parse(_ data: Data) throws -> WebArchive {
        warnings.removeAll(keepingCapacity: true)
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        } catch {
            throw InvalidArchiveError(location: "", reason: "plistとして読み込めません")
        }
        guard let root = plist as? NSDictionary else {
            throw InvalidArchiveError(location: "", reason: "最上位が辞書ではありません")
        }
        return try parseArchive(root, at: "")
    }

    private mutating func parseArchive(_ dictionary: NSDictionary, at prefix: String) throws -> WebArchive {
        let mainLocation = prefix + "WebMainResource"
        guard let mainValue = dictionary["WebMainResource"] else {
            throw InvalidArchiveError(location: mainLocation, reason: "必須の項目がありません")
        }
        guard let mainDictionary = mainValue as? NSDictionary else {
            throw InvalidArchiveError(location: mainLocation, reason: "辞書ではありません")
        }
        let mainResource = try parseResource(mainDictionary, at: mainLocation)
        guard mainResource.mimeType != nil else {
            throw InvalidArchiveError(location: mainLocation + ".WebResourceMIMEType", reason: "必須の項目がありません")
        }

        var subresources: [WebResource] = []
        for (location, item) in try dictionaries(in: dictionary, key: "WebSubresources", prefix: prefix) {
            do {
                subresources.append(try parseResource(item, at: location))
            } catch let error as InvalidArchiveError {
                warnSkipped(error)
            }
        }

        var subframes: [WebArchive] = []
        for (location, item) in try dictionaries(in: dictionary, key: "WebSubframeArchives", prefix: prefix) {
            do {
                subframes.append(try parseArchive(item, at: location + "."))
            } catch let error as InvalidArchiveError {
                warnSkipped(error)
            }
        }

        return WebArchive(mainResource: mainResource, subresources: subresources, subframes: subframes)
    }

    private mutating func parseResource(_ dictionary: NSDictionary, at location: String) throws -> WebResource {
        let data = try value(Data.self, in: dictionary, key: "WebResourceData", at: location, typeName: "データ")
        let frameName = try string(in: dictionary, key: "WebResourceFrameName", at: location)
        let mimeType = try string(in: dictionary, key: "WebResourceMIMEType", at: location)
        let url = try string(in: dictionary, key: "WebResourceURL", at: location)
        let textEncodingName = try string(in: dictionary, key: "WebResourceTextEncodingName", at: location)
        let responseData = try value(
            Data.self, in: dictionary, key: "WebResourceResponse", at: location, typeName: "データ")
        // WebKitはレスポンスが無いとき、バージョンの型を検査しない
        let responseVersion = responseData == nil
            ? nil : try string(in: dictionary, key: "WebResourceResponseVersion", at: location)
        let filePath = try string(in: dictionary, key: "WebResourceFilePath", at: location)

        if data == nil {
            warnings.append(ArchiveWarning(location: location + ".WebResourceData", reason: "項目が無いため、空の内容として扱います"))
        }
        if url == nil {
            warnings.append(ArchiveWarning(location: location + ".WebResourceURL", reason: "項目がありません"))
        }

        return WebResource(
            data: data ?? Data(),
            url: url,
            mimeType: mimeType,
            textEncodingName: textEncodingName,
            frameName: frameName,
            filePath: filePath,
            response: responseData.flatMap {
                decodeResponse($0, version: responseVersion, at: location + ".WebResourceResponse")
            }
        )
    }

    private mutating func decodeResponse(_ data: Data, version: String?, at location: String) -> URLResponse? {
        // バージョン付きの形式は、WebKitのソースに「まだ存在しない」と書かれている
        if let version {
            warnings.append(ArchiveWarning(location: location, reason: "未知の形式（バージョン\(version)）のため読み飛ばします"))
            return nil
        }
        if let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) {
            // 既定のままだと、壊れたデータでSwiftから捕捉できない例外が発生しうる
            unarchiver.decodingFailurePolicy = .setErrorAndReturn
            defer { unarchiver.finishDecoding() }
            if let response = unarchiver.decodeObject(of: URLResponse.self, forKey: "WebResourceResponse") {
                return response
            }
        }
        warnings.append(ArchiveWarning(location: location, reason: "HTTPレスポンスを復元できないため読み飛ばします"))
        return nil
    }

    private func dictionaries(
        in dictionary: NSDictionary, key: String, prefix: String
    ) throws -> [(location: String, item: NSDictionary)] {
        guard let value = dictionary[key] else { return [] }
        guard let array = value as? NSArray else {
            throw InvalidArchiveError(location: prefix + key, reason: "配列ではありません")
        }
        return try array.enumerated().map { index, element in
            let location = "\(prefix)\(key)[\(index)]"
            guard let item = element as? NSDictionary else {
                throw InvalidArchiveError(location: location, reason: "辞書ではありません")
            }
            return (location, item)
        }
    }

    private func string(in dictionary: NSDictionary, key: String, at location: String) throws -> String? {
        try value(String.self, in: dictionary, key: key, at: location, typeName: "文字列")
    }

    private func value<T>(
        _ type: T.Type, in dictionary: NSDictionary, key: String, at location: String, typeName: String
    ) throws -> T? {
        guard let value = dictionary[key] else { return nil }
        guard let typed = value as? T else {
            throw InvalidArchiveError(location: "\(location).\(key)", reason: "\(typeName)ではありません")
        }
        return typed
    }

    private mutating func warnSkipped(_ error: InvalidArchiveError) {
        warnings.append(ArchiveWarning(location: error.location, reason: error.reason + "（この要素を読み飛ばします）"))
    }
}
