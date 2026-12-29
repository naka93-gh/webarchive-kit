import Foundation
import Testing

final class CommandLineTests {
    private struct Output {
        let status: Int32
        let stdout: String
        let stderr: String

        var lines: [String] { stdout.components(separatedBy: "\n") }
    }

    private let root = FileManager.default.temporaryDirectory.appending(path: "webarchive-test-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    /// ビルドしたCLIを、テスト用のフォルダーをカレントディレクトリーにして実行する
    private func run(_ arguments: [String]) throws -> Output {
        let process = Process()
        process.executableURL = Bundle(for: Self.self).bundleURL
            .deletingLastPathComponent().appending(path: "webarchive")
        process.arguments = arguments
        process.currentDirectoryURL = root
        let (stdout, stderr) = (Pipe(), Pipe())
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let output = try stdout.fileHandleForReading.readToEnd() ?? Data()
        let errors = try stderr.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return Output(
            status: process.terminationStatus,
            stdout: String(decoding: output, as: UTF8.self), stderr: String(decoding: errors, as: UTF8.self))
    }

    private func write(_ data: Data, to path: String) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    private func writeArchive(_ path: String, subresources: [[String: Any]] = []) throws {
        try write(plist(["WebMainResource": resource(), "WebSubresources": subresources]), to: path)
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appending(path: path).path)
    }

    // MARK: - 引数の解釈

    @Test(arguments: [
        ([], "コマンドを指定してください"),
        (["unknown"], "不明なコマンドです: unknown"),
        (["info"], "ファイルかフォルダーを1つ指定してください"),
        (["info", "a", "b"], "ファイルかフォルダーを1つ指定してください"),
        (["info", "a", "--json"], "不明なオプションです: --json"),
        (["validate", "a", "--type", "css"], "不明なオプションです: --type"),
        (["list", "a", "-o", "out"], "不明なオプションです: -o"),
        (["list", "a", "--type"], "--typeには種類が必要です"),
        (["list", "a", "--type", "css,unknown"], "不明な種類です: unknown"),
        (["list", "a", "--type", "css,"], "不明な種類です: "),
        (["extract", "a", "-o"], "-oには展開先が必要です"),
    ] as [([String], String)])
    func 使い方の誤りは理由と使い方を表示して終了コード2にする(arguments: [String], message: String) throws {
        let output = try run(arguments)
        #expect(output.status == 2)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr.hasPrefix("\(message)\n\n使い方:"))
    }

    @Test(arguments: ["-h", "--help", "help"])
    func 使い方を標準出力に表示する(argument: String) throws {
        let output = try run([argument])
        #expect(output.status == 0)
        #expect(output.stdout.hasPrefix("使い方:"))
        #expect(output.stderr.isEmpty)
    }

    @Test(arguments: ["version", "--version"])
    func バージョンを表示する(argument: String) throws {
        let output = try run([argument])
        #expect(output.status == 0)
        #expect(output.stdout.wholeMatch(of: /webarchive \d+\.\d+\.\d+\n/) != nil)
    }

    @Test func 複数の種類で絞り込む() throws {
        try writeArchive("a.webarchive", subresources: [
            resource("https://example.com/a.css", mime: "text/css"),
            resource("https://example.com/a.png", mime: "image/png"),
            resource("https://example.com/a.js", mime: "text/javascript"),
        ])
        let expected = [
            "FRAME\tSTATUS\tSIZE\tTYPE\tURL",
            "-\t-\t1\ttext/css\thttps://example.com/a.css",
            "-\t-\t1\timage/png\thttps://example.com/a.png",
            "",
        ]
        #expect(try run(["list", "a.webarchive", "--type", "css,image/png"]).lines == expected)
        #expect(try run(["list", "--type", "css", "--type", "image/png", "a.webarchive"]).lines == expected)
    }

    @Test(arguments: ["-o", "--output"])
    func 指定した展開先に展開する(option: String) throws {
        try writeArchive("a.webarchive")
        #expect(try run(["extract", "a.webarchive", option, "out"]).status == 0)
        #expect(exists("out/example.com/index.html"))
        #expect(!exists("a"))
    }

    @Test func 展開先を省略するとファイル名のフォルダーに展開する() throws {
        try writeArchive("sub/a.webarchive")
        #expect(try run(["extract", "sub/a.webarchive"]).status == 0)
        #expect(exists("a/example.com/index.html"))
    }

    // MARK: - ファイルを指定したときの終了コード

    @Test(arguments: ["info", "list", "extract", "validate"])
    func 有効なファイルは終了コード0にする(command: String) throws {
        try writeArchive("a.webarchive")
        let output = try run([command, "a.webarchive"])
        #expect(output.status == 0)
        #expect(output.stderr.isEmpty)
    }

    @Test(arguments: ["info", "list", "extract"])
    func 無効なファイルは標準エラーに理由を表示して終了コード1にする(command: String) throws {
        try write(Data(), to: "bad.webarchive")
        let output = try run([command, "bad.webarchive"])
        #expect(output.status == 1)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr == "無効なwebarchiveです: plistとして読み込めません\n")
    }

