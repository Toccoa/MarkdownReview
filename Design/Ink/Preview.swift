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


extension NSColor {
    static func ink(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name:nil) { appearance in
            let rgb = appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16)/255, green: CGFloat(rgb >> 8 & 255)/255, blue: CGFloat(rgb & 255)/255, alpha: 1)
        }
    }
    static let paper = ink(0xffffff,0x1d1e21)
    static let source = ink(0xfafafc,0x202126)
    static let inkText = ink(0x272931,0xe7e8ec)
    static let mutedInk = ink(0x737783,0xa4a6af)
    static let focusInk = ink(0x375eae,0xa7c4ff)
    static let inkRule = ink(0xe3e4e9,0x36383d)
}
final class Surface: NSView {
    var fill: NSColor
    var radius: CGFloat
    init(_ fill:NSColor, _ radius:CGFloat = 0) {
        self.fill = fill; self.radius = radius; super.init(frame:.zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        fill.setFill()
        NSBezierPath(roundedRect:bounds,xRadius:radius,yRadius:radius).fill()
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
}
extension NSView {
    func place(_ items:NSView...) {
        for item in items { item.translatesAutoresizingMaskIntoConstraints = false; addSubview(item) }
    }
    func span(_ parent:NSView, _ inset:CGFloat = 0) {
        NSLayoutConstraint.activate([leadingAnchor.constraint(equalTo: parent.leadingAnchor,constant:inset),
                                      trailingAnchor.constraint(equalTo: parent.trailingAnchor,constant:-inset)])
    }
}
final class InkButton: NSButton {
    var selected = false { didSet { setAccessibilityValue(selected ? 1:0); needsDisplay = true } }
    var pill = false
    var hovered = false
    override var alignmentRectInsets:NSEdgeInsets { .init() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner as? InkButton === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero, options:[.activeInKeyWindow,.inVisibleRect,.mouseEnteredAndExited],owner:self,userInfo:nil))
    }
    override func mouseEntered(with event:NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hovered = false; needsDisplay = true }
    override func draw(_ dirtyRect:NSRect) {
        if selected || hovered || isHighlighted {
            let bg:NSColor = selected ? .ink(0xffffff,0x51535d) : NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.12:0.055)
            let path = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:pill ? 14:7,yRadius:pill ? 14:7)
            if selected {
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowBlurRadius=3
                shadow.shadowOffset=NSSize(width:0,height:-1)
                shadow.shadowColor=NSColor.black.withAlphaComponent(0.14)
                shadow.set()
                bg.setFill(); path.fill()
                NSGraphicsContext.restoreGraphicsState()
            } else { bg.setFill(); path.fill() }
        }
        guard !title.isEmpty, let image else { super.draw(dirtyRect); return }
        let tint:NSColor = selected ? .inkText:.ink(0x545965,0xc3c5cd)
        let text = title.trimmingCharacters(in:.whitespaces) as NSString
        let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:12.5,weight:selected ? .semibold:.medium),.foregroundColor:tint]
        let t=text.size(withAttributes:attrs)
        let symbol=image.withSymbolConfiguration(.init(hierarchicalColor:tint)) ?? image
        let size=symbol.size
        let x=round((bounds.width-size.width-t.width-5)/2)
        symbol.draw(in:NSMakeRect(x,round((bounds.height-size.height)/2),size.width,size.height),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        text.draw(at:NSPoint(x:x+size.width+5,y:round((bounds.height-t.height)/2)),withAttributes:attrs)
    }
}

