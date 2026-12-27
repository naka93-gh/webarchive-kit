import Foundation
import Testing
import WebArchiveKit

struct ResourceTypeFilterTests {
    private func matches(_ filter: String, mime: String?, url: String = "https://example.com/a") throws -> Bool {
        var parser = WebArchiveParser()
        let archive = try parser.parse(plist([
            "WebMainResource": resource(), "WebSubresources": [resource(url, mime: mime)],
        ]))
        return try #require(ResourceTypeFilter(filter)).matches(archive.entries[1])
    }

    @Test(arguments: [
        ("html", "text/html"), ("html", "application/xhtml+xml"), ("css", "text/css"),
        ("js", "text/javascript"), ("js", "application/javascript"), ("js", "application/x-javascript"),
        ("image", "image/avif"), ("image", "image/svg+xml"),
        ("font", "font/woff2"), ("font", "application/font-woff"), ("font", "application/x-font-ttf"),
        ("font", "application/vnd.ms-fontobject"),
    ])
    func 表記の異なるMIMEタイプを同じ種類にまとめる(category: String, mime: String) throws {
        for candidate in ResourceCategory.allCases {
            #expect(try matches(candidate.rawValue, mime: mime) == (candidate.rawValue == category))
        }
    }

    @Test(arguments: [
        ("font", "woff2"), ("font", "woff"), ("font", "ttf"), ("font", "otf"), ("font", "eot"),
        ("image", "webp"), ("image", "ico"), ("image", "avif"), ("image", "png"),
        ("js", "js"), ("css", "css"), ("html", "html"),
    ])
    func 汎用のMIMEタイプは拡張子で判定する(category: String, suffix: String) throws {
        let url = "https://example.com/a.\(suffix)?v=1.txt"
        for mime in ["application/octet-stream", "binary/octet-stream", nil] {
            #expect(try matches(category, mime: mime, url: url))
        }
    }

    @Test func 具体的なMIMEタイプは拡張子より優先する() throws {
        #expect(try matches("html", mime: "text/html", url: "https://example.com/a.png"))
        #expect(try !matches("image", mime: "text/html", url: "https://example.com/a.png"))
    }

    @Test func 種類が分からないリソースはどの種類にも一致しない() throws {
        for category in ResourceCategory.allCases {
            #expect(try !matches(category.rawValue, mime: "application/octet-stream"))
        }
    }

    @Test func MIMEタイプの指定は記録された値だけと比べる() throws {
        #expect(try matches("image/png", mime: "Image/PNG; charset=binary"))
        #expect(try !matches("image/png", mime: "image/jpeg"))
        #expect(try !matches("font/woff2", mime: "application/octet-stream", url: "https://example.com/a.woff2"))
        #expect(try matches("application/octet-stream", mime: "application/octet-stream", url: "https://example.com/a.woff2"))
    }

    @Test func 不明な種類の名前を受け付けない() {
        #expect(ResourceTypeFilter("imgae") == nil)
        #expect(ResourceTypeFilter("") == nil)
        #expect(ResourceTypeFilter("IMAGE") == .category(.image))
    }
}
