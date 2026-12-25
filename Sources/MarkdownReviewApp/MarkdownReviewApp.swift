import Cocoa
import Foundation
import UniformTypeIdentifiers
import WebKit

struct MarkdownFile {
    let id: UUID
    var name: String
    var content: String
    var updatedAt: Date
    var url: URL?
    var isDirty = false

    init(id: UUID = UUID(), name: String, content: String, updatedAt: Date = Date(), url: URL? = nil) {
        self.id = id
        self.name = name
        self.content = content
        self.updatedAt = updatedAt
        self.url = url
    }

    var preview: String {
        content.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(String.init) ?? "空文件"
    }
}

enum WorkspaceView { case files, recent }
enum DisplayMode { case editor, split, preview }

final class WorkspaceBackground: NSView {
    var isRail = false
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let white: CGFloat = dark ? (isRail ? 0.14 : 0.18) : (isRail ? 0.975 : 0.93)
        NSColor(srgbRed: white, green: white, blue: white, alpha: 1).setFill()
        dirtyRect.fill()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

final class RailButton: NSButton {
    override var alignmentRectInsets: NSEdgeInsets { .init() }
}

// Give the thin divider a stable hit area even over the embedded WebKit view.
final class DocumentSplitView: NSSplitView {
    private var dragOffset: CGFloat?
    private var grip: NSRect {
        guard arrangedSubviews.count == 2, !arrangedSubviews.contains(where: \.isHidden) else { return .zero }
        return NSRect(x: arrangedSubviews[0].frame.maxX - 5, y: 0, width: dividerThickness + 10, height: bounds.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if !isHidden && grip.contains(convert(point, from: superview)) { return self }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if !grip.isEmpty { addCursorRect(grip, cursor: .resizeLeftRight) }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard grip.contains(point) else { super.mouseDown(with: event); return }
        dragOffset = point.x - arrangedSubviews[0].frame.maxX
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragOffset else { super.mouseDragged(with: event); return }
        let x = convert(event.locationInWindow, from: nil).x - dragOffset
        setPosition(max(180, min(x, bounds.width - 220)), ofDividerAt: 0)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragOffset != nil else { super.mouseUp(with: event); return }
        mouseDragged(with: event)
        dragOffset = nil
        window?.invalidateCursorRects(for: self)
    }
}

final class FileDropView: NSView {
    var onDrop: (([URL]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        acceptDrop(sender.draggingPasteboard)
    }

    func acceptDrop(_ pasteboard: NSPasteboard) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }
}

// The native text and web views can accept drags before their parent pane.
final class MarkdownEditor: NSTextView {
    weak var dropPane: FileDropView?
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : super.draggingUpdated(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropPane?.acceptDrop(sender.draggingPasteboard) == true || super.performDragOperation(sender)
    }
}

final class MarkdownPreview: WKWebView {
    weak var dropPane: FileDropView?
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : super.draggingUpdated(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropPane?.acceptDrop(sender.draggingPasteboard) == true || super.performDragOperation(sender)
    }
}

// Only URLs issued for the current render can request local data from WebKit.
@MainActor
final class LocalImages: NSObject, WKURLSchemeHandler {
    static let scheme = "moye-image"
    private var resources: [URL: URL] = [:]
    private var pending: [UUID: WKURLSchemeTask] = [:]
    private let reads: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        return queue
    }()

    func beginDocument() { resources.removeAll() }

