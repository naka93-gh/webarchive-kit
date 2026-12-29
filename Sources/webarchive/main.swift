import Foundation
import WebArchiveKit

/// CLIのバージョン番号
let version = "0.1.0"

let categoryNames = ResourceCategory.allCases.map(\.rawValue).joined(separator: ", ")

let usage = """
    使い方:
      webarchive info <path>                                 ページの概要を表示
      webarchive list <path> [--type <types>] [--json]       リソースの一覧を表示
      webarchive extract <path> [--type <types>] [-o <dir>]  中身をフォルダーに展開
      webarchive validate <path>                             WebKitが読み込める形式かを検査
      webarchive version, --version                          バージョンを表示

    <path>には、webarchiveか、webarchiveの入ったフォルダーを指定（サブフォルダーも対象）
    <types>には、種類（\(categoryNames)）かMIMEタイプを「,」区切りで指定
    """

struct UsageError: Error {
    let message: String
}

func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func formatSize(_ bytes: Int) -> String {
    bytes.formatted(.byteCount(style: .file, spellsOutZero: false))
}

/// 処理するwebarchive
struct Input {
    let path: String
    /// 指定されたフォルダーからの相対パス（ファイルが直接指定されたときはnil）
    let relativePath: String?

    var url: URL { URL(filePath: path) }
    var messagePrefix: String { relativePath.map { "\($0): " } ?? "" }
}

struct NoArchivesError: Error {
    let path: String
}

func describe(_ error: Error) -> String {
    switch error {
    case let error as InvalidArchiveError: "無効なwebarchiveです: \(error)"
    case let error as ExtractionError: "エラー: \(error)"
    case let error as NoArchivesError: "エラー: webarchiveがありません: \(error.path)"
    default: "エラー: \(error.localizedDescription)"
    }
}

/// 指定されたファイルか、フォルダーの中の全webarchiveを順に処理する
///
/// フォルダーのときは、一部が失敗しても残りを処理する
/// - Returns: すべて成功したか
func forEachArchive(
    at path: String, prepare: ([String]) -> Void = { _ in }, _ body: (Input) throws -> Void
) throws -> Bool {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
        try body(Input(path: path, relativePath: nil))
        return true
    }

    let paths = try findWebArchives(in: URL(filePath: path))
    guard !paths.isEmpty else { throw NoArchivesError(path: path) }
    prepare(paths)
    var failureCount = 0
    for relativePath in paths {
        let input = Input(
            path: (path as NSString).appendingPathComponent(relativePath), relativePath: relativePath)
        do {
            try autoreleasepool { try body(input) }
        } catch {
            printError(input.messagePrefix + describe(error))
            failureCount += 1
        }
    }
    if failureCount > 0 { printError("\(paths.count)件中\(failureCount)件を処理できませんでした") }
    return failureCount == 0
}

func load(_ input: Input) throws -> (archive: WebArchive, warnings: [ArchiveWarning]) {
    var parser = WebArchiveParser()
    let archive = try parser.parse(Data(contentsOf: input.url))
    return (archive, parser.warnings)
}

func loadPrintingWarnings(_ input: Input) throws -> WebArchive {
    let (archive, warnings) = try load(input)
    for warning in warnings { printError("\(input.messagePrefix)警告: \(warning)") }
    return archive
}

func info(_ path: String) throws -> Bool {
    var isFirst = true
    return try forEachArchive(at: path) { input in
        let archive = try loadPrintingWarnings(input)
        if !isFirst { print() }
        isFirst = false
        if let relativePath = input.relativePath { print("ファイル:   \(relativePath)") }
        printInfo(archive)
    }
}

func printInfo(_ archive: WebArchive) {
    let entries = archive.entries
    print("URL:        \(archive.mainResource.url ?? "-")")
    print("タイトル:   \(archive.mainResource.htmlTitle ?? "-")")
    print("リソース数: \(entries.count)")
    print("フレーム数: \(Set(entries.map(\.frame)).count - 1)")
    print("合計:       \(formatSize(entries.reduce(0) { $0 + $1.size }))")
    print("\n種類別:")
    let groups = Dictionary(grouping: entries) { $0.mimeType ?? "-" }
        .map { (type: $0.key, count: $0.value.count, size: $0.value.reduce(0) { $0 + $1.size }) }
        .sorted { ($1.size, $0.type) < ($0.size, $1.type) }
    let rows = groups.map { group in
        let size = formatSize(group.size)
        // 単位は「kB」と「バイト」で文字幅が違うため、数字の部分だけで桁をそろえる
        let number = String(size.prefix { !$0.isLetter })
        return (type: group.type, count: "\(group.count)個", number: number, unit: size.dropFirst(number.count))
    }
    let typeWidth = rows.map(\.type.count).max() ?? 0
    let countWidth = rows.map(\.count.count).max() ?? 0
    let numberWidth = rows.map(\.number.count).max() ?? 0
    for row in rows {
        let type = row.type + padding(row.type, to: typeWidth)
        let count = padding(row.count, to: countWidth) + row.count
        let number = padding(row.number, to: numberWidth) + row.number
        print("  \(type)  \(count)  \(number)\(row.unit)")
    }
}

