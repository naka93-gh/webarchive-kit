import Foundation

public enum ExtractionError: Error, Equatable, CustomStringConvertible {
    case destinationNotEmpty(String)
    case noMatchingResources

    public var description: String {
        switch self {
        case .destinationNotEmpty(let path): "展開先が空ではありません: \(path)"
        case .noMatchingResources: "条件に一致するリソースがありません"
        }
    }
}

extension WebArchive {
    /// リソースを元のバイト列のまま保存し、URLなどとの対応表をmanifest.jsonに書く
    /// - Parameters:
    ///   - destination: 存在しないか、空のフォルダー
    ///   - isIncluded: 展開するリソースの条件。省略すると全リソースを展開する
    /// - Returns: 展開先のパスを含む、展開したリソースの情報
    @discardableResult
    public func extract(
        to destination: URL, where isIncluded: (ResourceEntry) -> Bool = { _ in true }
    ) throws -> [ResourceEntry] {
        let resources = resourcesWithEntries()
        guard resources.contains(where: { isIncluded($0.entry) }) else { throw ExtractionError.noMatchingResources }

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
        for (resource, original) in resources {
            var entry = original
            // 条件で変わる連番が付かないよう、展開しないリソースにもパスを割り当てる
            let path = allocator.allocate(url: resource.url, mimeType: resource.mimeType, frame: entry.frame)
            guard isIncluded(original) else { continue }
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
