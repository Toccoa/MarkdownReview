import Cocoa

/// A row button targets a stable document, even when the list is filtered or reordered.
final class DocumentCloseButton: NSButton {
    let documentID: UUID?

    init(target: WorkspaceViewController, file: MarkdownFile? = nil) {
        documentID = file?.id
        super.init(frame: .zero)
        self.target = target
        action = #selector(WorkspaceViewController.closeDocument(_:))
        let label = file.map { "关闭「\(target.documentLabel($0))」" } ?? "关闭当前文档"
        toolTip = file == nil ? "\(label)  ⌘W" : label
        setAccessibilityLabel(label)
        imagePosition = .imageOnly
        image = NSImage(systemSymbolName: "xmark", accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        contentTintColor = .secondaryLabelColor
        bezelStyle = .inline
        isBordered = true
        showsBorderOnlyWhileMouseInside = true
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 22).isActive = true
        heightAnchor.constraint(equalToConstant: 22).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class DocumentCell: NSTableCellView {
    private var closeButton: DocumentCloseButton?
    private var hoverArea: NSTrackingArea?

    func configureClose(for file: MarkdownFile, in workspace: WorkspaceViewController) -> NSLayoutXAxisAnchor {
        guard workspace.closedURLs[file.id] == nil else { return trailingAnchor }
        let button = DocumentCloseButton(target: workspace, file: file)
        closeButton = button
        addSubview(button)
        button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4).isActive = true
        button.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        button.isHidden = file.id != workspace.currentID
        if button.isHidden {
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            hoverArea = area
        }
        return button.leadingAnchor
    }

    override func mouseEntered(with event: NSEvent) {
        if event.trackingArea === hoverArea { closeButton?.isHidden = false }
    }

    override func mouseExited(with event: NSEvent) {
        if event.trackingArea === hoverArea { closeButton?.isHidden = true }
    }
}

extension WorkspaceViewController: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(closeDocument(_:)) || item.action == #selector(saveFile) {
            return currentID != nil
        }
        return true
    }

    @objc func closeDocument(_ sender: Any?) {
        guard let id = (sender as? DocumentCloseButton)?.documentID ?? currentID else { return }
        closeFile(id) { file in
            let alert = NSAlert()
            alert.messageText = "关闭前保存对「\(self.documentLabel(file))」的更改？"
            alert.informativeText = "如果不保存，本次修改将丢失。"
            alert.addButton(withTitle: "保存")
            alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: "不保存").hasDestructiveAction = true
            switch alert.runModal() {
            case .alertFirstButtonReturn: return .save
            case .alertThirdButtonReturn: return .discard
            default: return .cancel
            }
        }
    }

    enum CloseChoice { case save, discard, cancel }

    func closeFile(_ id: UUID, confirm: (MarkdownFile) -> CloseChoice) {
        guard let target = files.first(where: { $0.id == id }) else { return }
        if target.isDirty {
            switch confirm(target) {
            case .save:
                guard let index = files.firstIndex(where: { $0.id == id }), save(index) else { return }
            case .discard: break
            case .cancel: return
            }
        }
        guard let index = files.firstIndex(where: { $0.id == id }) else { return }
        let file = files.remove(at: index)
        // Retain only the path of a visited file. Never retain discarded edits in history.
        if let url = file.url, recentIDs.contains(id) {
            closedURLs[id] = url
        } else {
            recentIDs.removeAll { $0 == id }
        }
        view.window?.isDocumentEdited = files.contains(where: \.isDirty)
        guard currentID == id else {
            reloadFileList()
            return
        }
        let remaining = Set(files.map(\.id))
        currentID = recentIDs.first(where: remaining.contains)
            ?? (files.isEmpty ? nil : files[min(index, files.count - 1)].id)
        loadCurrentFile()
    }

    func forgetClosedPath(_ url: URL) {
        if let id = closedURLs.first(where: { $0.value.standardizedFileURL.path == url.standardizedFileURL.path })?.key {
            recentIDs.removeAll { $0 == id }
            closedURLs.removeValue(forKey: id)
        }
    }

    func recentFiles() -> [MarkdownFile] {
        let open = Dictionary(uniqueKeysWithValues: files.map { ($0.id, $0) })
        return recentIDs.compactMap { id in
            if let file = open[id] { return file }
            guard let url = closedURLs[id] else { return nil }
            return MarkdownFile(id: id, name: url.lastPathComponent, content: "", url: url)
        }
    }

    func makeEmptyPane() -> FileDropView {
        let pane = FileDropView()
        pane.onDrop = { [weak self] in self?.openURLs($0) }
        pane.translatesAutoresizingMaskIntoConstraints = false
        pane.isHidden = true
        let icon = NSImageView(image: NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)!)
        icon.symbolConfiguration = .init(pointSize: 36, weight: .light)
        icon.contentTintColor = .secondaryLabelColor
        let title = NSTextField(labelWithString: "尚未打开文档")
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        let hint = NSTextField(labelWithString: "将文件或文件夹拖到这里，或从最近记录中重新打开。")
        hint.textColor = .secondaryLabelColor
        let buttons = NSStackView(views: [
            NSButton(title: "新建文档", target: self, action: #selector(newFile)),
            NSButton(title: "打开文件…", target: self, action: #selector(importFiles)),
            NSButton(title: "打开目录…", target: self, action: #selector(importDirectory))
        ])
        let stack = NSStackView(views: [icon, title, hint, buttons])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(22, after: hint)
        stack.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(stack)
        stack.centerXAnchor.constraint(equalTo: pane.centerXAnchor).isActive = true
        stack.centerYAnchor.constraint(equalTo: pane.centerYAnchor).isActive = true
        return pane
    }
}
