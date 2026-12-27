import Foundation

public enum ExtractionError: Error, Equatable, CustomStringConvertible {
    case destinationNotEmpty(String)

    public var description: String {
        switch self {
        case .destinationNotEmpty(let path): "展開先が空ではありません: \(path)"
        }
    }
}

extension WebArchive {
    /// 全リソースを元のバイト列のまま保存し、URLなどとの対応表をmanifest.jsonに書く
    /// - Parameter destination: 存在しないか、空のフォルダー
    /// - Returns: 展開先のパスを含む、全リソースの情報
    @discardableResult
    public func extract(to destination: URL) throws -> [ResourceEntry] {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            // 既存のファイルの上書きと、シンボリックリンク経由での外部への書き込みを防ぐ
            guard let contents = try? fileManager.contentsOfDirectory(atPath: destination.path), contents.isEmpty else {
                throw ExtractionError.destinationNotEmpty(destination.path)
            }
        }
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        var allocator = ExtractionPathAllocator()
        var entries: [ResourceEntry] = []
        for (resource, original) in resourcesWithEntries() {
            var entry = original
            let path = allocator.allocate(url: resource.url, mimeType: resource.mimeType, frame: entry.frame)
            let file = destination.appending(path: path, directoryHint: .notDirectory)
            try fileManager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try resource.data.write(to: file, options: .withoutOverwriting)
            entry.extractedPath = path
            entries.append(entry)
        }
        let manifest = destination.appending(path: ExtractionPathAllocator.manifestName)
        try entries.prettyJSON().write(to: manifest, options: .withoutOverwriting)
        return entries
    }
}