    @Test func 検査では無効なファイルを標準出力に表示して終了コード1にする() throws {
        try write(Data(), to: "bad.webarchive")
        let output = try run(["validate", "bad.webarchive"])
        #expect(output.status == 1)
        #expect(output.stdout == "[invalid] bad.webarchive: plistとして読み込めません\n")
        #expect(output.stderr.isEmpty)
    }

    @Test(arguments: ["info", "list", "extract"])
    func 存在しないファイルは標準エラーに理由を表示して終了コード1にする(command: String) throws {
        let output = try run([command, "missing.webarchive"])
        #expect(output.status == 1)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr.hasPrefix("エラー: "))
    }

    @Test func 検査では存在しないファイルを標準出力に表示して終了コード1にする() throws {
        let output = try run(["validate", "missing.webarchive"])
        #expect(output.status == 1)
        #expect(output.stdout.hasPrefix("[error]   missing.webarchive: "))
        #expect(output.stderr.isEmpty)
    }

    @Test func 警告だけなら終了コード0にする() throws {
        try writeArchive("a.webarchive", subresources: [resource(extra: ["WebResourceData": "文字列"])])
        let list = try run(["list", "a.webarchive"])
        #expect(list.status == 0)
        #expect(list.stderr.hasPrefix("警告: WebSubresources[0].WebResourceData: "))
        let validate = try run(["validate", "a.webarchive"])
        #expect(validate.status == 0)
        #expect(validate.lines.first == "[valid]   a.webarchive（警告1件）")
    }

    @Test func 展開先が空でないファイルの展開は終了コード1にする() throws {
        try writeArchive("a.webarchive")
        try write(Data(), to: "out/existing")
        let output = try run(["extract", "a.webarchive", "-o", "out"])
        #expect(output.status == 1)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr.hasPrefix("エラー: 展開先が空ではありません: "))
    }

    @Test func 一致するリソースが無いファイルの展開は終了コード1にする() throws {
        try writeArchive("a.webarchive")
        let output = try run(["extract", "a.webarchive", "--type", "css"])
        #expect(output.status == 1)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr == "エラー: 条件に一致するリソースがありません\n")
    }

    // MARK: - フォルダーの処理

    @Test(arguments: ["info", "list", "extract", "validate"])
    func webarchiveの無いフォルダーは終了コード1にする(command: String) throws {
        let output = try run([command, "."])
        #expect(output.status == 1)
        #expect(output.stderr == "エラー: webarchiveがありません: .\n")
    }

