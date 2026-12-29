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
        var createdFiles: [URL] = []
        var createdDirectories: [URL] = []
        var succeeded = false
        // 一部だけが残ると、再実行したときに展開済みのフォルダーと区別できない
        defer {
            if !succeeded {
                // 別の処理が置いたファイルを巻き込まないよう、作成したファイルと空のフォルダーだけを削除する
                for file in createdFiles { unlink(file.path) }
                for directory in createdDirectories.reversed() { rmdir(directory.path) }
                if !destinationExists { rmdir(destination.path) }
            }
        }

        func createDirectory(_ directory: URL) throws {
            guard !fileManager.fileExists(atPath: directory.path) else { return }
            let parent = directory.deletingLastPathComponent()
            if parent.path != directory.path { try createDirectory(parent) }
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: false)
            createdDirectories.append(directory)
        }

        for (resource, original) in resources {
            var entry = original
            // 条件で変わる連番が付かないよう、展開しないリソースにもパスを割り当てる
            let path = allocator.allocate(url: resource.url, mimeType: resource.mimeType, frame: entry.frame)
            guard isIncluded(original) else { continue }
            let file = destination.appending(path: path, directoryHint: .notDirectory)
            try createDirectory(file.deletingLastPathComponent())
            try resource.data.write(to: file, options: .withoutOverwriting)
            createdFiles.append(file)
            entry.extractedPath = path
            entries.append(entry)
        }
        let manifest = destination.appending(path: ExtractionPathAllocator.manifestName)
        try entries.prettyJSON().write(to: manifest, options: .withoutOverwriting)
        succeeded = true
        return entries
    }
}
