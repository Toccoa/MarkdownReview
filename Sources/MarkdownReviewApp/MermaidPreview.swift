import WebKit

struct CodeFence {
    let marker: Substring
    let language: String

    init?(_ line: String) {
        let text = line.drop { $0 == " " }
        guard line.distance(from: line.startIndex, to: text.startIndex) <= 3,
              let first = text.first, first == "`" || first == "~" else { return nil }
        marker = text.prefix { $0 == first }
        guard marker.count >= 3 else { return nil }
        let info = text.dropFirst(marker.count).drop(while: { $0.isWhitespace })
        guard first != "`" || !info.contains("`") else { return nil }
        language = info.prefix { !$0.isWhitespace }.lowercased()
    }

    func closes(_ line: String) -> Bool {
        let text = line.drop { $0 == " " }
        return line.distance(from: line.startIndex, to: text.startIndex) <= 3
            && text.hasPrefix(marker)
            && text.drop(while: { $0 == marker.first }).allSatisfy(\.isWhitespace)
    }
}

/// Serve only bundled diagram assets. No document-supplied paths.
@MainActor
final class MermaidPreview: NSObject, WKURLSchemeHandler {
    static let scheme = "moye-diagram"
    static let scripts = """
    <link rel="stylesheet" href="moye-diagram://bundle/paths.css">
    <script src="moye-diagram://bundle/mermaid.min.js"></script>
    <script src="moye-diagram://bundle/paths.js"></script>
    <script src="moye-diagram://bundle/render.js"></script>
    """

    private static let assets: [URL: Data] = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        var files: [URL: Data] = [:]
        for name in ["mermaid.min.js", "render.js", "paths.js", "paths.css"] {
            guard let file = bundle.url(forResource: name, withExtension: nil, subdirectory: "Mermaid"),
                  let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { continue }
            files[URL(string: "\(scheme)://bundle/\(name)")!] = data
        }
        return files
    }()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let data = Self.assets[url] else {
            task.didFailWithError(URLError(.unsupportedURL))
            return
        }
        let type = url.pathExtension == "css" ? "text/css" : "text/javascript"
        task.didReceive(URLResponse(url: url, mimeType: type, expectedContentLength: data.count, textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
