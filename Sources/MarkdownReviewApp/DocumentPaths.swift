import Foundation

extension WorkspaceViewController {
    func readMarkdownFile(_ url: URL) -> MarkdownFile? {
        guard ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()),
              let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return MarkdownFile(name: url.lastPathComponent, content: content, url: url.standardizedFileURL)
    }

    /// Keep the existing buffer (including unsaved edits) when directories overlap.
    func mergeDirectory(_ url: URL) -> Bool {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let entries = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                           options: [.skipsHiddenFiles]) else { return false }
        var existing: [String: MarkdownFile] = [:]
        for file in files {
            if let path = file.url?.standardizedFileURL.path { existing[path] = file }
        }
        var added: [MarkdownFile] = []
        var included = Set<String>()
        for case let candidate as URL in entries {
            guard ["md", "markdown", "txt"].contains(candidate.pathExtension.lowercased()),
                  (try? candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let path = candidate.standardizedFileURL.path
            guard included.insert(path).inserted,
                  let file = existing[path] ?? readMarkdownFile(candidate) else { continue }
            added.append(file)
        }
        guard !added.isEmpty else { return false }
        added.sort { $0.url!.path.localizedStandardCompare($1.url!.path) == .orderedAscending }
        // Remove only pristine built-in samples. Preserve every real file and draft.
        let retained = files.filter { file in
            guard let url = file.url else { return file.isDirty }
            return !included.contains(url.standardizedFileURL.path)
        }
        files = added + retained
        let open = Set(files.map(\.id))
        closedURLs = closedURLs.filter { !included.contains($0.value.standardizedFileURL.path) }
        recentIDs.removeAll { !open.contains($0) && closedURLs[$0] == nil }
        currentID = added.first?.id
        return true
    }

    /// Compute suffixes over the whole workspace so filtering never changes a file's label.
    func documentLocations() -> [UUID: String] {
        var documents = files
        for (id, url) in closedURLs {
            documents.append(MarkdownFile(id: id, name: url.lastPathComponent, content: "", url: url))
        }
        var hints: [UUID: String] = [:]
        for group in Dictionary(grouping: documents, by: { $0.name.lowercased() }).values where group.count > 1 {
            var folders: [UUID: [String]] = [:]
            var drafts = 0
            for file in group {
                if let url = file.url {
                    folders[file.id] = url.deletingLastPathComponent().pathComponents
                } else if file.isDirty {
                    drafts += 1
                    hints[file.id] = "草稿 \(drafts)"
                } else {
                    hints[file.id] = "示例"
                }
            }
            var depth = 1
            while !folders.isEmpty {
                let suffixes = folders.mapValues { NSString.path(withComponents: Array($0.suffix(depth))) }
                let counts = Dictionary(grouping: suffixes.values, by: { $0 })
                for (id, path) in suffixes where counts[path]?.count == 1 || folders[id]!.count <= depth {
                    hints[id] = path
                    folders.removeValue(forKey: id)
                }
                depth += 1
            }
        }
        return hints
    }

    func documentLabel(_ file: MarkdownFile) -> String {
        guard let location = locations[file.id] else { return file.name }
        return "\(file.name) — \(location)"
    }
}