func padding(_ text: String, to width: Int) -> String {
    String(repeating: " ", count: width - text.count)
}

func parseTypes(_ text: String) throws -> [ResourceTypeFilter] {
    try text.split(separator: ",", omittingEmptySubsequences: false).map { name in
        guard let filter = ResourceTypeFilter(String(name)) else {
            throw UsageError(message: "不明な種類です: \(name)")
        }
        return filter
    }
}

func matches(_ entry: ResourceEntry, _ types: [ResourceTypeFilter]) -> Bool {
    types.isEmpty || types.contains { $0.matches(entry) }
}

/// 一覧の1行分
///
/// フォルダーを処理したときだけ、属するファイルの情報を加える
struct ListItem: Encodable {
    let file: String?
    let entry: ResourceEntry

    private enum CodingKeys: CodingKey {
        case file
    }

    func encode(to encoder: Encoder) throws {
        try entry.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(file, forKey: .file)
    }
}

func list(_ path: String, types: [ResourceTypeFilter], json: Bool) throws -> Bool {
    let header = "FRAME\tSTATUS\tSIZE\tTYPE\tURL"
    var hasJSONItem = false
    let succeeded = try forEachArchive(at: path, prepare: { _ in
        if !json { print("FILE\t" + header) }
    }) { input in
        let entries = try loadPrintingWarnings(input).entries
        if !json && input.relativePath == nil { print(header) }
        for entry in entries where matches(entry, types) {
            if json {
                let data = try ListItem(file: input.relativePath, entry: entry).prettyJSON()
                let item = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: "\n  ")
                print(hasJSONItem ? "," : "[")
                print("  " + item, terminator: "")
                hasJSONItem = true
            } else {
                let columns = [
                    entry.frame.isEmpty ? "-" : entry.frame,
                    entry.statusCode.map(String.init) ?? "-",
                    String(entry.size),
                    entry.mimeType ?? "-",
                    entry.url ?? "-",
                ]
                print(((input.relativePath.map { [$0] } ?? []) + columns).joined(separator: "\t"))
            }
        }
    }
    if json { print(hasJSONItem ? "\n]" : "[]") }
    return succeeded
}

