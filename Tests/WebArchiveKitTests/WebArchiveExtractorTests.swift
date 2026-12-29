import Foundation
import Testing
import WebArchiveKit

final class WebArchiveExtractorTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "webarchive-test-\(UUID().uuidString)")
    private var destination: URL { root.appending(path: "out") }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func extract(_ subresources: [[String: Any]], subframes: [[String: Any]] = []) throws -> [String] {
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist([
            "WebMainResource": resource(), "WebSubresources": subresources, "WebSubframeArchives": subframes,
        ]))
        let resources = [archive.mainResource] + archive.subresources
        let entries = try archive.extract(to: destination)
        for (resource, entry) in zip(resources, entries) {
            #expect(try Data(contentsOf: destination.appending(path: entry.extractedPath!)) == resource.data)
        }
        return entries.map { $0.extractedPath! }
    }

    @Test func URLに沿ったパスに保存する() throws {
        #expect(try extract([
            resource("https://example.com/img/%E7%94%BB%E5%83%8F.png?v=1", mime: "image/png"),
            resource("https://cdn.example.com:8080/css2?family=A", mime: "text/css"),
            resource("data:image/gif;base64,AAAA", mime: "image/gif"),
        ]) == [
            "example.com/index.html", "example.com/img/画像.png", "cdn.example.com_8080/css2.css", "data/file.gif",
        ])
    }

    @Test func 同じパスになるリソースをすべて残す() throws {
        #expect(try extract([
            resource("https://example.com/a.css?1", mime: "text/css", data: "1"),
            resource("https://example.com/a.css?2", mime: "text/css", data: "2"),
            resource("https://example.com/A.css", mime: "text/css", data: "3"),
        ]).dropFirst() == ["example.com/a.css", "example.com/a-2.css", "example.com/A-3.css"])
    }

    @Test func ファイルとフォルダーが同名でも両方を残す() throws {
        #expect(try extract([
            resource("https://example.com/a", mime: nil, data: "1"),
            resource("https://example.com/a/b", mime: nil, data: "2"),
            resource("https://example.com/c/d", mime: nil, data: "3"),
            resource("https://example.com/c", mime: nil, data: "4"),
        ]).dropFirst() == ["example.com/a", "example.com/a-2/b", "example.com/c/d", "example.com/c-2"])
    }

    @Test func 展開先の外に書き込まない() throws {
        let paths = try extract([
            resource("https://example.com/../../evil.txt", mime: "text/plain"),
            resource("https://example.com/%2e%2e/%2E%2E/evil.txt", mime: "text/plain"),
            resource("https://example.com/..%2F..%2Fevil.txt", mime: "text/plain"),
            resource("file:///etc/evil.txt", mime: "text/plain"),
            resource("https://../evil.txt", mime: "text/plain"),
        ])
        #expect(paths.allSatisfy { !$0.hasPrefix("/") && !$0.split(separator: "/").contains("..") })
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["out"])
    }

    @Test func 長いURLでも保存できる() throws {
        let long = String(repeating: "あ", count: 300)
        let deep = String(repeating: "folder/", count: 300)
        let paths = try extract([
            resource("https://example.com/\(long).png", mime: "image/png", data: "1"),
            resource("https://example.com/\(long).png?2", mime: "image/png", data: "2"),
            resource("https://example.com/\(deep)a.png", mime: "image/png", data: "3"),
        ])
        #expect(Set(paths).count == 4)
        #expect(paths.dropFirst().allSatisfy { $0.hasSuffix(".png") })
    }

    @Test func 濁点やハングルの多い長いURLでも保存できる() throws {
        let japanese = String(repeating: String(repeating: "ガ", count: 25) + "/", count: 7)
        let korean = String(repeating: "한", count: 90)
        let paths = try extract([
            resource("https://example.com/\(japanese)a.png", mime: "image/png"),
            resource("https://example.com/\(korean)/\(korean).png", mime: "image/png"),
        ])
        #expect(paths.dropFirst().allSatisfy { $0.hasSuffix(".png") })
    }

    @Test func 未割り当ての文字を含むURLでも保存できる() throws {
        #expect(try extract([resource("https://example.com/a%CD%B8.png", mime: "image/png")])
            == ["example.com/index.html", "example.com/a_.png"])
    }

    @Test func iframeのフォルダーと同名のホストを区別する() throws {
        #expect(try extract(
            [resource("http://_frames/1", mime: nil)], subframes: [["WebMainResource": resource()]]
        ) == ["example.com/index.html", "_frames-2/1", "_frames/1/content/example.com/index.html"])
    }

    @Test(arguments: [false, true])
    func 途中で失敗したら保存した内容を残さない(destinationExists: Bool) throws {
        // 展開先と合わせて、macOSのパスの上限の1024バイトを超えさせる
        let long = String(repeating: "a", count: 190)
        let deepDestination = root.appending(path: "\(long)/\(long)/\(long)")
        if destinationExists {
            try FileManager.default.createDirectory(at: deepDestination, withIntermediateDirectories: true)
        }
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist([
            "WebMainResource": resource(),
            "WebSubresources": [resource("https://example.com/\(long)/\(long)/\(long)", mime: nil)],
        ]))
        #expect(throws: (any Error).self) { try archive.extract(to: deepDestination) }
        #expect(FileManager.default.fileExists(atPath: deepDestination.path) == destinationExists)
        if destinationExists {
            #expect(try FileManager.default.contentsOfDirectory(atPath: deepDestination.path).isEmpty)
        }
    }

    @Test func 展開中に別の処理が置いたファイルは失敗しても残す() throws {
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist([
            "WebMainResource": resource(),
            "WebSubresources": [resource("https://example.com/sub/page.html")],
        ]))
        let other = destination.appending(path: "example.com/other")
        let manifest = destination.appending(path: "manifest.json")
        let data = Data("別の処理".utf8)
        #expect(throws: (any Error).self) {
            try archive.extract(to: destination) { entry in
                if entry.kind == .subresource {
                    try? data.write(to: other)
                    try? data.write(to: manifest)
                }
                return true
            }
        }
        #expect(try Data(contentsOf: other) == data)
        #expect(try Data(contentsOf: manifest) == data)
        #expect(!FileManager.default.fileExists(atPath: destination.appending(path: "example.com/index.html").path))
        #expect(!FileManager.default.fileExists(atPath: destination.appending(path: "example.com/sub").path))
    }

    @Test func iframeの内容を別のフォルダーに保存する() throws {
        let inner: [String: Any] = ["WebMainResource": resource("about:blank")]
        let outer: [String: Any] = ["WebMainResource": resource(), "WebSubframeArchives": [inner]]
        #expect(try extract([], subframes: [outer]) == [
            "example.com/index.html", "_frames/1/content/example.com/index.html",
            "_frames/1/1/content/about/blank.html",
        ])
    }

    @Test func 対応表を保存する() throws {
        _ = try extract([])
        let data = try Data(contentsOf: destination.appending(path: "manifest.json"))
        let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(manifest.first?["url"] as? String == "https://example.com/")
        #expect(manifest.first?["extractedPath"] as? String == "example.com/index.html")
    }

    @Test func 条件に一致するリソースだけを全展開と同じパスに保存する() throws {
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist([
            "WebMainResource": resource(),
            "WebSubresources": [
                resource("https://example.com/a", mime: "text/plain"), resource("https://example.com/a?2", mime: "text/css"),
            ],
        ]))
        let all = try archive.extract(to: root.appending(path: "all"))
        let filtered = try archive.extract(to: destination) { $0.mimeType == "text/css" }
        #expect(filtered.map(\.extractedPath) == [all[2].extractedPath])

        let files = try FileManager.default.subpathsOfDirectory(atPath: destination.path)
        #expect(Set(files) == ["example.com", all[2].extractedPath!, "manifest.json"])
        let data = try Data(contentsOf: destination.appending(path: "manifest.json"))
        let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(manifest.map { $0["url"] as? String } == ["https://example.com/a?2"])
    }

    @Test func 一致するリソースが無ければ展開先を生成しない() throws {
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist(["WebMainResource": resource()]))
        #expect(throws: ExtractionError.noMatchingResources) { try archive.extract(to: destination) { _ in false } }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func 空でない展開先には書き込まない() throws {
        _ = try extract([])
        #expect(throws: ExtractionError.destinationNotEmpty(destination.path)) { try extract([]) }
    }
}