    @Test(arguments: ["info", "list"])
    func フォルダーの一部が無効でも残りを表示する(command: String) throws {
        try write(Data(), to: "in/1.webarchive")
        try writeArchive("in/sub/2.webarchive")
        let output = try run([command, "in"])
        #expect(output.status == 1)
        #expect(output.stdout.contains("sub/2.webarchive"))
        #expect(output.stderr == """
            1.webarchive: 無効なwebarchiveです: plistとして読み込めません
            2件中1件を処理できませんでした

            """)
    }

    @Test(arguments: ["info", "list"])
    func フォルダーの処理では警告にファイルの相対パスを付ける(command: String) throws {
        try writeArchive("in/sub/a.webarchive", subresources: [resource(extra: ["WebResourceData": "文字列"])])
        let output = try run([command, "in"])
        #expect(output.status == 0)
        #expect(output.stderr.hasPrefix("sub/a.webarchive: 警告: WebSubresources[0].WebResourceData: "))
    }

    @Test func フォルダーの展開結果に警告を表示する() throws {
        try writeArchive("in/a.webarchive", subresources: [resource(extra: ["WebResourceData": "文字列"])])
        let output = try run(["extract", "in", "-o", "out"])
        #expect(output.status == 0)
        #expect(output.lines.contains("[ok]    a.webarchive（1個、警告1件）"))
        #expect(output.stdout.contains("\n        警告: WebSubresources[0].WebResourceData: "))
        #expect(output.stdout.hasSuffix("\n展開 1件、スキップ 0件、失敗 0件\n"))
    }

    @Test func フォルダーの一覧だけにファイルの情報を加える() throws {
        try writeArchive("in/a.webarchive")
        #expect(try run(["list", "in"]).lines == [
            "FILE\tFRAME\tSTATUS\tSIZE\tTYPE\tURL",
            "a.webarchive\t-\t-\t1\ttext/html\thttps://example.com/",
            "",
        ])

        func files(_ path: String) throws -> [String?] {
            let json = try JSONSerialization.jsonObject(with: Data(run(["list", path, "--json"]).stdout.utf8))
            return try #require(json as? [[String: Any]]).map { $0["file"] as? String }
        }
        #expect(try files("in") == ["a.webarchive"])
        #expect(try files("in/a.webarchive") == [nil])
    }

    @Test func 一覧は読み込めないファイルを挟んでも順序を保ち見出しを一度だけ出す() throws {
        try writeArchive("in/1.webarchive")
        try write(Data(), to: "in/2.webarchive")
        try writeArchive("in/3.webarchive")
        let table = try run(["list", "in"])
        #expect(table.status == 1)
        #expect(table.lines == [
            "FILE\tFRAME\tSTATUS\tSIZE\tTYPE\tURL",
            "1.webarchive\t-\t-\t1\ttext/html\thttps://example.com/",
            "3.webarchive\t-\t-\t1\ttext/html\thttps://example.com/",
            "",
        ])
        let json = try run(["list", "in", "--json"])
        #expect(json.status == 1)
        let items = try JSONSerialization.jsonObject(with: Data(json.stdout.utf8))
        #expect((items as? [[String: Any]])?.compactMap { $0["file"] as? String } == ["1.webarchive", "3.webarchive"])
    }

    @Test func 一覧の絞り込みで該当なしなら見出しか空の配列を出す() throws {
        try writeArchive("in/1.webarchive")
        let arguments = ["list", "in", "--type", "css"]
        #expect(try run(arguments).stdout == "FILE\tFRAME\tSTATUS\tSIZE\tTYPE\tURL\n")
        #expect(try run(arguments + ["--json"]).stdout == "[]\n")
    }

    @Test func フォルダーの検査は1つでも無効なら終了コード1にする() throws {
        try writeArchive("in/1.webarchive")
        #expect(try run(["validate", "in"]).status == 0)
        try write(Data(), to: "in/2.webarchive")
        let output = try run(["validate", "in"])
        #expect(output.status == 1)
        #expect(output.lines == [
            "[valid]   in/1.webarchive", "[invalid] in/2.webarchive: plistとして読み込めません", "",
        ])
    }

    @Test func 展開先が親子になるときは他の展開先を避けて連番を付ける() throws {
        try writeArchive("in/a.webarchive", subresources: [resource("https://b/")])
        try writeArchive("in/a/b.webarchive")
        try writeArchive("in/a-2.webarchive")
        let arguments = ["extract", "in", "-o", "out"]
        let output = try run(arguments)
        #expect(output.status == 0)
        #expect(output.stdout.contains("a.webarchive → a-3"))
        #expect(exists("out/a-3/b/index.html"))
        #expect(exists("out/a/b/manifest.json"))
        #expect(exists("out/a-2/manifest.json"))
        #expect(try run(arguments).stdout.contains("展開 0件、スキップ 3件、失敗 0件"))
    }

    @Test func フォルダーの展開結果を集計する() throws {
        try writeArchive("in/1.webarchive", subresources: [resource("https://example.com/a.css", mime: "text/css")])
        try writeArchive("in/2.webarchive")
        try write(Data(), to: "in/3.webarchive")
        try writeArchive("in/sub/1.webarchive", subresources: [resource("https://example.com/a.css", mime: "text/css")])
        try write(Data(), to: "out/sub/1/existing")

        let output = try run(["extract", "in", "--type", "css", "-o", "out"])
        #expect(output.status == 1)
        #expect(output.lines == [
            "展開先: out",
            "",
            "[ok]    1.webarchive（1個）",
            "[skip]  2.webarchive（該当なし）",
            "[error] 3.webarchive: plistとして読み込めません",
            "[skip]  sub/1.webarchive（展開先あり）",
            "",
            "展開 1件、スキップ 2件、失敗 1件",
            "",
        ])
        #expect(exists("out/1/example.com/a.css"))
        #expect(!exists("out/sub/1/example.com"))
    }

    @Test func フォルダーの展開先を省略するとカレントディレクトリーに展開する() throws {
        try writeArchive("in/a.webarchive")
        let output = try run(["extract", "in"])
        #expect(output.status == 0)
        #expect(output.lines.first == "展開先: .")
        #expect(exists("a/example.com/index.html"))
    }

    @Test func 同名のフォルダーがあって展開できないファイルは理由を表示する() throws {
        try writeArchive("page.webarchive")
        try writeArchive("page/b.webarchive")
        try writeArchive("c.webarchive")
        #expect(try run(["extract", "."]).lines.contains(
            "[skip]  page.webarchive（同名のフォルダーがあるため展開できません。-oで別の展開先を指定してください）"))
        #expect(try run(["extract", "."]).lines.contains("[skip]  c.webarchive（展開先あり）"))
        #expect(try run(["extract", ".", "-o", "out"]).lines.contains("[ok]    page.webarchive → page-2（1個）"))
    }

    @Test func フォルダーの展開はスキップだけなら終了コード0にする() throws {
        try writeArchive("in/a.webarchive")
        #expect(try run(["extract", "in", "-o", "out"]).status == 0)
        let output = try run(["extract", "in", "-o", "out"])
        #expect(output.status == 0)
        #expect(output.stdout.hasSuffix("\n展開 0件、スキップ 1件、失敗 0件\n"))
    }
}