    func register(_ file: URL) -> String {
        if let existing = resources.first(where: { $0.value == file }) { return existing.key.absoluteString }
        let key = URL(string: "\(Self.scheme)://local/\(UUID().uuidString)")!
        resources[key] = file
        return key.absoluteString
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let file = resources[url],
              let type = UTType(filenameExtension: file.pathExtension), type.conforms(to: .image),
              let mime = type.preferredMIMEType else {
            task.didFailWithError(URLError(.unsupportedURL))
            return
        }
        let id = UUID()
        pending[id] = task
        reads.addOperation { [weak self] in
            let result = Result<Data, Error> {
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw URLError(.fileIsDirectory)
                }
                return try Data(contentsOf: file)
            }
            DispatchQueue.main.async { [weak self] in
                // A navigation or a live edit can cancel an in-flight request.
                guard let request = self?.pending.removeValue(forKey: id) else { return }
                switch result {
                case .success(let data):
                    request.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
                    request.didReceive(data)
                    request.didFinish()
                case .failure(let error):
                    request.didFailWithError(error)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        if let id = pending.first(where: { $0.value === task })?.key {
            pending.removeValue(forKey: id)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let controller = WorkspaceViewController()

    // Finder may deliver open-document events before didFinishLaunching.
    func applicationWillFinishLaunching(_ notification: Notification) {
        let rect = NSRect(x: 0, y: 0, width: 1220, height: 780)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        // The delegate still consults the window during applicationShouldTerminate.
        window.isReleasedWhenClosed = false
        window.title = "墨页"
        window.titleVisibility = .visible
        window.minSize = NSSize(width: 980, height: 650)
        window.delegate = self
        window.contentViewController = controller
        window.setContentSize(rect.size)
        window.center()
        controller.installMenus()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        showWorkspace()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let localFiles = urls.filter(\.isFileURL)
        guard !localFiles.isEmpty else { return }
        controller.openURLs(localFiles)
        showWorkspace()
    }

    private func showWorkspace() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { controller.confirmClosing() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        window.isVisible && !controller.confirmClosing() ? .terminateCancel : .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

final class WorkspaceViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSTextViewDelegate, WKNavigationDelegate {
    var files: [MarkdownFile] = [
        MarkdownFile(name: "产品笔记.md", content: """
# 产品笔记

> 记录正在发生的事，也记录下一步要去的地方。

## 本周重点

- **完善 Markdown 工作台**，让写作和阅读在一个空间里完成
- 梳理新用户的首次使用路径
- 收集团队对搜索体验的反馈

## 设计原则

好的工具应该让人专注于内容本身。我们希望它足够安静、足够快，也保留对细节的控制。

### 交互细节

1. 左侧文件列表可以快速切换
2. 分屏时编辑内容会更新右侧预览
3. 按 ⌘S 将文档保存到本地

```swift
let workspace = "calm and focused"
print(workspace)
```

---

[查看项目路线图](moye://roadmap)
"""),
        MarkdownFile(name: "项目路线图.md", content: """
# 项目路线图

## 现在

- [x] 核心编辑器
- [x] 实时 Markdown 预览
- [x] 文件历史列表

## 接下来

- [ ] 更多快捷键
- [ ] 云端同步
- [ ] 多人协作

> 小步快跑，持续交付。
"""),
        MarkdownFile(name: "会议记录 · 12月.md", content: """
# 会议记录 · 12月

**参会人** 林默、周宁、陈一

## 结论

确定以「安静的工作台」作为产品方向，先把编辑和阅读体验打磨好。

| 事项 | 负责人 | 截止时间 |
| --- | --- | --- |
| 交互稿 | 林默 | 12/20 |
| 技术方案 | 周宁 | 12/22 |
| 用户访谈 | 陈一 | 12/25 |
""")
    ]
    var currentID: UUID?
    var recentIDs: [UUID] = []
    var closedURLs: [UUID: URL] = [:]
    private(set) var locations: [UUID: String] = [:]
    private lazy var closeButton = DocumentCloseButton(target: self)
    private lazy var emptyPane = makeEmptyPane()
    private var documentControls: [NSView] = []
    private var activeView: WorkspaceView = .files
    private var displayMode: DisplayMode = .split
    private var searchText = ""
    private var updatingSelection = false
    private var previewUpdate: DispatchWorkItem?
    private lazy var filesButton = railButton("doc.on.doc", "文件 ⌘1")
    private lazy var recentButton = railButton("clock.arrow.circlepath", "打开历史 ⌘2")
    private var markdownBaseURL: URL?

    private let tableView = NSTableView()
    private let searchField = NSSearchField()
    private let editor = MarkdownEditor()
    private let localImages = LocalImages()
    private lazy var preview: MarkdownPreview = {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(localImages, forURLScheme: LocalImages.scheme)
        configuration.setURLSchemeHandler(MermaidPreview(), forURLScheme: MermaidPreview.scheme)
        return MarkdownPreview(frame: .zero, configuration: configuration)
    }()
    private let editorPane = FileDropView()
    private let previewPane = FileDropView()
    private let contentSplit = DocumentSplitView()
    private let documentTitle = NSTextField(labelWithString: "")
    private let documentSubtitle = NSTextField(labelWithString: "")
    private let sidebarTitle = NSTextField(labelWithString: "文件")
    private let statusIcon = NSImageView(image: NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) ?? NSImage())
    private let statusLabel = NSTextField(labelWithString: "准备就绪")
    private let wordCountLabel = NSTextField(labelWithString: "0 字")
    private let modeControl = NSSegmentedControl(labels: ["编辑", "分屏", "预览"], trackingMode: .selectOne, target: nil, action: nil)
    private let fileCountLabel = NSTextField(labelWithString: "")
    private var tableScroll: NSScrollView!
    private var sidebarView: NSView!
    private var sidebarWidthConstraint: NSLayoutConstraint!
    private var sidebarCollapsed = false
    private var railToggleButton: NSButton!

    override func loadView() {
        view = WorkspaceBackground()
        view.wantsLayer = true
        currentID = files.first?.id
        recentIDs = files.prefix(1).map(\.id)
        buildLayout()
        updateRailSelection()
        reloadFileList()
        loadCurrentFile()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if contentSplit.arrangedSubviews.count == 2 {
            contentSplit.setPosition(contentSplit.bounds.width * 0.5, ofDividerAt: 0)
        }
    }

    private func buildLayout() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        let rail = makeRail()
        let sidebar = makeSidebar()
        sidebarView = sidebar
        let document = makeDocument()
        root.addSubview(rail)
        root.addSubview(sidebar)
        root.addSubview(document)
        for child in [rail, sidebar, document] { child.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor), root.trailingAnchor.constraint(equalTo: view.trailingAnchor), root.topAnchor.constraint(equalTo: view.topAnchor), root.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            rail.leadingAnchor.constraint(equalTo: root.leadingAnchor), rail.topAnchor.constraint(equalTo: root.topAnchor), rail.bottomAnchor.constraint(equalTo: root.bottomAnchor), rail.widthAnchor.constraint(equalToConstant: 58),
            sidebar.leadingAnchor.constraint(equalTo: rail.trailingAnchor), sidebar.topAnchor.constraint(equalTo: root.topAnchor), sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor), document.trailingAnchor.constraint(equalTo: root.trailingAnchor), document.topAnchor.constraint(equalTo: root.topAnchor), document.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        sidebarWidthConstraint = sidebar.widthAnchor.constraint(equalToConstant: 245)
        sidebarWidthConstraint.isActive = true
    }

    private func makeRail() -> NSView {
        let rail = WorkspaceBackground()
        rail.isRail = true
        let logo = NSImageView(image: NSImage(systemSymbolName: "doc.text.fill", accessibilityDescription: nil) ?? NSImage())
        logo.contentTintColor = .white
        logo.wantsLayer = true
        logo.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        logo.layer?.cornerRadius = 8
        logo.symbolConfiguration = .init(pointSize: 18, weight: .medium)
        logo.imageScaling = .scaleProportionallyDown
        rail.addSubview(logo)
        railToggleButton = railButton("sidebar.left", "收起文件列表")
        let plusButton = railButton("plus", "新建文件")
        filesButton.target = self; filesButton.action = #selector(showFiles)
        recentButton.target = self; recentButton.action = #selector(showRecent)
        railToggleButton.target = self; railToggleButton.action = #selector(toggleSidebar)
        plusButton.target = self; plusButton.action = #selector(newFile)
        rail.addSubview(filesButton); rail.addSubview(recentButton); rail.addSubview(railToggleButton); rail.addSubview(plusButton)
        logo.translatesAutoresizingMaskIntoConstraints = false; filesButton.translatesAutoresizingMaskIntoConstraints = false; recentButton.translatesAutoresizingMaskIntoConstraints = false; railToggleButton.translatesAutoresizingMaskIntoConstraints = false; plusButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            logo.topAnchor.constraint(equalTo: rail.topAnchor, constant: 18), logo.centerXAnchor.constraint(equalTo: rail.centerXAnchor), logo.widthAnchor.constraint(equalToConstant: 34), logo.heightAnchor.constraint(equalToConstant: 34),
            filesButton.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 21), filesButton.centerXAnchor.constraint(equalTo: rail.centerXAnchor), filesButton.widthAnchor.constraint(equalToConstant: 34), filesButton.heightAnchor.constraint(equalToConstant: 34),
            recentButton.topAnchor.constraint(equalTo: filesButton.bottomAnchor, constant: 8), recentButton.centerXAnchor.constraint(equalTo: rail.centerXAnchor), recentButton.widthAnchor.constraint(equalToConstant: 34), recentButton.heightAnchor.constraint(equalToConstant: 34),
            railToggleButton.topAnchor.constraint(equalTo: recentButton.bottomAnchor, constant: 8), railToggleButton.centerXAnchor.constraint(equalTo: rail.centerXAnchor), railToggleButton.widthAnchor.constraint(equalToConstant: 34), railToggleButton.heightAnchor.constraint(equalToConstant: 34),
            plusButton.bottomAnchor.constraint(equalTo: rail.bottomAnchor, constant: -16), plusButton.centerXAnchor.constraint(equalTo: rail.centerXAnchor), plusButton.widthAnchor.constraint(equalToConstant: 34), plusButton.heightAnchor.constraint(equalToConstant: 34),
            rail.widthAnchor.constraint(equalToConstant: 58)
        ])
        return rail
    }

    private func railButton(_ symbol: String, _ tooltip: String) -> NSButton {
        let button = RailButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage(), target: nil, action: nil)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = button.image?.withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
        button.wantsLayer = true
        button.layer?.cornerRadius = 8
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = tooltip
        return button
    }

