import Foundation

func resource(
    _ url: String = "https://example.com/", mime: String? = "text/html", data: String = "x", extra: [String: Any] = [:]
) -> [String: Any] {
    var result: [String: Any] = ["WebResourceURL": url, "WebResourceData": Data(data.utf8)]
    result["WebResourceMIMEType"] = mime
    return result.merging(extra) { $1 }
}

func plist(_ value: Any, format: PropertyListSerialization.PropertyListFormat = .binary) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: value, format: format, options: 0)
}

func archivedResponse(status: Int, headers: [String: String]) -> Data {
    let response = HTTPURLResponse(
        url: URL(string: "https://example.com/a.css")!, statusCode: status, httpVersion: nil, headerFields: headers)!
    let archiver = NSKeyedArchiver(requiringSecureCoding: true)
    archiver.encode(response, forKey: "WebResourceResponse")
    return archiver.encodedData
}