final class InkRow:NSTableRowView {
    override func drawSelection(in dirtyRect:NSRect) {
        NSColor.ink(0xdce6fa,0x364967).setFill()
        NSBezierPath(roundedRect:bounds.insetBy(dx:0,dy:1),xRadius:8,yRadius:8).fill()
    }
    override var interiorBackgroundStyle:NSView.BackgroundStyle { .normal }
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
final class LineNumbers: NSView {
    override var isFlipped:Bool { true }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect:NSRect) {
        guard let editor=superview as? NSTextView, let layout = editor.layoutManager, let container=editor.textContainer else {return}
        let origin=editor.textContainerOrigin
        let rect=NSMakeRect(0,max(0,dirtyRect.minY-origin.y-30),container.containerSize.width,dirtyRect.height+60)
        let visible=layout.glyphRange(forBoundingRect:rect,in:container)
        guard visible.length>0 else {return}
        let source = editor.string as NSString
        let start = layout.characterIndexForGlyph(at:visible.location)
        var number=1
        if start>0 { number += source.substring(to:start).reduce(0) { $1=="\n" ? $0+1:$0 } }
        let attributes:[NSAttributedString.Key:Any] = [.font:NSFont.monospacedDigitSystemFont(ofSize:11.5,weight:.regular),.foregroundColor:NSColor.ink(0x999eac,0x777d8e)]
        layout.enumerateLineFragments(forGlyphRange:visible) { rect,used,_,glyphs,_ in
            let index=layout.characterIndexForGlyph(at:glyphs.location)
            guard index==0 || source.character(at:index-1)==10 else {return}
            let label=String(number) as NSString
            let y = origin.y + used.minY + 3
            label.draw(at:NSPoint(x:self.bounds.width-14-label.size(withAttributes:attributes).width,y:y),withAttributes:attributes)
            number+=1
        }
    }
}
final class MarkdownEditor:NSTextView {
    let numbers = LineNumbers()
    override func layout() {
        super.layout()
        let column = min(1280, max(740, 460 + bounds.width * 0.38))
        let margin = max(44, floor((bounds.width - column) / 2))
        if textContainerInset.width != margin {
            textContainerInset=NSMakeSize(margin,31)
        }
        numbers.frame=NSMakeRect(margin-44,0,44,bounds.height)
        numbers.needsDisplay=true
    }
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

final class WorkspaceWindow: NSWindow {
    private var consumeMouseUp = false

