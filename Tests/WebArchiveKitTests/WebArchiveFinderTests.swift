import Foundation
import Testing
import WebArchiveKit

final class WebArchiveFinderTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "webarchive-test-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: root) }

    private func createFiles(_ paths: [String]) throws {
        for path in paths {
            let file = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
        }
    }

    @Test func サブフォルダーも含めて名前順に探す() throws {
        try createFiles(["10.webarchive", "2.webarchive", "sub/日本語 1.WEBARCHIVE", "a.html", "webarchive"])
        #expect(try findWebArchives(in: root) == ["2.webarchive", "10.webarchive", "sub/日本語 1.WEBARCHIVE"])
    }

    @Test func 隠しファイルと同じ拡張子のフォルダーを除く() throws {
        try createFiles(["._a.webarchive", ".hidden/a.webarchive", "folder.webarchive/a.webarchive"])
        #expect(try findWebArchives(in: root) == ["folder.webarchive/a.webarchive"])
    }

    @Test func シンボリックリンクのフォルダーを指定できる() throws {
        try createFiles(["real/a.webarchive"])
        let link = root.appending(path: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appending(path: "real"))
        #expect(try findWebArchives(in: link) == ["a.webarchive"])
    }

    @Test func 存在しないフォルダーはエラーにする() {
        #expect(throws: (any Error).self) { try findWebArchives(in: root) }
    }
}
