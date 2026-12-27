import Foundation

/// フォルダーの中のwebarchiveを、サブフォルダーも含めて探す
/// - Returns: フォルダーからの相対パスを名前順に並べたもの
public func findWebArchives(in directory: URL) throws -> [String] {
    var failure: Error?
    let enumerator = FileManager.default.enumerator(
        // シンボリックリンクのままだと、リンク先の中身が列挙されない
        at: directory.resolvingSymlinksInPath(),
        includingPropertiesForKeys: [.isDirectoryKey],
        // 隠しファイルには、macOSが外部ディスクに置く「._」で始まる管理用のファイルも含まれる
        options: [.skipsHiddenFiles, .producesRelativePathURLs],
        errorHandler: { _, error in
            failure = error
            return false
        })
    var paths: [String] = []
    while let url = enumerator?.nextObject() as? URL {
        guard url.pathExtension.lowercased() == "webarchive",
            try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory != true
        else { continue }
        paths.append(url.relativePath)
    }
    // 読めないフォルダーを黙って飛ばすと、処理の漏れに気づけない
    if let failure { throw failure }
    return paths.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
}