    override func sendEvent(_ event: NSEvent) {
        // Handle the transparent title bar before AppKit applies its zoom/minimize preference.
        if event.type == .leftMouseDown {
            consumeMouseUp = false
            if event.clickCount == 2, attachedSheet == nil,
               let workspace = contentViewController as? WorkspaceViewController,
               workspace.isTitleBarBackground(event.locationInWindow) {
                consumeMouseUp = true
                toggleFullScreen(nil)
                return
            }
        } else if event.type == .leftMouseUp, consumeMouseUp {
            consumeMouseUp = false
            return
        }
        super.sendEvent(event)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let controller = WorkspaceViewController()
    // This empty toolbar aligns the window buttons with our custom header.
    // Leaving it attached in full screen reserves a second, blank toolbar row.
    private let windowedToolbar = NSToolbar(identifier: "Ink")

    // Finder can send open-document events before didFinishLaunching.
    func applicationWillFinishLaunching(_ notification: Notification) {
        let available = NSScreen.main?.visibleFrame.size ?? NSSize(width:1320,height:826)
        let rect = NSRect(x:0,y:0,width:min(1320,available.width-40),height:min(826,available.height-40))
        window = WorkspaceWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.isReleasedWhenClosed = false
        window.title = "墨页"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = false
        window.toolbarStyle = .unified
        window.toolbar = windowedToolbar
        window.minSize = NSSize(width: 980, height: 650)
        window.delegate = self
        window.contentViewController = controller
        window.setContentSize(rect.size)
        window.center()
        controller.installMenus()
        window.initialFirstResponder = controller.view
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        showWorkspace()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let documents = urls.filter(\.isFileURL)
        guard !documents.isEmpty else { return }
        controller.openURLs(documents)
        showWorkspace()
    }

    private func showWorkspace() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        window.toolbar = nil
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        window.toolbar = windowedToolbar
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        window.toolbar = windowedToolbar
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
    private lazy var filesButton = button("folder","文件","文件  ⌘1",#selector(showFiles),13)
    private var expandButton:InkButton!
    private var titleInset:NSLayoutConstraint!
    private lazy var modeButtons = [
        button("pencil","编辑","编辑",#selector(changeMode(_:)),12),
        button("rectangle.split.2x1","分屏","分屏",#selector(changeMode(_:)),13),
        button("eye","预览","预览",#selector(changeMode(_:)),13)
    ]
    private lazy var recentButton = button("clock","最近","打开历史  ⌘2",#selector(showRecent),13)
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

    private let statusIcon = NSImageView(image: NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) ?? NSImage())
    private let statusLabel = NSTextField(labelWithString: "准备就绪")
    private let wordCountLabel = NSTextField(labelWithString: "0 字")
    private var selectedMode = 1
    private var sampleID: UUID?
    private let fileCountLabel = NSTextField(labelWithString: "")
    private var tableScroll: NSScrollView!
    private var sidebarView: NSView!
    private var sidebarWidthConstraint: NSLayoutConstraint!
    private var sidebarCollapsed = false
    private var railToggleButton: NSButton!
    private let documentHeader = Surface(.ink(0xfdfdfe,0x232429))

    func isTitleBarBackground(_ point: NSPoint) -> Bool {
        let band = documentHeader.convert(documentHeader.bounds, to: nil)
        guard point.y >= band.minY, point.y < band.maxY,
              let frame = view.window?.contentView?.superview else { return false }
        var hit = frame.hitTest(point)
        while let item = hit {
            if item is NSButton || item is NSSegmentedControl { return false }
            hit = item.superview
        }
        return true
    }

    override func loadView() {
        view = Surface(.paper)
        if let url = Bundle.main.url(forResource:"湖畔手记",withExtension:"md"), let text = try? String(contentsOf:url,encoding:.utf8) {
            files.insert(MarkdownFile(name:"湖畔手记.md",content:text),at:0)
            sampleID = files.first?.id
            files.append(MarkdownFile(name:"阅读摘录.md",content:"# 阅读摘录\n\n> 行到水穷处，坐看云起时。\n\n王维《终南别业》"))
            files.append(MarkdownFile(name:"出行清单.md",content:"# 出行清单\n\n- [x] 预订车票\n- [ ] 整理行李\n- [ ] 检查相机电量"))
        }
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
            contentSplit.setPosition(contentSplit.bounds.width * 0.46, ofDividerAt: 0)
        }
    }


    private func button(_ sf:String, _ title:String, _ hint:String, _ action:Selector, _ size:CGFloat = 14) -> InkButton {
        let b = InkButton()
        b.isBordered = false
        b.title = title
        b.font = .systemFont(ofSize:12.5, weight:.medium)
        b.image = NSImage(systemSymbolName:sf, accessibilityDescription:hint)?.withSymbolConfiguration(.init(pointSize:size, weight:.regular))
        b.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        b.contentTintColor = .ink(0x555962,0xd5d6da)
        b.target = self; b.action = action
        b.toolTip = hint
        b.setAccessibilityLabel(hint)
        b.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return b
    }

    private func group(_ buttons:[InkButton]) -> NSView {
        let stack = NSStackView(views:buttons)
        stack.distribution = .fillEqually
        stack.spacing = 0
        let base = Surface(.ink(0xe8eaf0,0x303238),16)
        base.place(stack)
        stack.span(base,2)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo:base.centerYAnchor),
            base.heightAnchor.constraint(equalToConstant:32)
        ])
        for b in buttons {
            b.pill = true
            b.heightAnchor.constraint(equalToConstant:28).isActive=true
        }
        return base
    }

    private func buildLayout() {
        let sidebar = makeSidebar()
        sidebarView = sidebar
        let main = makeDocument()
        let rule = Surface(.inkRule)
        view.place(sidebar,main,rule)
        sidebarWidthConstraint = sidebar.widthAnchor.constraint(equalToConstant:228)
        NSLayoutConstraint.activate([
            sidebarWidthConstraint,
            sidebar.leadingAnchor.constraint(equalTo:view.leadingAnchor),sidebar.topAnchor.constraint(equalTo:view.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo:view.bottomAnchor),
            main.leadingAnchor.constraint(equalTo:sidebar.trailingAnchor),main.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            main.topAnchor.constraint(equalTo:view.topAnchor),main.bottomAnchor.constraint(equalTo:view.bottomAnchor),
            rule.trailingAnchor.constraint(equalTo:sidebar.trailingAnchor),rule.widthAnchor.constraint(equalToConstant:1),
            rule.topAnchor.constraint(equalTo:view.topAnchor),rule.bottomAnchor.constraint(equalTo:view.bottomAnchor)
        ])
    }

    private func makeSidebar() -> NSView {
        let wrapper = Surface(.ink(0xf1f3f8,0x25272d))
        let bar = NSView()
        wrapper.place(bar)
        let tabs = group([filesButton,recentButton])
        searchField.placeholderString = "搜索文件或正文"
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        searchField.controlSize = .large
        searchField.font = .systemFont(ofSize:13)
        searchField.focusRingType = .none
        let add = button("square.and.pencil","","新建文档  ⌘N",#selector(newFile),16)
        railToggleButton = button("sidebar.left","","收起文件列表  ⌘B",#selector(toggleSidebar),16)
        tableView.headerView=nil; tableView.delegate=self; tableView.dataSource=self
        tableView.style = .plain; tableView.rowHeight=39; tableView.intercellSpacing = .zero
        tableView.focusRingType = .none; tableView.backgroundColor = .clear
        let column=NSTableColumn(identifier:.init("file"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableScroll=NSScrollView()
        tableScroll.documentView=tableView; tableScroll.hasVerticalScroller=true
        tableScroll.autohidesScrollers=true; tableScroll.drawsBackground=false
        fileCountLabel.font = .systemFont(ofSize:11.5,weight:.medium)
        fileCountLabel.textColor = .mutedInk
        let directory=button("folder","打开目录","打开目录  ⇧⌘O",#selector(importDirectory),14)
        let importFile=button("square.and.arrow.down","导入文件","导入文件  ⌘O",#selector(importFiles),14)
        let rule = Surface(.inkRule)
        let bottom = NSStackView(views:[directory,importFile])
        bottom.distribution = .fillEqually; bottom.spacing=0
        for b in [directory,importFile] { b.heightAnchor.constraint(equalToConstant:33).isActive=true }
        bar.place(railToggleButton,add,tabs,searchField,fileCountLabel,tableScroll,bottom,rule)
        tabs.span(bar,14); searchField.span(bar,14); tableScroll.span(bar,10); rule.span(bar,14); bottom.span(bar,9)
        NSLayoutConstraint.activate([
            bar.widthAnchor.constraint(equalToConstant:228),bar.leadingAnchor.constraint(equalTo:wrapper.leadingAnchor),
            bar.topAnchor.constraint(equalTo:wrapper.topAnchor),bar.bottomAnchor.constraint(equalTo:wrapper.bottomAnchor),
            railToggleButton.trailingAnchor.constraint(equalTo:bar.trailingAnchor,constant:-12),
            railToggleButton.centerYAnchor.constraint(equalTo:bar.topAnchor,constant:27),
            railToggleButton.widthAnchor.constraint(equalToConstant:31),railToggleButton.heightAnchor.constraint(equalToConstant:30),
            add.trailingAnchor.constraint(equalTo:railToggleButton.leadingAnchor,constant:-5),add.centerYAnchor.constraint(equalTo:railToggleButton.centerYAnchor),
            add.widthAnchor.constraint(equalToConstant:31),add.heightAnchor.constraint(equalToConstant:30),
            tabs.topAnchor.constraint(equalTo:bar.topAnchor,constant:62),
            searchField.topAnchor.constraint(equalTo:tabs.bottomAnchor,constant:14),
            fileCountLabel.leadingAnchor.constraint(equalTo:bar.leadingAnchor,constant:18),
            fileCountLabel.topAnchor.constraint(equalTo:searchField.bottomAnchor,constant:22),
            tableScroll.topAnchor.constraint(equalTo:fileCountLabel.bottomAnchor,constant:8),
            tableScroll.bottomAnchor.constraint(equalTo:rule.topAnchor,constant:-8),
            bottom.bottomAnchor.constraint(equalTo:bar.bottomAnchor,constant:-9),
            rule.bottomAnchor.constraint(equalTo:bottom.topAnchor,constant:-7),rule.heightAnchor.constraint(equalToConstant:1)
        ])
        return wrapper
    }

    private func makeDocument() -> NSView {
        let doc = Surface(.paper)
        let header = documentHeader
        let topLine = Surface(.inkRule)
        documentTitle.font = .systemFont(ofSize:14,weight:.semibold)
        documentTitle.lineBreakMode = .byTruncatingMiddle
        documentTitle.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        documentTitle.textColor = .inkText
        documentSubtitle.font = .systemFont(ofSize:12)
        documentSubtitle.textColor = .mutedInk
        expandButton = button("sidebar.left","","展开文件列表  ⌘B",#selector(toggleSidebar),16)
        expandButton.isHidden = true
        expandButton.widthAnchor.constraint(equalToConstant:32).isActive=true
        expandButton.heightAnchor.constraint(equalToConstant:30).isActive=true
        let fileIcon = NSImageView(image:NSImage(systemSymbolName:"doc.text",accessibilityDescription:nil)!)
        fileIcon.symbolConfiguration = .init(pointSize:15,weight:.regular)
        fileIcon.contentTintColor = .mutedInk
        let titleGroup = NSStackView(views:[expandButton,fileIcon,documentTitle,closeButton])
        titleGroup.setVisibilityPriority(.mustHold, for: closeButton)
        titleGroup.spacing = 8
        titleGroup.setHuggingPriority(.defaultLow,for:.horizontal)
        titleGroup.setVisibilityPriority(.mustHold,for:documentTitle)
        titleInset = titleGroup.leadingAnchor.constraint(equalTo:header.leadingAnchor,constant:22)
        let modes = group(modeButtons)
        selectedMode = 1; modeButtons[1].selected = true
        let save = button("checkmark.circle","保存","保存  ⌘S",#selector(saveFile),14)
        let divider = Surface(.inkRule)
        header.place(titleGroup,modes,divider,save)
        contentSplit.isVertical=true; contentSplit.dividerStyle = .thin
        setupEditorPane(); setupPreviewPane()
        contentSplit.addArrangedSubview(editorPane); contentSplit.addArrangedSubview(previewPane)
        let status=Surface(.ink(0xfcfcfd,0x222328))
        let footLine=Surface(.inkRule)
        for l in [wordCountLabel,statusLabel,documentSubtitle] {
            l.textColor = .mutedInk; l.font = .systemFont(ofSize:11.5)
        }
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        statusIcon.contentTintColor = .mutedInk
        let info=NSStackView(views:[statusIcon,statusLabel])
        info.spacing=5
        let meta=NSStackView(views:[wordCountLabel,documentSubtitle])
        meta.spacing=18
        status.place(info,meta)
        doc.place(header,contentSplit,status,topLine,footLine)
        for v in [header,topLine,contentSplit,footLine,status] { v.span(doc) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo:doc.topAnchor),header.heightAnchor.constraint(equalToConstant:54),
            topLine.topAnchor.constraint(equalTo:header.bottomAnchor),topLine.heightAnchor.constraint(equalToConstant:1),
            contentSplit.topAnchor.constraint(equalTo:topLine.bottomAnchor),contentSplit.bottomAnchor.constraint(equalTo:footLine.topAnchor),
            footLine.heightAnchor.constraint(equalToConstant:1),footLine.bottomAnchor.constraint(equalTo:status.topAnchor),
            status.bottomAnchor.constraint(equalTo:doc.bottomAnchor),status.heightAnchor.constraint(equalToConstant:32),
            titleInset,titleGroup.centerYAnchor.constraint(equalTo:header.centerYAnchor),
            titleGroup.trailingAnchor.constraint(lessThanOrEqualTo:modes.leadingAnchor,constant:-12),
            modes.widthAnchor.constraint(equalToConstant:218),modes.centerYAnchor.constraint(equalTo:header.centerYAnchor),
            modes.trailingAnchor.constraint(equalTo:divider.leadingAnchor,constant:-15),
            divider.widthAnchor.constraint(equalToConstant:1),divider.heightAnchor.constraint(equalToConstant:18),
            divider.centerYAnchor.constraint(equalTo:header.centerYAnchor),divider.trailingAnchor.constraint(equalTo:save.leadingAnchor,constant:-9),
            save.trailingAnchor.constraint(equalTo:header.trailingAnchor,constant:-13),
            save.widthAnchor.constraint(equalToConstant:64),save.heightAnchor.constraint(equalToConstant:30),
            save.centerYAnchor.constraint(equalTo:header.centerYAnchor),
            info.leadingAnchor.constraint(equalTo:status.leadingAnchor,constant:20),info.centerYAnchor.constraint(equalTo:status.centerYAnchor),
            info.trailingAnchor.constraint(lessThanOrEqualTo:meta.leadingAnchor,constant:-10),
            meta.trailingAnchor.constraint(equalTo:status.trailingAnchor,constant:-22),meta.centerYAnchor.constraint(equalTo:status.centerYAnchor)
        ])
        documentControls = [closeButton, modes, divider, save, fileIcon, statusIcon]
        doc.addSubview(emptyPane)
        NSLayoutConstraint.activate([
            emptyPane.leadingAnchor.constraint(equalTo: contentSplit.leadingAnchor),
            emptyPane.trailingAnchor.constraint(equalTo: contentSplit.trailingAnchor),
            emptyPane.topAnchor.constraint(equalTo: contentSplit.topAnchor),
            emptyPane.bottomAnchor.constraint(equalTo: contentSplit.bottomAnchor)
        ])
        return doc
    }
    private func setupEditorPane() {
        editorPane.wantsLayer = true
        editorPane.onDrop = { [weak self] urls in self?.openURLs(urls) }
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.drawsBackground = true; scroll.backgroundColor = .source; editor.backgroundColor = .source; editor.isEditable = true; editor.isRichText = false; editor.usesFontPanel = false; editor.font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular); editor.textColor = .inkText; editor.delegate = self; editor.autoresizingMask = [.width]; editor.minSize = NSSize(width: 0, height: 0); editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude); editor.textContainerInset = NSSize(width: 44, height: 31)
        let paragraph=NSMutableParagraphStyle()
        paragraph.lineSpacing=6
        editor.defaultParagraphStyle=paragraph
        editor.typingAttributes=[.font:editor.font!, .paragraphStyle:paragraph, .foregroundColor:NSColor.inkText]
        scroll.documentView = editor
        editor.addSubview(editor.numbers)
        editor.dropPane = editorPane
        editor.registerForDraggedTypes(editor.registeredDraggedTypes + [.fileURL])
        editor.allowsUndo = true
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.textContainer?.widthTracksTextView = true
        scroll.hasHorizontalScroller = false
        editorPane.addSubview(scroll); scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([scroll.leadingAnchor.constraint(equalTo: editorPane.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: editorPane.trailingAnchor), scroll.topAnchor.constraint(equalTo: editorPane.topAnchor), scroll.bottomAnchor.constraint(equalTo: editorPane.bottomAnchor)])
    }

    private func setupPreviewPane() {
        previewPane.wantsLayer = true
        previewPane.onDrop = { [weak self] urls in self?.openURLs(urls) }
        preview.setValue(false, forKey: "drawsBackground")
        preview.dropPane = previewPane
        preview.registerForDraggedTypes(preview.registeredDraggedTypes + [.fileURL])
        preview.navigationDelegate = self
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        previewPane.addSubview(preview); preview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([preview.leadingAnchor.constraint(equalTo: previewPane.leadingAnchor), preview.trailingAnchor.constraint(equalTo: previewPane.trailingAnchor), preview.topAnchor.constraint(equalTo: previewPane.topAnchor), preview.bottomAnchor.constraint(equalTo: previewPane.bottomAnchor)])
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
        editor.textStorage?.addAttribute(.paragraphStyle,value:editor.defaultParagraphStyle!,range:NSRange(location:0,length:(file.content as NSString).length))
        colorSource()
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
        documentSubtitle.stringValue = "\(sizeString(file.content))     UTF-8"
        wordCountLabel.stringValue = "\(wordCount(file.content)) 字"
        statusIcon.contentTintColor = file.isDirty ? .systemOrange : .mutedInk
        statusIcon.image = NSImage(systemSymbolName: file.isDirty ? "pencil" : file.url == nil ? "doc.text" : "checkmark", accessibilityDescription: nil)
        statusLabel.toolTip = nil
        statusLabel.stringValue = file.url == nil && !file.isDirty ? "示例文档" : state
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

        :root { --body:#353941; --title:#191b21; --line:#e5e7eb; --header:#f6f7fa; --accent:#385fa5; --paper:#fff; --quote:#656e80; }
        @media(prefers-color-scheme:dark) {
          :root { --body:#dadce4; --title:#f0f1f5; --line:#393b41; --header:#282a30; --accent:#a7c4ff; --paper:#1d1e21; --quote:#b2b8c6; }
        }
        html { background:var(--paper); }
        body { padding:30px clamp(20px,5vw,72px) 90px; font-size:15.5px; line-height:1.82; color:var(--body); background:var(--paper); }
        .reading-layout {
          --measure:clamp(800px, max(625px + 18vw, 400px + 30vw), 1560px);
          --wide:clamp(960px, 310px + 54vw, 2280px);
          max-width:var(--wide); margin-inline:auto;
        }
        article { min-width:0; }
        article > :is(h1,h2,h3,p,ul,ol,blockquote,hr) { max-width:var(--measure); margin-inline:auto; }
        article > p:has(> :is(img,a.image-link):only-child) { max-width:none; }
        article > :is(h1,h2,h3) { scroll-margin-top:32px; }
        article > :is(.table-scroll,pre,.flow-reader) { margin-inline:auto; }
        .outline { display:none; }
        body :is(h1,h2,h3,strong) { color:var(--title); }
        h1 { font-size:clamp(24px,5.3vw,32px); line-height:1.36; margin:0 0 19px; font-weight:700; letter-spacing:.006em; }
        h2 { margin:29px 0 12px; font-size:21px; line-height:1.4; letter-spacing:.005em; }
        h3 { margin:23px 0 10px; font-size:17px; }
        p { margin:14px 0; }
        img.markdown-image { border:none; border-radius:10px; margin:18px auto; }
        body blockquote { padding:1px 0 1px 16px; border-left:3px solid #91addd; border-radius:0; color:var(--quote); background:none; margin:19px 0; }
        .table-scroll { margin:14px 0 22px; border:1px solid var(--line); border-radius:9px; }
        table { border-collapse:separate; border-spacing:0; font-variant-numeric:tabular-nums; }
        table :is(td,th) { padding:8px 13px; border:none; vertical-align:top; }
        table tr+tr td,table tbody tr:first-child td { border-top:1px solid var(--line); }
        table tr :is(th,td)+:is(th,td) { border-left:1px solid var(--line); }
        body table th { color:var(--title); background:var(--header); font-weight:600; font-size:13.5px; }
        body :is(a,.task) { color:var(--accent); }
        li::marker { color:var(--accent); }
        @media(min-width:760px) {
          body { padding-top:clamp(40px,3vw,80px); font-size:clamp(17px,max(14.5px + .25vw, 10px + .5vw),30px); }
          h1 { font-size:1.95em; margin-bottom:.75em; }
          h2 { font-size:1.4em; margin-top:1.8em; margin-bottom:.65em; }
          h3 { font-size:1.12em; margin-top:1.45em; }
          p { margin-block:.9em; }
          table { font-size:max(14px,.86em); line-height:1.7; }
          body table th { font-size:1em; }
          table :is(td,th) { padding:.65em .95em; }
          pre { font-size:max(14px,.84em); }
          article > .table-scroll, article > pre { max-width:calc(var(--measure) * 1.14); }
          article > .table-scroll:has(th:nth-child(4)) { max-width:none; }
        }
        @media(min-width:1440px) {
          .reading-layout:has(.outline) {
            --rail:clamp(210px,12vw,390px); --gap:clamp(40px,3.5vw,100px);
            max-width:calc(var(--wide) + var(--rail) + var(--gap));
            display:grid; grid-template-columns:minmax(0,1fr) var(--rail); gap:var(--gap);
          }
          .reading-layout:has(.outline:not([open])) { --rail:6em; }
          .outline { display:block; position:sticky; top:clamp(40px,3vw,80px); align-self:start;
            max-height:80vh; overflow:auto; overscroll-behavior:contain; font-size:clamp(14px,.75vw,22px); }
          .outline summary { cursor:pointer; color:var(--quote); font-weight:600; padding:6px 0 12px; }
          .outline button { width:100%; display:block; text-align:left; border:0; background:none; color:var(--quote);
            font:inherit; line-height:1.5; padding:.5em 0 .5em 1em; border-left:2px solid var(--line); cursor:pointer; }
          .outline button.subheading { padding-left:2.1em; font-size:.93em; }
          .outline:not([open]) button { display:none; }
          .outline button:hover { color:var(--title); }
          .outline button[aria-current] { color:var(--accent); border-color:currentColor; font-weight:600; }
        }
        </style></head><body><div class="reading-layout"><article>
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
        html += "</article></div>"
        if hasDiagrams { html += MermaidPreview.scripts }
        html += """
        <script>
        (() => {
          const headings = [...document.querySelectorAll('article > :is(h1,h2,h3)')];
          if (headings.length >= 4) {
            const outline = document.createElement('details');
            outline.className = 'outline';
            outline.open = true;
            const label = document.createElement('summary');
            label.textContent = '文章目录';
            outline.append(label);
            const items = headings.map(heading => {
              const item = document.createElement('button');
              item.textContent = heading.textContent;
              if (heading.tagName === 'H3') item.className = 'subheading';
              item.onclick = () => heading.scrollIntoView({block:'start'});
              outline.append(item);
              return item;
            });
            document.querySelector('.reading-layout').append(outline);
            let active;
            function updateOutline() {
              if (!outline.open || !outline.offsetWidth) return;
              let index = 0, end = headings.length;
              while (index + 1 < end) {
                const middle = Math.floor((index + end) / 2);
                if (headings[middle].getBoundingClientRect().top <= 64) index = middle;
                else end = middle;
              }
              if (scrollY > 0 && scrollY + innerHeight >= document.documentElement.scrollHeight - 2) index = headings.length - 1;
              if (active === items[index]) return;
              active?.removeAttribute('aria-current');
              active = items[index];
              active.setAttribute('aria-current','location');
              if (active.offsetTop < outline.scrollTop || active.offsetTop + active.offsetHeight > outline.scrollTop + outline.clientHeight)
                outline.scrollTop = active.offsetTop - outline.clientHeight / 2;
            }
            addEventListener('scroll', updateOutline, {passive:true});
            addEventListener('resize', updateOutline);
            outline.addEventListener('toggle',updateOutline);
            new ResizeObserver(updateOutline).observe(document.querySelector('article'));
            updateOutline();
          }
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
        if currentID == sampleID, trimmed == "kawaguchi.svg", let url = Bundle.main.url(forResource:"kawaguchi",withExtension:"svg") { return localImages.register(url) }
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
        searchField.placeholderString = list == .files ? "搜索文件或正文" : "搜索最近打开"
        updateRailSelection()
        reloadFileList()
    }
    @objc private func showFiles() { if sidebarCollapsed { toggleSidebar() }; setList(.files) }
    @objc private func showRecent() { if sidebarCollapsed { toggleSidebar() }; setList(.recent) }

    @objc private func toggleSidebar() {
        sidebarCollapsed.toggle()
        sidebarWidthConstraint.constant = sidebarCollapsed ? 0:228
        sidebarView.isHidden = sidebarCollapsed
        expandButton.isHidden = !sidebarCollapsed
        titleInset.constant = sidebarCollapsed ? 88:22
        view.layoutSubtreeIfNeeded()
    }
    private func updateRailSelection() {
        filesButton.selected = activeView == .files
        recentButton.selected = activeView == .recent
    }
    @objc private func changeMode(_ sender:InkButton) {
        guard let index = modeButtons.firstIndex(of:sender) else { return }
        selectedMode = index
        modeChanged()
    }
    @objc private func modeChanged() {
        let index=selectedMode
        displayMode = [.editor,.split,.preview][index]
        for (i,b) in modeButtons.enumerated() { b.selected = index==i }
        editorPane.isHidden = displayMode == .preview
        previewPane.isHidden = displayMode == .editor
        if displayMode == .split { contentSplit.setPosition(contentSplit.bounds.width*0.46,ofDividerAt:0) }
    }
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
        if displayMode == .preview { selectedMode = 1; modeChanged() }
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

    // Keep syntax coloring out of the plain text storage and undo history.
    private func colorSource() {
        guard let layout = editor.layoutManager else { return }
        let source = editor.string as NSString
        let range = NSRange(location:0,length:source.length)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange:range)
        let marker = NSColor.ink(0x9297a4,0x989eae)
        let blue = NSColor.ink(0x315dab,0x99befd)
        let plum = NSColor.ink(0x87509f,0xd3a4ed)
        let pine = NSColor.ink(0x31776e,0x7fcabb)
        let patterns:[(String,NSColor)] = [
            (#"(?m)^#{1,6}\s+.*$"#,blue),
            (#"(?m)^>.*$"#,NSColor.ink(0x68748a,0xadb5c1)),
            (#"(?m)^\s*[-+*] |^\s*\d+\. |^\|[-:| ]+\|$|\|"#,marker),
            (#"\*\*[^*]+\*\*|\x60[^\x60\n]+\x60"#,plum),
            (#"!?\[[^\]\n]*\]\([^\n)]*\)"#,blue),
            (#"\]\([^)\n]+\)"#,pine),
            (#"(?m)^(\|.+?\|\s*.+?\|.*?\|)$\n(?=\|\s*[-:])"#,plum)
        ]
        for (pattern,color) in patterns {
            guard let re=try? NSRegularExpression(pattern:pattern) else {continue}
            for m in re.matches(in:editor.string,range:range) {
                layout.addTemporaryAttribute(.foregroundColor,value:color,forCharacterRange:m.range)
            }
        }
        editor.needsDisplay=true; editor.numbers.needsDisplay=true
    }

    func tableView(_ tableView:NSTableView,rowViewForRow row:Int)->NSTableRowView? { InkRow() }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView? {
        let file = filteredFiles()[row]
        let selected = file.id == currentID
        let cell=DocumentCell()
        let nameEnd = cell.configureClose(for: file, in: self)
        let icon=NSImageView(image:NSImage(systemSymbolName: file.isDirty ? "pencil.line" : "doc.text",accessibilityDescription:nil)!)
        icon.symbolConfiguration = .init(pointSize:14,weight:.regular)
        icon.contentTintColor = file.isDirty ? .systemOrange : selected ? .focusInk : .mutedInk
        let name=NSTextField(labelWithString:file.name)
        name.font = .systemFont(ofSize:13.5,weight:selected ? .semibold:.regular)
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        name.textColor = selected ? .focusInk : .inkText
        cell.toolTip = file.url?.path ?? file.name
        let location = locations[file.id]
        cell.place(icon,name)
        if let location {
            let path = NSTextField(labelWithString: location)
            path.font = .systemFont(ofSize: 11)
            path.textColor = selected ? .focusInk : .secondaryLabelColor
            path.lineBreakMode = .byTruncatingMiddle
            path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            cell.place(path)
            NSLayoutConstraint.activate([
                path.leadingAnchor.constraint(equalTo: name.leadingAnchor),
                path.trailingAnchor.constraint(equalTo: name.trailingAnchor),
                path.centerYAnchor.constraint(equalTo: cell.centerYAnchor, constant: 8)
            ])
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo:cell.leadingAnchor,constant:10),icon.widthAnchor.constraint(equalToConstant:18),
            icon.centerYAnchor.constraint(equalTo:cell.centerYAnchor),
            name.leadingAnchor.constraint(equalTo:icon.trailingAnchor,constant:8),name.centerYAnchor.constraint(equalTo:cell.centerYAnchor,constant:location == nil ? 0 : -7),
            name.trailingAnchor.constraint(equalTo:nameEnd,constant:-5)
        ])
        return cell
    }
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
        colorSource()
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
        app.run()
    }
}
