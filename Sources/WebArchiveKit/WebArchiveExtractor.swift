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
    ///
    /// 途中で失敗したら、それまでに保存した内容を削除する
    /// - Parameters:
    ///   - destination: 存在しないか、空のフォルダー
    ///   - isIncluded: 展開するリソースの条件（省略すると全リソースを展開する）
    /// - Returns: 展開先のパスを含む、展開したリソースの情報
    @discardableResult
    public func extract(
        to destination: URL, where isIncluded: (ResourceEntry) -> Bool = { _ in true }
    ) throws -> [ResourceEntry] {
        let resources = resourcesWithEntries()
        guard resources.contains(where: { isIncluded($0.entry) }) else { throw ExtractionError.noMatchingResources }

        let fileManager = FileManager.default
        let destinationExists = fileManager.fileExists(atPath: destination.path)
        if destinationExists {
            // 既存のファイルの上書きと、シンボリックリンク経由での外部への書き込みを防ぐ
            guard let contents = try? fileManager.contentsOfDirectory(atPath: destination.path), contents.isEmpty else {
                throw ExtractionError.destinationNotEmpty(destination.path)
            }
        }
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        var allocator = ExtractionPathAllocator()
        var entries: [ResourceEntry] = []
        var createdNames: Set<String> = []
        var succeeded = false
        // 一部だけが残ると、再実行したときに展開済みのフォルダーと区別できない
        defer {
            if !succeeded {
                for name in createdNames { try? fileManager.removeItem(at: destination.appending(path: name)) }
                // 別の処理が置いたファイルを巻き込まないよう、空のときだけ削除できるrmdirを使う
                if !destinationExists { rmdir(destination.path) }
            }
        }
        for (resource, original) in resources {
            var entry = original
            // 条件で変わる連番が付かないよう、展開しないリソースにもパスを割り当てる
            let path = allocator.allocate(url: resource.url, mimeType: resource.mimeType, frame: entry.frame)
            guard isIncluded(original) else { continue }
            createdNames.insert(String(path.prefix { $0 != "/" }))
            let file = destination.appending(path: path, directoryHint: .notDirectory)
            try fileManager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try resource.data.write(to: file, options: .withoutOverwriting)
            entry.extractedPath = path
            entries.append(entry)
        }
        createdNames.insert(ExtractionPathAllocator.manifestName)
        let manifest = destination.appending(path: ExtractionPathAllocator.manifestName)
        try entries.prettyJSON().write(to: manifest, options: .withoutOverwriting)
        succeeded = true
        return entries
    }
}
