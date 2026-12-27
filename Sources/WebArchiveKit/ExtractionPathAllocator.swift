import Foundation
import UniformTypeIdentifiers

/// リソースのURLをもとに、展開先で重複しない安全な相対パスを割り当てる
struct ExtractionPathAllocator {
    static let manifestName = "manifest.json"
    static let framesDirectoryName = "_frames"

    // ファイル名の上限は255バイトで、連番を付ける余地を残す
    private static let maxNameBytes = 200
    // macOSのパスの上限は1024バイトで、展開先のフォルダーの分を残す
    private static let maxPathBytes = 600

    // 「_frames」をフォルダーとして扱うと、同名のホストの内容がiframeのフォルダーに混ざる
    private var files: Set<String> = [key(manifestName), key(framesDirectoryName)]
    private var directories: Set<String> = []

    mutating func allocate(url: String?, mimeType: String?, frame: String) -> String {
        var components = Self.components(of: url)
        var name = Self.addingExtension(to: components.removeLast(), mimeType: mimeType)
        name = Self.truncate(name)
        var parents = components.map(Self.truncate)
        if Self.storedBytes((parents + [name]).joined(separator: "/")) > Self.maxPathBytes {
            parents = Array(parents.prefix(1))
        }

        var directory = ""
        if !frame.isEmpty {
            directory = "\(Self.framesDirectoryName)/\(frame)/"
            // 「_frames/1」の下には、子のiframeのフォルダー「_frames/1/1」も置かれる
            // ホスト名が数字だけのときに混ざらないよう、内容は別のフォルダーに分ける
            directory += "content/"
        }
        for parent in parents {
            directory = Self.firstAvailable(parent, in: directory) { !files.contains($0) } + "/"
            directories.insert(Self.key(String(directory.dropLast())))
        }
        let path = Self.firstAvailable(name, in: directory) { !files.contains($0) && !directories.contains($0) }
        files.insert(Self.key(path))
        return path
    }

    private static func firstAvailable(
        _ name: String, in directory: String, isAvailable: (String) -> Bool
    ) -> String {
        if isAvailable(key(directory + name)) { return directory + name }
        let (stem, suffix) = splitExtension(name)
        var number = 2
        while !isAvailable(key("\(directory)\(stem)-\(number)\(suffix)")) { number += 1 }
        return "\(directory)\(stem)-\(number)\(suffix)"
    }

    // macOSの既定のファイルシステムは、大文字と小文字、Unicodeの正規化の違いを区別しない
    private static func key(_ path: String) -> String {
        path.decomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
    }

    // Foundationは濁点などを分解した形でパスを渡すため、分解後の長さが上限の対象になる
    private static func storedBytes(_ path: String) -> Int {
        path.decomposedStringWithCanonicalMapping.utf8.count
    }

    /// URLを、親フォルダーとファイル名に分ける
    /// - Returns: 1つ以上の親フォルダーと、末尾のファイル名
    private static func components(of url: String?) -> [String] {
        guard let url, let parsed = URLComponents(string: url), let scheme = parsed.scheme?.lowercased() else {
            return ["unknown", "file"]
        }
        // data:などは内容そのものがURLに入るため、名前に使わない
        guard parsed.percentEncodedPath.hasPrefix("/") || parsed.host?.isEmpty == false || scheme == "about" else {
            return [sanitize(scheme), "file"]
        }

        var root = scheme
        if let host = parsed.host, !host.isEmpty {
            root = host.lowercased() + (parsed.port.map { "_\($0)" } ?? "")
        }
        let path = parsed.percentEncodedPath
        var names = path.split(separator: "/").map { sanitize($0.removingPercentEncoding ?? String($0)) }
        if names.isEmpty || path.hasSuffix("/") { names.append("index") }
        return [sanitize(root)] + names
    }

    private static func sanitize(_ component: String) -> String {
        // 「:」はFinderで「/」と表示されるため、一緒に置き換える
        let forbidden = CharacterSet(charactersIn: "/\\:").union(.controlCharacters)
        var scalars = String.UnicodeScalarView()
        for scalar in component.unicodeScalars {
            // Unicodeで未割り当ての文字を含む名前は、APFSに保存できない
            let isForbidden = forbidden.contains(scalar) || scalar.properties.generalCategory == .unassigned
            scalars.append(isForbidden ? "_" : scalar)
        }
        let name = String(scalars)
        switch name {
        case "": return "_"
        case ".", "..": return String(repeating: "_", count: name.count)
        default: return name
        }
    }

    private static func addingExtension(to name: String, mimeType: String?) -> String {
        let current = splitExtension(name).suffix.dropFirst()
        if let type = UTType(filenameExtension: String(current)), !type.isDynamic { return name }
        let essence = mimeType?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces)
        guard let essence, let preferred = UTType(mimeType: essence)?.preferredFilenameExtension,
            preferred.lowercased() != current.lowercased()
        else { return name }
        return "\(name).\(preferred)"
    }

    private static func truncate(_ name: String) -> String {
        guard storedBytes(name) > maxNameBytes else { return name }
        var (stem, suffix) = splitExtension(name)
        if suffix.utf8.count > 20 { (stem, suffix) = (name, "") }
        var bytes = storedBytes(suffix)
        let kept = stem.prefix { character in
            bytes += storedBytes(String(character))
            return bytes <= maxNameBytes
        }
        return kept + suffix
    }

    private static func splitExtension(_ name: String) -> (stem: String, suffix: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, "") }
        return (String(name[..<dot]), String(name[dot...]))
    }
}
