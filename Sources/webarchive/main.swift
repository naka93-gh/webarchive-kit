import Foundation
import WebArchiveKit

/// CLIのバージョン番号
let version = "0.1.0"

let categoryNames = ResourceCategory.allCases.map(\.rawValue).joined(separator: ", ")

let usage = """
    使い方:
      webarchive info <file>                                 ページの概要を表示
      webarchive list <file> [--type <types>] [--json]       リソースの一覧を表示
      webarchive extract <file> [--type <types>] [-o <dir>]  中身をフォルダーに展開
      webarchive validate <file>                             WebKitが読み込める形式かを検査
      webarchive version                                     バージョンを表示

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

func load(_ path: String) throws -> (archive: WebArchive, warnings: [ArchiveWarning]) {
    var parser = WebArchiveParser()
    let archive = try parser.parse(Data(contentsOf: URL(filePath: path)))
    return (archive, parser.warnings)
}

func loadPrintingWarnings(_ path: String) throws -> WebArchive {
    let (archive, warnings) = try load(path)
    for warning in warnings { printError("警告: \(warning)") }
    return archive
}

func info(_ path: String) throws {
    let archive = try loadPrintingWarnings(path)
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
    for group in groups {
        print("  \(group.type)\t\(group.count)個\t\(formatSize(group.size))")
    }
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

func list(_ path: String, types: [ResourceTypeFilter], json: Bool) throws {
    let entries = try loadPrintingWarnings(path).entries.filter { matches($0, types) }
    if json {
        print(String(decoding: try entries.prettyJSON(), as: UTF8.self))
        return
    }
    print("FRAME\tSTATUS\tSIZE\tTYPE\tURL")
    for entry in entries {
        let columns = [
            entry.frame.isEmpty ? "-" : entry.frame,
            entry.statusCode.map(String.init) ?? "-",
            String(entry.size),
            entry.mimeType ?? "-",
            entry.url ?? "-",
        ]
        print(columns.joined(separator: "\t"))
    }
}

func extract(_ path: String, types: [ResourceTypeFilter], output: String?) throws {
    let destination = output.map { URL(filePath: $0) }
        ?? URL(filePath: URL(filePath: path).deletingPathExtension().lastPathComponent)
    let entries = try loadPrintingWarnings(path).extract(to: destination) { matches($0, types) }
    print("\(entries.count)個のファイルを展開しました: \(destination.path)")
}

func validate(_ path: String) throws {
    let (_, warnings) = try load(path)
    for warning in warnings { print("警告: \(warning)") }
    print(warnings.isEmpty ? "有効です" : "有効です（警告\(warnings.count)件）")
}

func run(_ arguments: [String]) throws {
    guard let command = arguments.first else { throw UsageError(message: "コマンドを指定してください") }
    if ["-h", "--help", "help"].contains(command) {
        print(usage)
        return
    }
    if command == "version" {
        print("webarchive \(version)")
        return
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
    guard files.count == 1 else { throw UsageError(message: "ファイルを1つ指定してください") }

    switch command {
    case "info": try info(files[0])
    case "list": try list(files[0], types: types, json: json)
    case "extract": try extract(files[0], types: types, output: output)
    default: try validate(files[0])
    }
}

do {
    try run(Array(CommandLine.arguments.dropFirst()))
} catch let error as UsageError {
    printError("\(error.message)\n\n\(usage)")
    exit(2)
} catch let error as InvalidArchiveError {
    printError("無効なwebarchiveです: \(error)")
    exit(1)
} catch let error as ExtractionError {
    printError("エラー: \(error)")
    exit(1)
} catch {
    printError("エラー: \(error.localizedDescription)")
    exit(1)
}