    private func makeSidebar() -> NSView {
        let sidebar = NSView()
        let eyebrow = NSTextField(labelWithString: "MARKDOWN SPACE")
        eyebrow.font = NSFont.systemFont(ofSize: 9, weight: .bold); eyebrow.textColor = .tertiaryLabelColor
        sidebarTitle.font = NSFont.systemFont(ofSize: 21, weight: .bold)
        let add = NSButton(image: NSImage(systemSymbolName: "plus", accessibilityDescription: "新建") ?? NSImage(), target: self, action: #selector(newFile)); add.isBordered = false; add.contentTintColor = .secondaryLabelColor
        let collapse = NSButton(image: NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "收起文件列表") ?? NSImage(), target: self, action: #selector(toggleSidebar)); collapse.isBordered = false; collapse.contentTintColor = .secondaryLabelColor; collapse.imageScaling = .scaleProportionallyUpOrDown; collapse.toolTip = "收起文件列表"
        searchField.placeholderString = "搜索文件"; searchField.delegate = self; searchField.sendsSearchStringImmediately = true
        searchField.translatesAutoresizingMaskIntoConstraints = false
        let header = NSStackView(views: [eyebrow, sidebarTitle]); header.orientation = .vertical; header.alignment = .leading; header.spacing = 4
        let headerRow = NSStackView(views: [header, collapse, add]); headerRow.alignment = .centerY; headerRow.spacing = 8
        sidebar.addSubview(headerRow); sidebar.addSubview(searchField)
        tableView.headerView = nil; tableView.delegate = self; tableView.dataSource = self; tableView.rowHeight = 58; tableView.intercellSpacing = NSSize(width: 0, height: 2); tableView.selectionHighlightStyle = .regular; tableView.backgroundColor = .clear
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file")); column.resizingMask = .autoresizingMask; tableView.addTableColumn(column)
        tableScroll = NSScrollView(); tableScroll.documentView = tableView; tableScroll.hasVerticalScroller = true; tableScroll.drawsBackground = false
        sidebar.addSubview(tableScroll)
        let footer = NSView(); footer.wantsLayer = true
        fileCountLabel.font = NSFont.systemFont(ofSize: 10); fileCountLabel.textColor = .tertiaryLabelColor
        let importButton = NSButton(title: "导入", target: self, action: #selector(importFiles)); importButton.bezelStyle = .rounded; importButton.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: nil); importButton.imagePosition = .imageLeading; importButton.font = NSFont.systemFont(ofSize: 11)
        let directoryButton = NSButton(title: "打开目录", target: self, action: #selector(importDirectory)); directoryButton.bezelStyle = .rounded; directoryButton.image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: "打开目录"); directoryButton.imagePosition = .imageLeading; directoryButton.font = NSFont.systemFont(ofSize: 11, weight: .medium); directoryButton.toolTip = "打开文件目录"
        fileCountLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let footerStack = NSStackView(views: [fileCountLabel, directoryButton, importButton]); footerStack.orientation = .horizontal; footerStack.alignment = .centerY; footerStack.spacing = 6
        for button in [directoryButton, importButton] {
            button.controlSize = .small
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        // NSStackView spaces alignment rects. Older rounded bezels extend past them.
        let bezelInsets = directoryButton.alignmentRectInsets.right + importButton.alignmentRectInsets.left
        footerStack.setCustomSpacing(max(footerStack.spacing, bezelInsets + 2), after: directoryButton)
        footer.addSubview(footerStack); sidebar.addSubview(footer)
        headerRow.translatesAutoresizingMaskIntoConstraints = false; footer.translatesAutoresizingMaskIntoConstraints = false; footerStack.translatesAutoresizingMaskIntoConstraints = false; tableScroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            headerRow.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 18), headerRow.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -16), headerRow.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 22),
            searchField.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14), searchField.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14), searchField.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 17),
            tableScroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor), tableScroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor), tableScroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 13), tableScroll.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor), footer.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor), footer.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor), footer.heightAnchor.constraint(equalToConstant: 45),
            footerStack.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 13), footerStack.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -10), footerStack.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])
        return sidebar
    }

    private func makeDocument() -> NSView {
        let document = NSView()
        let icon = NSImageView(image: NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil) ?? NSImage()); icon.contentTintColor = .controlAccentColor
        documentTitle.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        documentTitle.lineBreakMode = .byTruncatingMiddle
        documentTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        documentSubtitle.font = NSFont.systemFont(ofSize: 10); documentSubtitle.textColor = .secondaryLabelColor
        let meta = NSStackView(views: [documentTitle, documentSubtitle]); meta.orientation = .vertical; meta.alignment = .leading; meta.spacing = 3
        let header = NSStackView(views: [icon, meta, closeButton]); header.setVisibilityPriority(.mustHold, for: closeButton); header.alignment = .centerY; header.spacing = 10
        modeControl.segmentStyle = .rounded; modeControl.selectedSegment = 1; modeControl.target = self; modeControl.action = #selector(modeChanged)
        let save = NSButton(title: "保存", target: self, action: #selector(saveFile)); save.bezelStyle = .rounded; save.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil); save.imagePosition = .imageLeading
        let toolbar = NSStackView(views: [header, NSView(), modeControl, save]); toolbar.alignment = .centerY; toolbar.spacing = 12
        document.addSubview(toolbar)
        contentSplit.isVertical = true; contentSplit.dividerStyle = .thin; document.addSubview(contentSplit)
        setupEditorPane(); setupPreviewPane(); contentSplit.addArrangedSubview(editorPane); contentSplit.addArrangedSubview(previewPane)
        let status = NSView(); let dot = statusIcon; dot.contentTintColor = .systemGreen; status.addSubview(dot); statusLabel.font = NSFont.systemFont(ofSize: 10); statusLabel.textColor = .secondaryLabelColor; status.addSubview(statusLabel); wordCountLabel.font = NSFont.systemFont(ofSize: 10); wordCountLabel.textColor = .tertiaryLabelColor; status.addSubview(wordCountLabel)
        let utf = NSTextField(labelWithString: "UTF-8"); utf.font = NSFont.systemFont(ofSize: 10); utf.textColor = .tertiaryLabelColor; status.addSubview(utf); let md = NSTextField(labelWithString: "Markdown"); md.font = NSFont.systemFont(ofSize: 10); md.textColor = .tertiaryLabelColor; status.addSubview(md)
        document.addSubview(status)
        toolbar.translatesAutoresizingMaskIntoConstraints = false; contentSplit.translatesAutoresizingMaskIntoConstraints = false; status.translatesAutoresizingMaskIntoConstraints = false; icon.translatesAutoresizingMaskIntoConstraints = false; dot.translatesAutoresizingMaskIntoConstraints = false; statusLabel.translatesAutoresizingMaskIntoConstraints = false; wordCountLabel.translatesAutoresizingMaskIntoConstraints = false; utf.translatesAutoresizingMaskIntoConstraints = false; md.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 21), toolbar.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -21), toolbar.topAnchor.constraint(equalTo: document.topAnchor, constant: 14), toolbar.heightAnchor.constraint(equalToConstant: 38), icon.widthAnchor.constraint(equalToConstant: 28), icon.heightAnchor.constraint(equalToConstant: 32),
            contentSplit.leadingAnchor.constraint(equalTo: document.leadingAnchor), contentSplit.trailingAnchor.constraint(equalTo: document.trailingAnchor), contentSplit.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 13), contentSplit.bottomAnchor.constraint(equalTo: status.topAnchor),
            status.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 20), status.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -20), status.bottomAnchor.constraint(equalTo: document.bottomAnchor), status.heightAnchor.constraint(equalToConstant: 30),
            dot.leadingAnchor.constraint(equalTo: status.leadingAnchor), dot.centerYAnchor.constraint(equalTo: status.centerYAnchor), dot.widthAnchor.constraint(equalToConstant: 12), dot.heightAnchor.constraint(equalToConstant: 12), statusLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 5), statusLabel.centerYAnchor.constraint(equalTo: status.centerYAnchor), wordCountLabel.trailingAnchor.constraint(equalTo: status.trailingAnchor, constant: -154), wordCountLabel.centerYAnchor.constraint(equalTo: status.centerYAnchor), utf.trailingAnchor.constraint(equalTo: status.trailingAnchor, constant: -72), utf.centerYAnchor.constraint(equalTo: status.centerYAnchor), md.trailingAnchor.constraint(equalTo: status.trailingAnchor), md.centerYAnchor.constraint(equalTo: status.centerYAnchor)
        ])
        editorPane.isHidden = false
        previewPane.isHidden = false
        documentControls = [closeButton, modeControl, save, icon, statusIcon, utf, md]
        document.addSubview(emptyPane)
        NSLayoutConstraint.activate([
            emptyPane.leadingAnchor.constraint(equalTo: contentSplit.leadingAnchor),
            emptyPane.trailingAnchor.constraint(equalTo: contentSplit.trailingAnchor),
            emptyPane.topAnchor.constraint(equalTo: contentSplit.topAnchor),
            emptyPane.bottomAnchor.constraint(equalTo: contentSplit.bottomAnchor)
        ])
        return document
    }

    private func setupEditorPane() {
        editorPane.wantsLayer = true
        editorPane.onDrop = { [weak self] urls in self?.openURLs(urls) }
        let label = paneLabel("MARKDOWN", trailing: "GFM")
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.drawsBackground = true; scroll.backgroundColor = NSColor.textBackgroundColor; editor.isEditable = true; editor.isRichText = false; editor.usesFontPanel = false; editor.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular); editor.textColor = .labelColor; editor.delegate = self; editor.autoresizingMask = [.width]; editor.minSize = NSSize(width: 0, height: 0); editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude); editor.textContainerInset = NSSize(width: 14, height: 17); scroll.documentView = editor
        editor.dropPane = editorPane
        editor.registerForDraggedTypes(editor.registeredDraggedTypes + [.fileURL])
        editor.allowsUndo = true
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.textContainer?.widthTracksTextView = true
        scroll.hasHorizontalScroller = false
        editorPane.addSubview(label); editorPane.addSubview(scroll); label.translatesAutoresizingMaskIntoConstraints = false; scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: editorPane.leadingAnchor), label.trailingAnchor.constraint(equalTo: editorPane.trailingAnchor), label.topAnchor.constraint(equalTo: editorPane.topAnchor), label.heightAnchor.constraint(equalToConstant: 34), scroll.leadingAnchor.constraint(equalTo: editorPane.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: editorPane.trailingAnchor), scroll.topAnchor.constraint(equalTo: label.bottomAnchor), scroll.bottomAnchor.constraint(equalTo: editorPane.bottomAnchor)])
    }

    private func setupPreviewPane() {
        previewPane.wantsLayer = true
        previewPane.onDrop = { [weak self] urls in self?.openURLs(urls) }
        let label = paneLabel("PREVIEW", trailing: "● 实时预览")
        preview.setValue(false, forKey: "drawsBackground")
        preview.dropPane = previewPane
        preview.registerForDraggedTypes(preview.registeredDraggedTypes + [.fileURL])
        preview.navigationDelegate = self
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        previewPane.addSubview(label); previewPane.addSubview(preview); label.translatesAutoresizingMaskIntoConstraints = false; preview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: previewPane.leadingAnchor), label.trailingAnchor.constraint(equalTo: previewPane.trailingAnchor), label.topAnchor.constraint(equalTo: previewPane.topAnchor), label.heightAnchor.constraint(equalToConstant: 34), preview.leadingAnchor.constraint(equalTo: previewPane.leadingAnchor), preview.trailingAnchor.constraint(equalTo: previewPane.trailingAnchor), preview.topAnchor.constraint(equalTo: label.bottomAnchor), preview.bottomAnchor.constraint(equalTo: previewPane.bottomAnchor)])
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard navigationAction.navigationType == .linkActivated,
              let url = navigationAction.request.url else { decisionHandler(.allow); return }
        if url.scheme == "moye", url.host == "roadmap", markdownBaseURL == nil,
           let file = files.first(where: { $0.url == nil && $0.name == "项目路线图.md" }) {
            decisionHandler(.cancel)
            currentID = file.id
            presentOpenedFile()
        } else if url.isFileURL && ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()) {
            decisionHandler(.cancel)
            openURLs([url])
        } else if ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") {
            decisionHandler(.cancel)
            NSWorkspace.shared.open(url)
        } else {
            decisionHandler(url.isFileURL || url.scheme == "about" ? .allow : .cancel)
        }
    }

    private func paneLabel(_ title: String, trailing: String) -> NSView {
        let view = NSView(); let left = NSTextField(labelWithString: title); left.font = NSFont.systemFont(ofSize: 9, weight: .bold); left.textColor = .tertiaryLabelColor; let right = NSTextField(labelWithString: trailing); right.font = NSFont.systemFont(ofSize: 10); right.textColor = trailing.contains("实时") ? .systemGreen : .secondaryLabelColor; view.addSubview(left); view.addSubview(right); left.translatesAutoresizingMaskIntoConstraints = false; right.translatesAutoresizingMaskIntoConstraints = false; NSLayoutConstraint.activate([left.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 15), left.centerYAnchor.constraint(equalTo: view.centerYAnchor), right.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -15), right.centerYAnchor.constraint(equalTo: view.centerYAnchor)]); return view
    }

    private func filteredFiles() -> [MarkdownFile] {
        let base = activeView == .files ? files : recentFiles()
        guard !searchText.isEmpty else { return base }
        return base.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) || $0.content.localizedCaseInsensitiveContains(searchText)
                || locations[$0.id]?.localizedCaseInsensitiveContains(searchText) == true
        }
    }

    func reloadFileList() {
        updatingSelection = true
        defer { updatingSelection = false }
        locations = documentLocations()
        if let file = files.first(where: { $0.id == currentID }) {
            documentTitle.stringValue = documentLabel(file)
        }
        let visible = filteredFiles()
        tableView.reloadData()
        if let row = visible.firstIndex(where: { $0.id == currentID }) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            tableView.scrollRowToVisible(row)
        } else {
            tableView.deselectAll(nil)
        }
        fileCountLabel.stringValue = activeView == .files ? "\(visible.count) 个文件" : "\(visible.count) 条记录"
    }

    func loadCurrentFile() {
        previewUpdate?.cancel()
        let empty = currentID == nil
        contentSplit.isHidden = empty
        emptyPane.isHidden = !empty
        for control in documentControls { control.isHidden = empty }
        guard let id = currentID, let file = files.first(where: { $0.id == id }) else {
            view.window?.makeFirstResponder(nil)
            editor.string = ""
            editor.undoManager?.removeAllActions()
            localImages.beginDocument()
            // Keep the same origin so queued loads cannot overtake the empty page.
            preview.loadHTMLString("<!doctype html><body></body>", baseURL: markdownBaseURL)
            markdownBaseURL = nil
            documentTitle.stringValue = "墨页"
            documentTitle.toolTip = nil
            documentSubtitle.stringValue = ""
            wordCountLabel.stringValue = ""
            statusLabel.stringValue = ""
            statusLabel.toolTip = nil
            view.window?.representedURL = nil
            view.window?.title = "墨页"
            reloadFileList()
            return
        }
        if !searchText.isEmpty && !filteredFiles().contains(where: { $0.id == id }) {
            searchText = ""
            searchField.stringValue = ""
        }
        recentIDs = [id] + recentIDs.filter { $0 != id }
        editor.string = file.content
        editor.undoManager?.removeAllActions()
        editor.scrollToBeginningOfDocument(nil)
        markdownBaseURL = file.url?.deletingLastPathComponent()
        preview.loadHTMLString(markdownToHTML(file.content), baseURL: markdownBaseURL)
        documentTitle.toolTip = file.url?.path ?? file.name
        updateStatus(file)
        reloadFileList()
    }

    private func updateStatus(_ file: MarkdownFile) {
        if view.window?.representedURL != file.url {
            view.window?.representedURL = file.url
            view.window?.title = file.url.map { "\($0.lastPathComponent) — 墨页" } ?? "墨页"
        }
        let state = file.isDirty ? "未保存" : file.url == nil ? "示例" : "已保存"
        documentSubtitle.stringValue = "\(state) · \(sizeString(file.content))"
        wordCountLabel.stringValue = "\(wordCount(file.content)) 字"
        statusIcon.contentTintColor = file.isDirty ? .systemOrange : .systemGreen
        statusIcon.image = NSImage(systemSymbolName: file.isDirty ? "pencil.circle.fill" : "checkmark.circle.fill", accessibilityDescription: nil)
        statusLabel.toolTip = nil
        statusLabel.stringValue = file.isDirty ? "未保存" : "准备就绪"
        view.window?.isDocumentEdited = files.contains(where: \.isDirty)
    }

    private func markdownToHTML(_ markdown: String) -> String {
        localImages.beginDocument()
        let lines = markdown.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        var html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        :root { color-scheme: light; }
        * { box-sizing: border-box; }
        body { margin: 0; padding: 24px clamp(16px, 4vw, 34px) 56px; overflow-wrap:anywhere; color: #273247; background: #ffffff; font: 15px -apple-system, BlinkMacSystemFont, "PingFang SC", "Microsoft YaHei", sans-serif; line-height: 1.72; }
        h1 { margin: 0 0 24px; color: #182235; font-size: clamp(22px, 5vw, 30px); line-height: 1.25; letter-spacing: -.03em; }
        h2 { margin: 28px 0 10px; color: #202d43; font-size: 21px; line-height: 1.35; }
        h3 { margin: 22px 0 8px; color: #26344b; font-size: 17px; }
        p { margin: 10px 0 16px; }
        ul, ol { margin: 9px 0 18px; padding-left: 25px; }
        li { margin: 5px 0; padding-left: 3px; }
        blockquote { margin: 17px 0; padding: 9px 15px; border-left: 4px solid #9eb5e9; border-radius: 3px; background: #f3f6fc; color: #65738b; }
        code { padding: 2px 5px; border-radius: 4px; background: #f0f2f6; color: #bf5c69; font: .9em ui-monospace, SFMono-Regular, Menlo, monospace; }
        pre { overflow-x: auto; margin: 17px 0; padding: 15px 17px; border-radius: 8px; background: #202938; color: #edf3ff; font: 13px/1.6 ui-monospace, SFMono-Regular, Menlo, monospace; }
        pre code { padding: 0; background: transparent; color: inherit; }
        hr { margin: 25px 0; border: 0; border-top: 1px solid #e2e6ed; }
        a { color: #4264a5; text-decoration: none; border-bottom: 1px solid #b8c9eb; }
        a.image-link { display:block; border:0; margin:14px 0; }
        img.markdown-image { display:block; max-width:100%; height:auto; margin:0 auto; border-radius:8px; border:1px solid #e0e5ee; background:#fff; cursor:zoom-in; transition: box-shadow .15s ease, transform .15s ease; }
        img.markdown-image:hover { box-shadow: 0 8px 24px rgba(24,34,53,.16); }
        .image-error, .image-loading { display:block; padding:10px; border:1px dashed currentColor; border-radius:6px; font-size:13px; }
        .image-loading { opacity:.8; text-align:center; }
        img.markdown-image[hidden] { display:none; }
        body.image-zoom-open { overflow:hidden; }
        .image-zoom-overlay { position:fixed; inset:0; z-index:9999; display:flex; flex-direction:column; background:rgba(15,22,35,.86); }
        .zoom-tools { display:flex; gap:6px; align-items:center; padding:10px; color:white; background:#202938; font:13px -apple-system,sans-serif; }
        .zoom-tools span { flex:1; min-width:0; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
        .zoom-tools button { color:white; background:#ffffff24; border:0; border-radius:6px; min-width:30px; height:28px; cursor:pointer; font:inherit; }
        .zoom-tools button:hover { background:#ffffff42; }
        .zoom-tools button:disabled { opacity:.45; }
        .zoom-canvas { flex:1; min-height:0; display:flex; overflow:auto; overscroll-behavior:contain; padding:14px; cursor:zoom-out; }
        .zoom-canvas img { flex:none; align-self:flex-start; height:auto; margin:auto; border-radius:6px; background:white; }
        img.mermaid-diagram { margin:18px auto; border:1px solid #879dc33d; }
        pre[data-mermaid][hidden] { display:none; }
        .table-scroll { overflow-x:auto; margin:16px 0 22px; }
        @media(max-width:520px) {
          blockquote { padding:8px 10px; }
          table th, table td { padding:6px 8px; min-width:5em; }
        }
        @media(prefers-color-scheme:dark) {
          :root { color-scheme:dark; }
          body { background:#1e1e20; color:#e0e4ec; }
          body :is(h1,h2,h3,strong,th) { color:#f1f4fa; }
          body :is(blockquote, th) { background:#282e38; color:#c5d0e6; }
          body :is(td,th,hr) { border-color:#484e59; }
          body :is(a,.task) { color:#9abcfb; }
          body code { background:#35333a; color:#ffb7ba; }
        }
        strong { color: #202d43; }
        table { width: 100%; border-collapse: collapse; font-size: 14px; }
        th, td { padding: 9px 12px; border: 1px solid #d8dee8; text-align: left; vertical-align: top; }
        th { background: #f3f5f8; color: #33415a; font-weight: 700; }
        li:has(> .task) { list-style:none; margin-left:-1.5em; }
        .task { display: inline-block; width: 1.1em; color: #4264a5; font-weight: 700; }
        </style></head><body>
        """
        var index = 0
        var hasDiagrams = false
        var paragraphLines: [String] = []
        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let value = paragraphLines.map { inlineHTML($0) }.joined(separator: "<br>")
            html += "<p>\(value)</p>"
            paragraphLines.removeAll()
        }
        while index < lines.count {
            let line = lines[index]
            if line.trimmingCharacters(in: .whitespaces).isEmpty { flushParagraph(); index += 1; continue }
            if let fence = CodeFence(line) {
                flushParagraph()
                let language = fence.language
                index += 1
                var code: [String] = []
                while index < lines.count && !fence.closes(lines[index]) {
                    code.append(lines[index])
                    index += 1
                }
                let diagram = language == "mermaid" && index < lines.count
                if index < lines.count { index += 1 }
                hasDiagrams = hasDiagrams || diagram
                let languageClass = language.isEmpty ? "" : " class=\"language-\(escapeHTML(language))\""
                html += "<pre\(diagram ? " data-mermaid" : "")><code\(languageClass)>\(escapeHTML(code.joined(separator: "\n")))</code></pre>"
                continue
            }
            if index + 1 < lines.count && isTableRow(line) && isTableSeparator(lines[index + 1]), splitTableRow(line).count == splitTableRow(lines[index + 1]).count {
                flushParagraph()
                let header = splitTableRow(line)
                let alignment = splitTableRow(lines[index + 1]).map { marker in
                    marker.hasSuffix(":") ? (marker.hasPrefix(":") ? "center" : "right") : "left"
                }
                func renderRow(_ cells: [String], tag: String) -> String {
                    let columns = header.indices.map { column in
                        let text = cells.indices.contains(column) ? inlineHTML(cells[column]) : ""
                        let align = alignment.indices.contains(column) ? alignment[column] : "left"
                        return "<\(tag) style=\"text-align:\(align)\">\(text)</\(tag)>"
                    }
                    return "<tr>" + columns.joined() + "</tr>"
                }
                html += "<div class=\"table-scroll\"><table><thead>" + renderRow(header, tag: "th") + "</thead><tbody>"
                index += 2
                while index < lines.count && isTableRow(lines[index]) {
                    html += renderRow(splitTableRow(lines[index]), tag: "td")
                    index += 1
                }
                html += "</tbody></table></div>"
                continue
            }
            if let match = line.range(of: #"^#{1,3}\s+"#, options: .regularExpression) {
                flushParagraph()
                let level = min(3, line.distance(from: line.startIndex, to: match.upperBound) - 1)
                let title = String(line[match.upperBound...])
                html += "<h\(level)>\(inlineHTML(title))</h\(level)>"
                index += 1; continue
            }
            if line == "---" || line == "***" || line == "___" { flushParagraph(); html += "<hr>"; index += 1; continue }
            if line.hasPrefix(">") {
                flushParagraph()
                var quote: [String] = []
                while index < lines.count && lines[index].hasPrefix(">") { quote.append(String(lines[index].drop { $0 == ">" || $0 == " " })); index += 1 }
                html += "<blockquote>\(quote.map { inlineHTML($0) }.joined(separator: "<br>"))</blockquote>"
                continue
            }
            if isUnorderedListLine(line) {
                flushParagraph(); html += "<ul>"
                while index < lines.count && isUnorderedListLine(lines[index]) {
                    let item = String(lines[index].dropFirst(1)).trimmingCharacters(in: .whitespaces)
                    html += "<li>\(taskHTML(inlineHTML(item)))</li>"; index += 1
                }
                html += "</ul>"; continue
            }
            if isOrderedListLine(line) {
                flushParagraph(); html += "<ol>"
                while index < lines.count && isOrderedListLine(lines[index]) {
                    let item = lines[index].replacingOccurrences(of: #"^\d+\.\s+"#, with: "", options: .regularExpression)
                    html += "<li>\(inlineHTML(item))</li>"; index += 1
                }
                html += "</ol>"; continue
            }
            paragraphLines.append(line); index += 1
        }
        flushParagraph()
        if hasDiagrams { html += MermaidPreview.scripts }
        html += """
        <script>
        (() => {
          function openZoom(image, event) {
            if (!image.naturalWidth || document.querySelector('.image-zoom-overlay')) return;
            const rect = image.getBoundingClientRect();
            const overlay = document.createElement('div');
            overlay.className = 'image-zoom-overlay';
            overlay.setAttribute('role', 'dialog');
            overlay.setAttribute('aria-label', '图片放大预览');
            overlay.innerHTML = '<div class="zoom-tools"><span></span><button aria-label="缩小">−</button><button>适应</button><button aria-label="放大">＋</button><button aria-label="关闭图片放大预览">✕</button></div><div class="zoom-canvas"><img></div>';
            const canvas = overlay.querySelector('.zoom-canvas');
            const enlarged = canvas.querySelector('img');
            const [minus, fit, plus, close] = overlay.querySelectorAll('button');
            const label = overlay.querySelector('span');
            enlarged.src = image.currentSrc || image.src;
            enlarged.alt = image.alt;
            document.body.appendChild(overlay);
            document.body.classList.add('image-zoom-open');
            const initial = Math.max(rect.width * 2, Math.min(image.naturalWidth, 1440));
            const fitWidth = () => Math.min(canvas.clientWidth - 28, (canvas.clientHeight - 28) * image.naturalWidth / image.naturalHeight);
            function resize(width, x, y) {
              if (x == null) {
                const bounds = enlarged.getBoundingClientRect();
                const area = canvas.getBoundingClientRect();
                x = (area.left + area.width / 2 - bounds.left) / bounds.width;
                y = (area.top + area.height / 2 - bounds.top) / bounds.height;
              }
              const min = Math.min(fitWidth(),rect.width);
              const max = Math.max(initial*3, image.naturalWidth);
              width = Math.max(min,Math.min(width,max));
              enlarged.style.width = width + 'px';
              enlarged.style.aspectRatio = image.naturalWidth + '/' + image.naturalHeight;
              canvas.scrollLeft = 14 + width*x - canvas.clientWidth/2;
              canvas.scrollTop = 14 + enlarged.offsetHeight*y - canvas.clientHeight/2;
              minus.disabled = width <= min;
              plus.disabled = width >= max;
              label.textContent = Math.round(width/rect.width*100) + '%  ' + image.alt;
            }
            minus.onclick = () => resize(enlarged.offsetWidth/1.5);
            plus.onclick = () => resize(enlarged.offsetWidth*1.5);
            fit.onclick = () => resize(fitWidth(),0.5,0.5);
            function dismiss() {
              document.removeEventListener('keydown', onKey);
              overlay.remove();
              document.body.classList.remove('image-zoom-open');
              image.focus({preventScroll:true});
            }
            function onKey(e) {
              if (e.key === 'Escape') dismiss();
              if (e.key === '+' || e.key === '=') plus.click();
              if (e.key === '-') minus.click();
            }
            close.onclick = dismiss;
            overlay.onclick = (e) => {
              if (e.target === overlay || canvas.contains(e.target)) dismiss();
            };
            document.addEventListener('keydown', onKey);
            close.focus({preventScroll:true});
            const inside = event.detail && event.clientX >= rect.left && event.clientX <= rect.right &&
                           event.clientY >= rect.top && event.clientY <= rect.bottom;
            resize(initial, inside ? (event.clientX-rect.left)/rect.width : .5,
                            inside ? (event.clientY-rect.top)/rect.height : .5);
          }
          function prepareImage(image) {
            const trigger = image.closest('a') || image;
            const notice = document.createElement('span');
            if (!image.complete) {
              image.hidden = true;
              notice.className = 'image-loading';
              notice.textContent = '正在加载 ' + (image.alt || '图片') + '…';
              trigger.before(notice);
              image.addEventListener('load', () => {
                notice.remove();
                image.hidden = false;
              }, {once:true});
            }
            function failed() {
              notice.className = 'image-error';
              notice.textContent = (image.alt || '图片') + ' 读取失败，请检查路径或访问权限';
              trigger.replaceWith(notice);
            }
            image.addEventListener('error', failed, {once:true});
            if (image.complete && !image.naturalWidth) { failed(); return; }
            image.title = '点击放大';
            if (trigger === image) {
              image.tabIndex = 0;
              image.onkeydown = e => {
                if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); image.click(); }
              };
            }
            trigger.onclick = event => {
              event.preventDefault();
              openZoom(image, event);
            };
          }
          document.querySelectorAll('img.markdown-image').forEach(prepareImage);
          window.renderDiagrams?.(prepareImage);
        })();
        </script></body></html>
        """
        return html
    }

    private func inlineHTML(_ value: String) -> String {
        var html = escapeHTML(value)
        var protected: [String] = []
        func protect(_ pattern: String, transform: ([String]) -> String) {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
            let source = html as NSString
            let fullRange = NSRange(location: 0, length: source.length)
            var result = ""
            var cursor = 0
            for match in regex.matches(in: html, range: fullRange) {
                result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                var captures: [String] = []
                for index in 1..<match.numberOfRanges {
                    let range = match.range(at: index)
                    captures.append(range.location == NSNotFound ? "" : source.substring(with: range))
                }
                let token = "\u{E000}\(protected.count)\u{E001}"
                protected.append(transform(captures))
                result += token
                cursor = match.range.location + match.range.length
            }
            if cursor < source.length { result += source.substring(from: cursor) }
            html = result
        }
        protect(#"`([^`]+)`"#) { captures in "<code>\(captures.first ?? "")</code>" }
        protect(#"!\[([^\]]*)\]\(([^)]+)\)"#) { captures in
            let alt = captures.first ?? ""
            let target = captures.dropFirst().first ?? ""
            return "<img class=\"markdown-image\" alt=\"\(alt)\" src=\"\(imageSource(for: target))\">"
        }
        protect(#"\[([^\]]+)\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)"#) { captures in
            let label = captures.first ?? ""
            let target = captures.dropFirst().first ?? ""
            if isImageResource(target) {
                return "<a class=\"image-link\" href=\"\(target)\"><img class=\"markdown-image\" alt=\"\(label)\" src=\"\(imageSource(for: target))\"></a>"
            }
            return "<a href=\"\(target)\">\(label)</a>"
        }
        html = html.replacingOccurrences(of: #"\*\*([^*]+)\*\*|__([^_]+)__"#, with: "<strong>$1$2</strong>", options: .regularExpression)
        html = html.replacingOccurrences(of: #"(?<!\*)\*([^*]+)\*(?!\*)|(?<![\w])_([^_]+)_(?![\w])"#, with: "<em>$1$2</em>", options: .regularExpression)
        html = html.replacingOccurrences(of: #"~~([^~]+)~~"#, with: "<del>$1</del>", options: .regularExpression)
        for (index, fragment) in protected.enumerated() {
            html = html.replacingOccurrences(of: "\u{E000}\(index)\u{E001}", with: fragment)
        }
        return html
    }

    private func isImageResource(_ value: String) -> Bool {
        let path = value.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? value
        let extensionName = URL(fileURLWithPath: String(path.prefix { $0 != "#" })).pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp", "ico"].contains(extensionName)
    }

    private func imageSource(for target: String) -> String {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("data:") || trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        guard let baseURL = markdownBaseURL else { return trimmed }

        let pathOnly = trimmed
            .split(separator: "?", maxSplits: 1, omittingEmptySubsequences: true).first
            .flatMap { $0.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: true).first }
            .map(String.init) ?? trimmed
        let path = pathOnly.replacingOccurrences(of: "&amp;", with: "&")
        let resolvedURL: URL
        if let fileURL = URL(string: path), fileURL.isFileURL {
            resolvedURL = fileURL
        } else {
            resolvedURL = URL(fileURLWithPath: path.removingPercentEncoding ?? path, relativeTo: baseURL).standardizedFileURL
        }
        return localImages.register(resolvedURL)
    }

    private func escapeHTML(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func taskHTML(_ value: String) -> String {
        if value.hasPrefix("[x] ") || value.hasPrefix("[X] ") { return "<span class=\"task\">☑</span> " + String(value.dropFirst(4)) }
        if value.hasPrefix("[ ] ") { return "<span class=\"task\">☐</span> " + String(value.dropFirst(4)) }
        return value
    }

    private func isUnorderedListLine(_ line: String) -> Bool { line.range(of: #"^\s*[-*+]\s+"#, options: .regularExpression) != nil }
    private func isOrderedListLine(_ line: String) -> Bool { line.range(of: #"^\s*\d+\.\s+"#, options: .regularExpression) != nil }
    private func isTableRow(_ line: String) -> Bool { line.contains("|") }
    private func isTableSeparator(_ line: String) -> Bool {
        let cells = splitTableRow(line)
        return !cells.isEmpty && cells.allSatisfy { $0.range(of: #"^:?-{3,}:?$"#, options: .regularExpression) != nil }
    }
    private func splitTableRow(_ line: String) -> [String] {
        var value = line.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("|") { value.removeFirst() }
        if value.hasSuffix("|") { value.removeLast() }
        var cells = [""]
        for character in value {
            if character == "|", cells[cells.count - 1].last == "\\" {
                cells[cells.count - 1].removeLast()
            } else if character == "|" {
                cells.append("")
                continue
            }
            cells[cells.count - 1].append(character)
        }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private func sizeString(_ text: String) -> String { let size = text.data(using: .utf8)?.count ?? 0; return size > 1024 ? String(format: "%.1f KB", Double(size) / 1024) : "\(size) B" }
    private func wordCount(_ text: String) -> Int { text.filter { !$0.isWhitespace }.count }

    func installMenus() {
        let main = NSMenu()
        func menu(_ title: String, _ items: [(String, Selector, String)], target: AnyObject?) {
            let submenu = NSMenu(title: title)
            main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = submenu
            for (name, action, key) in items {
                submenu.addItem(withTitle: name, action: action, keyEquivalent: key).target = target
            }
        }
        menu("墨页", [("退出墨页", #selector(NSApplication.terminate(_:)), "q")], target: NSApp)
        menu("文件", [("新建", #selector(newFile), "n"), ("导入…", #selector(importFiles), "o"),
                    ("打开目录…", #selector(importDirectory), "O"), ("保存", #selector(saveFile), "s"),
                    ("关闭文档", #selector(closeDocument(_:)), "w")], target: self)
        menu("编辑", [("撤销", Selector(("undo:")), "z"), ("重做", Selector(("redo:")), "Z"),
                    ("剪切", #selector(NSText.cut(_:)), "x"), ("拷贝", #selector(NSText.copy(_:)), "c"),
                    ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a")], target: nil)
        menu("显示", [("文件", #selector(showFiles), "1"), ("打开历史", #selector(showRecent), "2"),
                    ("切换文件列表", #selector(toggleSidebar), "b")], target: self)
        NSApp.mainMenu = main
    }

    func save(_ index: Int) -> Bool {
        let file = files[index]
        var destination = file.url
        if destination == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
            panel.nameFieldStringValue = file.name
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK else { return false }
            destination = panel.url
        }
        guard let url = destination?.standardizedFileURL else { return false }
        if files.contains(where: { $0.id != file.id && $0.url?.standardizedFileURL.path == url.path }) {
            statusLabel.stringValue = "该文件已打开，请另选文件名"
            return false
        }
        do {
            try file.content.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            statusIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            statusIcon.contentTintColor = .systemRed
            statusLabel.stringValue = "保存失败"
            statusLabel.toolTip = error.localizedDescription
            return false
        }
        forgetClosedPath(url)
        files[index].url = url
        files[index].name = url.lastPathComponent
        files[index].updatedAt = Date()
        files[index].isDirty = false
        if currentID == file.id {
            if file.url == nil {
                markdownBaseURL = url.deletingLastPathComponent()
                documentTitle.toolTip = url.path
                preview.loadHTMLString(markdownToHTML(file.content), baseURL: markdownBaseURL)
            }
            updateStatus(files[index])
            statusLabel.stringValue = "已保存"
            statusLabel.toolTip = nil
        }
        reloadFileList()
        return true
    }

    func confirmClosing() -> Bool {
        let pending = files.indices.filter { files[$0].isDirty }
        guard !pending.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = "保存 \(pending.count) 个文档的更改？"
        alert.informativeText = pending.map { documentLabel(files[$0]) }.joined(separator: "、")
        alert.addButton(withTitle: "全部保存")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "放弃更改").hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return pending.allSatisfy { save($0) }
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    private func setList(_ list: WorkspaceView) {
        activeView = list
        sidebarTitle.stringValue = list == .files ? "文件" : "打开历史"
        updateRailSelection()
        reloadFileList()
    }
    @objc private func showFiles() { if sidebarCollapsed { toggleSidebar() }; setList(.files) }
    @objc private func showRecent() { if sidebarCollapsed { toggleSidebar() }; setList(.recent) }
    @objc private func toggleSidebar() {
        sidebarCollapsed.toggle()
        sidebarWidthConstraint.constant = sidebarCollapsed ? 0 : 245
        railToggleButton.image = NSImage(systemSymbolName: sidebarCollapsed ? "sidebar.right" : "sidebar.left", accessibilityDescription: sidebarCollapsed ? "展开文件列表" : "收起文件列表")
        railToggleButton.toolTip = sidebarCollapsed ? "展开文件列表" : "收起文件列表"
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            view.layoutSubtreeIfNeeded()
        }
        sidebarView.isHidden = sidebarCollapsed
        railToggleButton.image = railToggleButton.image?.withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
    }
    private func updateRailSelection() {
        for (button, selected) in [(filesButton, activeView == .files), (recentButton, activeView == .recent)] {
            button.contentTintColor = selected ? .controlAccentColor : .secondaryLabelColor
            button.layer?.backgroundColor = selected ? NSColor.controlAccentColor.withAlphaComponent(0.13).cgColor : nil
        }
    }
    @objc private func modeChanged() { displayMode = modeControl.selectedSegment == 0 ? .editor : modeControl.selectedSegment == 1 ? .split : .preview; editorPane.isHidden = displayMode == .preview; previewPane.isHidden = displayMode == .editor; contentSplit.isHidden = false; if displayMode == .split { contentSplit.setPosition(contentSplit.bounds.width * 0.5, ofDividerAt: 0) } }
    @objc func saveFile() {
        if let index = files.firstIndex(where: { $0.id == currentID }) { _ = save(index) }
    }

    @objc func newFile() {
        let alert = NSAlert()
        alert.messageText = "新建文件"
        alert.informativeText = "输入 Markdown 文件名"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 250, height: 24))
        field.stringValue = "未命名.md"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "创建文件")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        createFile(field.stringValue)
    }

    private func createFile(_ input: String) {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("/") else { statusLabel.stringValue = "文件名无效"; return }
        let name = raw.lowercased().hasSuffix(".md") ? raw : "\(raw).md"
        var file = MarkdownFile(name: name, content: "# \(name.dropLast(3))\n\n")
        file.isDirty = true
        files.insert(file, at: 0)
        currentID = file.id
        if displayMode == .preview { modeControl.selectedSegment = 1; modeChanged() }
        presentOpenedFile()
        view.window?.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    }

    private func presentOpenedFile() {
        searchText = ""
        searchField.stringValue = ""
        setList(.files)
        loadCurrentFile()
    }
    @objc func importFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["md", "markdown", "txt"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK { openURLs(panel.urls) }
    }

    @objc func importDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "打开目录"
        panel.message = "选择文件夹，或按 ⇧⌘G 输入目录路径"
        if panel.runModal() == .OK { openURLs(panel.urls) }
    }

    func openURLs(_ urls: [URL]) {
        var opened = false
        for url in urls.map(\.standardizedFileURL) {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                statusLabel.stringValue = "路径不存在"
                continue
            }
            if isDirectory.boolValue {
                guard mergeDirectory(url) else {
                    statusLabel.stringValue = "目录中没有 Markdown 文件"
                    continue
                }
            } else if let file = files.first(where: { $0.url?.standardizedFileURL.path == url.path }) {
                currentID = file.id
            } else if let file = readMarkdownFile(url) {
                forgetClosedPath(url)
                files.insert(file, at: 0)
                currentID = file.id
            } else {
                statusLabel.stringValue = "无法读取，请选择 UTF-8 Markdown 或文本文件"
                continue
            }
            opened = true
        }
        if opened { presentOpenedFile() }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { filteredFiles().count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? { let file = filteredFiles()[row]; let cell = DocumentCell(); let nameEnd = cell.configureClose(for: file, in: self); let image = NSImageView(image: NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil) ?? NSImage()); image.contentTintColor = .controlAccentColor; let name = NSTextField(labelWithString: (file.isDirty ? "• " : "") + file.name); name.lineBreakMode = .byTruncatingMiddle; cell.toolTip = file.url?.path ?? file.name; name.font = NSFont.systemFont(ofSize: 12, weight: .semibold); let detail = NSTextField(labelWithString: locations[file.id] ?? closedURLs[file.id]?.deletingLastPathComponent().lastPathComponent ?? file.preview.replacingOccurrences(of: "#", with: "")); detail.font = NSFont.systemFont(ofSize: 10); detail.textColor = .secondaryLabelColor; detail.lineBreakMode = .byTruncatingTail; let time = NSTextField(labelWithString: file.updatedAt.formatted(.relative(presentation: .named))); time.font = NSFont.systemFont(ofSize: 9); time.textColor = .tertiaryLabelColor; let texts = NSStackView(views: [name, detail, time]); texts.orientation = .vertical; texts.alignment = .leading; texts.spacing = 2; cell.addSubview(image); cell.addSubview(texts); image.translatesAutoresizingMaskIntoConstraints = false; texts.translatesAutoresizingMaskIntoConstraints = false; NSLayoutConstraint.activate([image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 9), image.centerYAnchor.constraint(equalTo: cell.centerYAnchor), image.widthAnchor.constraint(equalToConstant: 17), image.heightAnchor.constraint(equalToConstant: 17), texts.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8), texts.trailingAnchor.constraint(equalTo: nameEnd, constant: -5), texts.centerYAnchor.constraint(equalTo: cell.centerYAnchor)]); return cell }
    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        let visible = filteredFiles()
        guard !updatingSelection, visible.indices.contains(row), visible[row].id != currentID else { return }
        if let url = closedURLs[visible[row].id] {
            guard let file = readMarkdownFile(url) else {
                statusLabel.stringValue = "无法重新打开「\(url.lastPathComponent)」"
                reloadFileList()
                return
            }
            forgetClosedPath(url)
            files.insert(file, at: 0)
            currentID = file.id
        } else {
            currentID = visible[row].id
        }
        loadCurrentFile()
    }
    func controlTextDidChange(_ obj: Notification) { searchText = searchField.stringValue; reloadFileList() }
    func textDidChange(_ notification: Notification) {
        guard notification.object as? NSTextView === editor,
              let index = files.firstIndex(where: { $0.id == currentID }) else { return }
        files[index].content = editor.string
        files[index].isDirty = true
        updateStatus(files[index])
        reloadFileList()
        previewUpdate?.cancel()
        let update = DispatchWorkItem { [weak self] in
            guard let self, self.currentID != nil else { return }
            self.preview.loadHTMLString(self.markdownToHTML(self.editor.string), baseURL: self.markdownBaseURL)
        }
        previewUpdate = update
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120), execute: update)
    }
}

@main
struct MarkdownReviewMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
