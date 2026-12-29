import Foundation
import Testing
import WebArchiveKit

struct WebArchiveParserTests {
    @Test(arguments: [PropertyListSerialization.PropertyListFormat.binary, .xml])
    func バイナリーとXMLのplistを読み込める(format: PropertyListSerialization.PropertyListFormat) throws {
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist(["WebMainResource": resource(data: "本文")], format: format))
        #expect(archive.mainResource.data == Data("本文".utf8))
        #expect(parser.warnings.isEmpty)
    }

    @Test func 同じパーサーで読み直すと前回の警告が消える() throws {
        let incomplete = try plist(["WebMainResource": ["WebResourceMIMEType": "text/html"]])
        var parser = WebArchiveParser()
        _ = try parser.parse(incomplete)
        #expect(!parser.warnings.isEmpty)
        _ = try parser.parse(plist(["WebMainResource": resource()]))
        #expect(parser.warnings.isEmpty)

        _ = try parser.parse(incomplete)
        #expect(throws: InvalidArchiveError.self) { try parser.parse(Data()) }
        #expect(parser.warnings.isEmpty)
    }

    @Test func plistでないデータは無効() {
        var parser = WebArchiveParser()
        #expect(throws: InvalidArchiveError.self) { try parser.parse(Data([0, 1, 2])) }
        #expect(throws: InvalidArchiveError.self) { try parser.parse(Data()) }
    }

    @Test func 構造が不正なら全体が無効() throws {
        let main = resource()
        let cases: [(Any, String)] = [
            (["a"], ""),
            ([String: Any](), "WebMainResource"),
            (["WebMainResource": "x"], "WebMainResource"),
            (["WebMainResource": resource(mime: nil)], "WebMainResource.WebResourceMIMEType"),
            (["WebMainResource": resource(extra: ["WebResourceURL": 1])], "WebMainResource.WebResourceURL"),
            (["WebMainResource": main, "WebSubresources": "x"], "WebSubresources"),
            (["WebMainResource": main, "WebSubresources": [main, "x"]], "WebSubresources[1]"),
            (["WebMainResource": main, "WebSubframeArchives": ["x"]], "WebSubframeArchives[0]"),
        ]
        for (value, location) in cases {
            var parser = WebArchiveParser()
            let data = try plist(value)
            let error = #expect(throws: InvalidArchiveError.self) { try parser.parse(data) }
            #expect(error?.location == location)
        }
    }

    @Test func 不正なサブリソースとiframeだけを読み飛ばす() throws {
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist([
            "WebMainResource": resource(),
            "WebSubresources": [
                resource("https://example.com/bad", extra: ["WebResourceData": "文字列"]),
                resource("https://example.com/good", mime: nil),
            ],
            "WebSubframeArchives": [
                ["WebMainResource": resource(), "WebSubresources": ["x"]],
                ["WebMainResource": resource("about:blank")],
            ],
        ]))
        #expect(archive.subresources.map(\.url) == ["https://example.com/good"])
        #expect(archive.subframes.map(\.mainResource.url) == ["about:blank"])
        #expect(parser.warnings.map(\.location) == [
            "WebSubresources[0].WebResourceData", "WebSubframeArchives[0].WebSubresources[0]",
        ])
    }

    @Test func HTTPレスポンスを復元する() throws {
        var parser = WebArchiveParser()
        let response = archivedResponse(status: 404, headers: ["X-Test": "1"])
        let archive = try parser.parse(plist([
            "WebMainResource": resource(),
            "WebSubresources": [resource(extra: ["WebResourceResponse": response])],
        ]))
        #expect(archive.entries[1].statusCode == 404)
        #expect(archive.entries[1].headers == ["X-Test": "1"])
    }

    @Test func 壊れたHTTPレスポンスがあっても内容を読み込める() throws {
        let broken = [
            Data("broken".utf8),
            try plist(["$archiver": "NSKeyedArchiver", "$version": 100000, "$top": [String: Any](), "$objects": ["$null"]]),
            try NSKeyedArchiver.archivedData(withRootObject: "x", requiringSecureCoding: true),
        ]
        for data in broken {
            var parser = WebArchiveParser()
            let archive = try parser.parse(plist([
                "WebMainResource": resource(),
                "WebSubresources": [resource(data: "内容", extra: ["WebResourceResponse": data])],
            ]))
            #expect(archive.subresources.first?.data == Data("内容".utf8))
            #expect(parser.warnings.map(\.location) == ["WebSubresources[0].WebResourceResponse"])
        }
    }

    @Test func 文字コードに従ってタイトルを取り出す() throws {
        let html = "<html><TITLE>\n日本語 &amp; 題名 </TITLE>".data(using: .shiftJIS)!
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist([
            "WebMainResource": resource(extra: ["WebResourceData": html, "WebResourceTextEncodingName": "Shift_JIS"])
        ]))
        #expect(archive.mainResource.htmlTitle == "日本語 & 題名")
    }

    @Test func 機種依存文字を含むShift_JISのタイトルを取り出す() throws {
        var html = "<title>日本語の題名</title>".data(using: .shiftJIS)!
        html.append(contentsOf: [0x87, 0x40])  // CP932の「①」
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist([
            "WebMainResource": resource(extra: ["WebResourceData": html, "WebResourceTextEncodingName": "Shift_JIS"])
        ]))
        #expect(archive.mainResource.htmlTitle == "日本語の題名")
    }

    @Test(arguments: [
        ("<title>A&nbsp;B &copy; &#8211; &#x2013; &hellip;</title>", "A B © – – …"),
        ("<title>D & E &amp; F</title>", "D & E & F"),
        ("<title>&amp;lt; &unknown;</title>", "&lt; &unknown;"),
        ("<!-- <title>old</title> --><title>new</title>", "new"),
        ("<script>'<title>old</title>'</script><title>new</title>", "new"),
        ("<script>'<!--'</script><title>new</title><!-- -->", "new"),
        ("<!-- <title>old</title> -->", nil),
        ("<html><body><svg><title>Logo</title></svg></body></html>", nil),
        ("<SVG><svg></svg><title>Logo</title></SVG><title>Page</title>", "Page"),
        ("<template><title>Sample</title></template><title>Page</title>", "Page"),
        ("<svg/><title>Page</title>", "Page"),
        ("<textarea><title>Sample</title></textarea><title>Page</title>", "Page"),
    ] as [(String, String?)])
    func ブラウザーと同じタイトルを取り出す(html: String, title: String?) throws {
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist(["WebMainResource": resource(data: html)]))
        #expect(archive.mainResource.htmlTitle == title)
    }
}