/// 他のアーカイブの展開先と重なるときだけ、フォルダー名に連番を付ける
func extractionPaths(_ paths: [String], inPlace: Bool) -> [String: String] {
    func key(_ path: String) -> String {
        path.folding(options: .caseInsensitive, locale: nil)
    }

    let names = paths.map { ($0 as NSString).deletingPathExtension }
    let reserved = Set(names.map(key))
    var used: Set<String> = []
    // 入力と同じ場所では、既存の同名フォルダーを従来どおりスキップする
    if !inPlace {
        for name in names {
            var parent = (name as NSString).deletingLastPathComponent
            while !parent.isEmpty {
                used.insert(key(parent))
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
    }

    var result: [String: String] = [:]
    for (path, name) in zip(paths, names) {
        var candidate = name
        if used.contains(key(name)) {
            var number = 2
            repeat {
                candidate = "\(name)-\(number)"
                number += 1
            } while reserved.contains(key(candidate)) || used.contains(key(candidate))
        }
        used.insert(key(candidate))
        result[path] = candidate
    }
    return result
}

func extract(_ path: String, types: [ResourceTypeFilter], output: String?) throws -> Bool {
    var counts = (extracted: 0, skipped: 0, failed: 0)
    let root = output ?? "."
    let directory = URL(filePath: root)
    var destinations: [String: String] = [:]
    let completed = try forEachArchive(at: path, prepare: { paths in
        let inPlace = directory.resolvingSymlinksInPath().path == URL(filePath: path).resolvingSymlinksInPath().path
        destinations = extractionPaths(paths, inPlace: inPlace)
    }) { input in
        guard let relativePath = input.relativePath else {
            let destination = URL(filePath: output ?? input.url.deletingPathExtension().lastPathComponent)
            let entries = try loadPrintingWarnings(input).extract(to: destination) { matches($0, types) }
            print("\(entries.count)個のファイルを展開しました: \(destination.path)")
            return
        }

        if counts == (0, 0, 0) { print("展開先: \(root)\n") }
        let original = (relativePath as NSString).deletingPathExtension
        let name = destinations[relativePath] ?? original
        let destination = directory.appending(path: name)
        let label = name == original ? relativePath : "\(relativePath) → \(name)"
        do {
            let (archive, warnings) = try load(input)
            let entries = try archive.extract(to: destination) { matches($0, types) }
            let warningCount = warnings.isEmpty ? "" : "、警告\(warnings.count)件"
            print("[ok]    \(label)（\(entries.count)個\(warningCount)）")
            for warning in warnings { print("        警告: \(warning)") }
            counts.extracted += 1
        } catch ExtractionError.destinationNotEmpty {
            // 途中で止まった展開や、一部の種類だけの展開かもしれないため、「展開済み」とは表示しない
            let reason = isUnrelatedFolder(destination, besides: input)
                ? "同名のフォルダーがあるため展開できません。-oで別の展開先を指定してください" : "展開先あり"
            print("[skip]  \(label)（\(reason)）")
            counts.skipped += 1
        } catch ExtractionError.noMatchingResources {
            print("[skip]  \(label)（該当なし）")
            counts.skipped += 1
        } catch {
            let reason = (error as? InvalidArchiveError)?.description ?? error.localizedDescription
            print("[error] \(relativePath): \(reason)")
            counts.failed += 1
        }
    }
    if counts != (0, 0, 0) {
        print("\n展開 \(counts.extracted)件、スキップ \(counts.skipped)件、失敗 \(counts.failed)件")
    }
    return completed && counts.failed == 0
}

/// 展開先が、展開結果ではなく、入力と並んで置かれていた同名のフォルダーかを判定する
func isUnrelatedFolder(_ destination: URL, besides input: Input) -> Bool {
    let sibling = input.url.deletingPathExtension()
    return destination.resolvingSymlinksInPath().path == sibling.resolvingSymlinksInPath().path
        && !FileManager.default.fileExists(atPath: destination.appending(path: "manifest.json").path)
}

func validate(_ path: String) throws -> Bool {
    var allValid = true
    let completed = try forEachArchive(at: path) { input in
        // 無効な結果も検査の結果なので、保存や検索で抜け落ちないよう、標準出力に出す
        do {
            let (_, warnings) = try load(input)
            print("[valid]   \(input.path)" + (warnings.isEmpty ? "" : "（警告\(warnings.count)件）"))
            for warning in warnings { print("          警告: \(warning)") }
        } catch let error as InvalidArchiveError {
            print("[invalid] \(input.path): \(error)")
            allValid = false
        } catch {
            print("[error]   \(input.path): \(error.localizedDescription)")
            allValid = false
        }
    }
    return completed && allValid
}

/// - Returns: すべてのファイルを処理でき、検査では有効だったか
func run(_ arguments: [String]) throws -> Bool {
    guard let command = arguments.first else { throw UsageError(message: "コマンドを指定してください") }
    if ["-h", "--help", "help"].contains(command) {
        print(usage)
        return true
    }
    if ["--version", "version"].contains(command) {
        print("webarchive \(version)")
        return true
    }

    var files: [String] = []
    var output: String?
    var json = false
    var types: [ResourceTypeFilter] = []
    var rest = arguments.dropFirst()
    while let argument = rest.popFirst() {
        switch (command, argument) {
        case ("list", "--json"):
            json = true
        case ("list", "--type"), ("extract", "--type"):
            guard let value = rest.popFirst() else { throw UsageError(message: "\(argument)には種類が必要です") }
            types += try parseTypes(value)
        case ("extract", "-o"), ("extract", "--output"):
            guard let value = rest.popFirst() else { throw UsageError(message: "\(argument)には展開先が必要です") }
            output = value
        case (_, _) where argument.hasPrefix("-"):
            throw UsageError(message: "不明なオプションです: \(argument)")
        default:
            files.append(argument)
        }
    }
    guard ["info", "list", "extract", "validate"].contains(command) else {
        throw UsageError(message: "不明なコマンドです: \(command)")
    }
    guard files.count == 1 else { throw UsageError(message: "ファイルかフォルダーを1つ指定してください") }

    switch command {
    case "info": return try info(files[0])
    case "list": return try list(files[0], types: types, json: json)
    case "extract": return try extract(files[0], types: types, output: output)
    default: return try validate(files[0])
    }
}

do {
    exit(try run(Array(CommandLine.arguments.dropFirst())) ? 0 : 1)
} catch let error as UsageError {
    printError("\(error.message)\n\n\(usage)")
    exit(2)
} catch {
    printError(describe(error))
    exit(1)
}
