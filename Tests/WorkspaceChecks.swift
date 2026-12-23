
import Cocoa
import WebKit

@main @MainActor
struct WorkspaceChecks {
    static func main() async throws {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let workspace = WorkspaceViewController()
        let window = NSWindow(contentRect: NSMakeRect(0,0,980,622), styleMask: [.titled,.resizable], backing: .buffered, defer: false)
        window.contentViewController = workspace
        window.setContentSize(NSMakeSize(980,622))
        window.orderBack(nil)
        try await workspace.check(window)
        window.orderOut(nil)
    }
}

extension WorkspaceViewController {
    func check(_ window: NSWindow) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Moye-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        print("Snapshots:",root.path)
        var failures = 0
        func expect(_ ok: Bool, _ title: String) {
            print(ok ? "PASS" : "FAIL", title)
            if !ok {
                failures += 1
                if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" {
                    print("::error file=Tests/WorkspaceChecks.swift::\(title)")
                }
            }
        }
        func settle() async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 300_000_000)
            for _ in 0..<100 where preview.isLoading { try await Task.sleep(nanoseconds: 100_000_000) }
            view.layoutSubtreeIfNeeded()
        }
        func js(_ expression: String) async throws -> Bool {
            try await preview.evaluateJavaScript("Boolean(" + expression + ")") as? Bool == true
        }
        func snapshot(_ name: String) async throws {
            try await settle()
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let web = previewPane.isHiddenOrHasHiddenAncestor ? nil : try await preview.takeSnapshot(configuration: nil)
            let image = NSImage(size: view.bounds.size)
            image.lockFocus()
            bitmap.draw(in: view.bounds)
            web?.draw(in: preview.convert(preview.bounds, to: view))
            image.unlockFocus()
            let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
            try png.write(to: root.appendingPathComponent(name + ".png"))
        }
        func select(_ row: Int) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        func mode(_ index: Int) {
            modeControl.selectedSegment = index
            modeChanged()
            view.layoutSubtreeIfNeeded()
        }
        window.appearance = NSAppearance(named: .aqua)
        try await snapshot("start")
        func buttons(_ root: NSView) -> [NSButton] {
            root.subviews.flatMap { node in (node as? NSButton).map { [$0] } ?? buttons(node) }
        }
        let footer = buttons(sidebarView).filter { ["打开目录","导入"].contains($0.title) }.map { $0.convert($0.bounds, to: sidebarView) }
        expect(footer.count == 2 && !footer[0].intersects(footer[1]) && footer.allSatisfy { sidebarView.bounds.contains($0) },
               "页脚按钮不重叠、不越界（按钮 \(footer)，侧栏 \(sidebarView.bounds)）")
        let iconSize = filesButton.frame.size
        let accent = filesButton.contentTintColor
        showRecent()
        try await snapshot("recent")
        print("Rail:",iconSize,filesButton.frame.size,recentButton.frame.size)
        expect(filesButton.frame.size == iconSize && recentButton.frame.size == iconSize && recentButton.contentTintColor == accent && filesButton.contentTintColor != accent,"导航切换尺寸和选中颜色")
        showFiles()
        expect(try await js("document.querySelector('pre code') && document.querySelector('blockquote') && document.querySelectorAll('ol li').length === 3 && document.querySelector('strong')"), "产品笔记 · 代码块、引用、有序列表、粗体")
        expect(recentIDs.count == 1, "历史只含打开过的文件")
        _ = try await preview.evaluateJavaScript("document.querySelector('a').click()")
        try await settle()
        expect(documentTitle.stringValue=="项目路线图.md", "产品笔记内的路线图链接")

        select(1)
        try await snapshot("roadmap")
        expect(try await js("Array.from(document.querySelectorAll('.task')).map(t=>t.textContent).join('')==='☑☑☑☐☐☐'"), "路线图 · 已完成与未完成")
        select(2)
        try await snapshot("meeting")
        expect(try await js("document.querySelectorAll('th').length===3 && document.querySelectorAll('tbody tr').length===3 && document.querySelector('tbody tr:last-child td:last-child').textContent==='12/25'"), "会议记录 · 表格三列三行")
        window.appearance = NSAppearance(named: .darkAqua)
        try await snapshot("dark")
        expect(try await js("matchMedia('(prefers-color-scheme: dark)').matches && getComputedStyle(document.body).backgroundColor==='rgb(30, 30, 32)'"),"深色预览")
        window.appearance = NSAppearance(named: .aqua)
        showRecent()
        expect(filteredFiles()[0].id == currentID && tableView.selectedRow == 0,"历史顺序和高亮一致")
        showFiles()
        toggleSidebar()
        try await snapshot("collapsed")
        expect(sidebarView.frame.width == 0 && contentSplit.bounds.width > 900,"收起侧栏并扩展内容")
        toggleSidebar()
        try await settle()
        expect(sidebarView.frame.width == 245,"展开侧栏")
        mode(0)
        try await snapshot("editor")
        expect(editorPane.bounds.width >= contentSplit.bounds.width - 2 && previewPane.isHidden,"编辑独占")
        mode(2)
        try await settle()
        expect(previewPane.bounds.width >= contentSplit.bounds.width - 2 && editorPane.isHidden,"预览独占")
        mode(1)
        try await settle()
        contentSplit.setPosition(280, ofDividerAt: 0)
        try await settle()
        expect(abs(editorPane.bounds.width - 280) < 2 && preview.bounds.width > 360,"调整分屏")
        let divider = contentSplit.convert(NSPoint(x: editorPane.frame.maxX + 3, y: 180), to: view.superview)
        expect(view.hitTest(divider) === contentSplit, "分屏线右侧 3 点可命中，未被网页截获")
        let docs = root.appendingPathComponent("临时 文档")
        let sub = docs.appendingPathComponent("子目录")
        let empty = root.appendingPathComponent("空目录")
        for folder in [sub,empty] { try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true) }
        let a = docs.appendingPathComponent("A.md")
        let b = sub.appendingPathComponent("B.markdown")
        let c = sub.appendingPathComponent("C.txt")
        for file in [a,b,c,docs.appendingPathComponent("skip.csv"),docs.appendingPathComponent(".hidden.md")] {
            try ("# " + file.lastPathComponent + "\n\n" + (file==b ? "查询关键字" : "中文")).write(to:file, atomically:true,encoding:.utf8)
        }
        // A cold Finder open can arrive between the two launch notifications.
        let delegate = AppDelegate()
        let opened = delegate.controller
        delegate.applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
        delegate.application(NSApp, open: [a])
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        expect(delegate.window.representedURL == a && opened.editor.string.hasPrefix("# A.md"), "Finder 冷启动打开含空格和中文路径的 Markdown")
        opened.editor.string = "未保存的修改"
        opened.textDidChange(Notification(name: NSText.didChangeNotification, object: opened.editor))
        delegate.application(NSApp, open: [a, b])
        expect(delegate.window.representedURL == b && opened.editor.string.contains("查询关键字"), "运行中多选打开 .md 和 .markdown")
        delegate.application(NSApp, open: [a])
        expect(opened.files.filter { $0.url == a }.count == 1 && opened.editor.string == "未保存的修改" && opened.files.contains { $0.url == a && $0.isDirty }, "重复打开不新建副本且保留修改")
        delegate.window.close()
        try await Task.sleep(nanoseconds: 200_000_000)
        expect(!delegate.window.isReleasedWhenClosed && !delegate.window.isVisible &&
               delegate.applicationShouldTerminate(NSApp) == .terminateNow, "关闭最后一个窗口后安全处理退出回调")
        func drop(_ urls: [URL], on target: NSView) -> Bool {
            let drag = FileDrag()
            drag.draggingDestinationWindow = window
            drag.draggingLocation = target.convert(NSPoint(x:50,y:50), to:nil)
            drag.numberOfValidItemsForDrop = urls.count
            defer { drag.draggingPasteboard.releaseGlobally() }
            guard drag.draggingPasteboard.writeObjects(urls as [NSURL]),
                  target.draggingEntered(drag) == .copy, target.draggingUpdated(drag) == .copy,
                  target.prepareForDragOperation(drag) else { return false }
            return target.performDragOperation(drag)
        }
        expect(editor.dropPane === editorPane && editor.registeredDraggedTypes.contains(.fileURL) && drop([a,c],on:editor) && documentTitle.stringValue=="C.txt" && files.count==5, "编辑区多文件拖入 · 系统剪贴板及模拟拖放回调")
        let previousVisit = currentID!
        expect(preview.dropPane === previewPane && preview.registeredDraggedTypes.contains(.fileURL) && drop([docs],on:preview),"预览区目录拖入 · 系统剪贴板及模拟拖放回调")
        expect(files.count==3 && currentID==files.first?.id,"递归打开目录、过滤隐藏和无关文件")
        expect(Set(recentIDs) == Set([previousVisit, currentID!]) && recentFiles().contains(where: { $0.url?.path == c.path }),"合并目录保留已浏览的文件，未浏览的文件不进历史")

        guard let rowA = files.firstIndex(where: { $0.url?.path == a.path }) else { print("FAIL missing A"); exit(1) }
        select(rowA)
        searchField.stringValue = "a.MD"
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        expect(filteredFiles().map { $0.url?.path } == [a.path],"文件名忽略大小写搜索")
        searchField.stringValue = "查询关键字"
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        expect(filteredFiles().map { $0.url?.path }==[b.path] && tableView.selectedRow == -1,"正文搜索和选中状态")
        searchField.stringValue = ""
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        select(rowA)
        editor.string = "# 编辑结果\n\n**实时预览**"
        textDidChange(Notification(name:NSText.didChangeNotification, object:editor))
        try await settle()
        expect(try await js("document.querySelector('strong')?.textContent==='实时预览'"),"实时预览")
        select((rowA + 1) % 3); select(rowA)
        expect(editor.string.contains("编辑结果") && documentSubtitle.stringValue.contains("未保存"),"切换文档后保留未保存状态")
        saveFile()
        expect(try String(contentsOf:a, encoding:.utf8) == "# 编辑结果\n\n**实时预览**","保存后从磁盘重新读取")
        openURLs([a,b])
        expect(files.count==3,"重复导入不重复创建")
        openURLs([empty])
        expect(statusLabel.stringValue.contains("没有"),"空目录提示")
        let previous = currentID
        openURLs([docs.appendingPathComponent("skip.csv")])
        expect(currentID == previous && statusLabel.stringValue.contains("无法读取"),"不支持的文件")
        openURLs([docs.appendingPathComponent("missing.md")])
        expect(currentID == previous && statusLabel.stringValue.contains("不存在"),"路径不存在")
        let invalid = docs.appendingPathComponent("invalid.md")
        try Data([0xFF,0x80]).write(to: invalid)
        openURLs([invalid])
        expect(currentID == previous && statusLabel.stringValue.contains("无法读取"),"非法 UTF-8")
        let fixture = docs.appendingPathComponent("示例.md")
        let vector = docs.appendingPathComponent("矢量 图.svg")
        try "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 320 90'><rect width='320' height='90' fill='teal'/></svg>".write(to:vector,atomically:true,encoding:.utf8)
        try """
        # 示例

        *斜体* ~~删除~~ **粗体** `行内代码` foo_bar_baz

        | 左侧 | 右侧 |
        | :--- | ---: |
        | a\\|b | 123 |

        ![矢量](矢量%20图.svg)

        ![缺图](missing.png)

        [B 文档](子目录/B.markdown)
        """.write(to:fixture,atomically:true,encoding:.utf8)
        openURLs([fixture])
        try await snapshot("fixture")
        expect(try await js("document.querySelector('em') && document.querySelector('strong') && document.querySelector('del') && document.querySelector('code') && document.body.innerText.includes('foo_bar_baz')"),"行内格式与标识符")
        expect(try await js("document.querySelectorAll('td').length===2 && document.querySelector('td').textContent==='a|b' && getComputedStyle(document.querySelector('td:last-child')).textAlign==='right'"),"表格转义竖线和列对齐")
        expect(try await js("document.images[0].naturalWidth>0 && !document.images[0].hidden && !document.querySelector('.image-loading')"),"带空格中文路径的 SVG 加载完成")
        expect(try await js("document.querySelector('.image-error')?.textContent.includes('缺图 读取失败')"),"图片缺失时可见提示")
        _ = try await preview.evaluateJavaScript("document.images[0].click()")
        try await settle()
        expect(try await js("document.querySelector('.image-zoom-overlay img')?.width>document.images[0].width"),"窄分屏放大 SVG")
        _ = try await preview.evaluateJavaScript("document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'}));void 0")
        expect(try await js("!document.querySelector('.image-zoom-overlay')"),"Esc 关闭")
        _ = try await preview.evaluateJavaScript("document.querySelector('a').click()")
        try await settle()
        expect(documentTitle.stringValue == "B.markdown" && editor.string.contains("查询关键字"),"相对路径跳转本地 Markdown")
        openURLs([fixture])
        openURLs([a])
        openURLs([fixture])
        try await settle()
        expect(try await js("document.images.length===1 && document.images[0].naturalWidth>0 && !document.images[0].hidden"),"连续切换文档后不显示旧图片")
        mode(2)
        createFile("  ")
        expect(documentTitle.stringValue=="示例.md" && statusLabel.stringValue.contains("无效"),"空白文件名拒绝创建")
        createFile("中文新建")
        expect(documentTitle.stringValue=="中文新建.md" && editor.string=="# 中文新建\n\n" && files[0].isDirty && displayMode == .split,"预览模式新建后可编辑，补全后缀，未保存")
        files[0].url = empty.appendingPathComponent("不存在/保存失败.md")
        saveFile()
        expect(files[0].isDirty && statusLabel.stringValue.contains("失败"),"写入失败后仍保留草稿")
        files[0].url = empty.appendingPathComponent("中文新建.md")
        saveFile()
        expect(try String(contentsOf:files[0].url!,encoding:.utf8)==editor.string && !files[0].isDirty,"失败后重新保存")
        if CommandLine.arguments.count > 1 {
            let doc = URL(fileURLWithPath: CommandLine.arguments[1])
            let start = Date()
            openURLs([doc])
            print("openURLs ms:", Int(Date().timeIntervalSince(start)*1000))
            try await settle()
            print("settled ms (includes 300ms wait):", Int(Date().timeIntervalSince(start)*1000))
            try await snapshot("architecture")
            print("Document:",try await preview.evaluateJavaScript("[innerWidth,document.documentElement.scrollWidth,document.images.length,document.querySelectorAll('table').length,Array.from(document.images,i=>i.naturalWidth)]") ?? "")
            expect(try await js("document.images.length===12 && [...document.images].every(i=>i.complete && i.naturalWidth>0 && i.offsetWidth>0) && !document.querySelector('.image-loading,.image-error')"),"架构文档 · 全部图片解码并占据可见宽度")
            expect(try await js("document.documentElement.scrollWidth<=innerWidth"),"窄分屏正文无横向溢出")
            expect(try await js("document.querySelectorAll('table').length===12 && [...document.querySelectorAll('table')].every(t=>t.rows.length>1 && [...t.rows].every(r=>r.cells.length===t.rows[0].cells.length))"),"架构文档 · 12 张表格行列完整")
            _ = try await preview.evaluateJavaScript("document.querySelector('table').scrollIntoView()")
            try await snapshot("table")
            mode(2)
            window.setContentSize(NSMakeSize(1500,850))
            try await snapshot("wide")
            for (kind,selector) in [("png","img[alt=系统分层架构]"),("svg","a[href$='architecture_v2.svg']")] {
                _ = try await preview.evaluateJavaScript("var source=document.querySelector(\"\(selector)\"); source.scrollIntoView(); var w=source.offsetWidth; source.click()")
                try await snapshot(kind)
                expect(try await js("document.querySelector('.image-zoom-overlay img')?.offsetWidth > w*1.4"),kind + " 宽窗口有效放大")
                expect(try await js("(()=>{const canvas=document.querySelector('.zoom-canvas'),img=canvas.querySelector('img');canvas.scrollTo(0,0);const left=img.getBoundingClientRect().left>=0;canvas.scrollTo(99999,99999);return left && img.getBoundingClientRect().right<=innerWidth+1 && img.getBoundingClientRect().bottom<=innerHeight+1})()"),kind+" 滚动至边界")
                expect(try await js("(()=>{const [minus,fit,plus]=document.querySelectorAll('.zoom-tools button'),img=document.querySelector('.zoom-canvas img');const w=img.width;plus.click();const bigger=img.width>w;minus.click();const smaller=img.width<=w+1;fit.click();return bigger&&smaller&&img.width<=innerWidth&&img.height<=innerHeight})()"),kind+" 加减和适应窗口")
                _ = try await preview.evaluateJavaScript(kind=="png" ? "document.querySelector('.image-zoom-overlay')?.click()" : "document.querySelector('.zoom-tools button:last-child').click()")
                expect(try await js("!document.querySelector('.image-zoom-overlay')"),kind + " 遮罩关闭")
            }
        }
        // Isolate the empty-workspace checks from previously imported folders.
        for doc in files { closeFile(doc.id) { _ in .discard } }
        let closeFolder = root.appendingPathComponent("关闭文档")
        try FileManager.default.createDirectory(at: closeFolder, withIntermediateDirectories:true)
        let one = closeFolder.appendingPathComponent("1.md")
        let two = closeFolder.appendingPathComponent("2.md")
        try "# 第一篇".write(to:one, atomically:true, encoding:.utf8)
        try "# 第二篇".write(to:two, atomically:true, encoding:.utf8)
        openURLs([closeFolder])
        openURLs([one])
        let firstID = currentID!
        openURLs([two])
        let secondID = currentID!
        editor.string = "# 不应保存的修改"
        textDidChange(Notification(name:NSText.didChangeNotification, object:editor))
        closeFile(secondID) { _ in .cancel }
        expect(currentID == secondID && files.count == 2 && editor.string.contains("不应保存"),"取消关闭保留草稿")
        closeFile(secondID) { _ in .discard }
        try await settle()
        expect(currentID == firstID && files.count == 1 && editor.string == "# 第一篇" && !window.isDocumentEdited,"关闭后返回上篇并清除已放弃的草稿")
        expect(try String(contentsOf:two,encoding:.utf8) == "# 第二篇","不保存不修改磁盘文件")
        try "# 磁盘新内容".write(to:two, atomically:true, encoding:.utf8)
        showRecent()
        select(filteredFiles().firstIndex(where: { $0.id == secondID })!)
        expect(editor.string == "# 磁盘新内容" && files.count == 2 && recentFiles().filter({ $0.url == two }).count == 1,"最近记录重新读取原文件并去重")
        showFiles()
        editor.setSelectedRange(NSRange(location:2,length:1))
        let inactive = files.first { $0.id == firstID }!
        closeDocument(DocumentCloseButton(target:self, file:inactive))
        expect(files.count == 1 && editor.selectedRange().location == 2 && editor.string == "# 磁盘新内容","关闭其他文档保留当前选区")
        editor.string = "# 保存后关闭"
        textDidChange(Notification(name:NSText.didChangeNotification,object:editor))
        closeFile(currentID!) { _ in .save }
        try await snapshot("empty")
        expect(try String(contentsOf:two,encoding:.utf8) == "# 保存后关闭","关闭并保存写入磁盘")
        expect(files.isEmpty && currentID == nil && !emptyPane.isHidden && contentSplit.isHidden && editor.string.isEmpty && window.representedURL == nil && closeButton.isHidden,"最后一篇关闭后显示空白工作区")
        expect(try await js("document.body.innerText.trim()===''"),"延迟预览不会恢复已关闭的内容")
        expect(drop([one],on:emptyPane) && emptyPane.isHidden && !contentSplit.isHidden && !closeButton.isHidden && editor.string == "# 第一篇","空白工作区可拖入重新打开")
        createFile("保存失败的草稿")
        files[0].url = closeFolder.appendingPathComponent("不存在的目录/保存失败.md")
        let draftID = currentID!
        closeFile(draftID) { _ in .save }
        expect(currentID == draftID && files[0].isDirty && statusLabel.stringValue.contains("失败"),"关闭时保存失败不会移除草稿")
        files[0].url = nil
        closeFile(draftID) { _ in .discard }
        expect(!recentIDs.contains(draftID) && !closedURLs.keys.contains(draftID),"放弃未命名草稿不会留下无效历史")
        toggleSidebar()
        closeButton.performClick(nil)
        expect(currentID == nil && !emptyPane.isHidden,"隐藏侧栏仍可通过标题关闭")
        print("Failures:", failures)
        if failures > 0 { exit(1) }
    }
}

// Exercise the destination methods with a real file pasteboard, without Finder.
private final class FileDrag: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow?
    let draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation = NSPoint.zero
    var draggedImageLocation = NSPoint.zero
    var draggedImage: NSImage?
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any?
    let draggingSequenceNumber = 1
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight = NSSpringLoadingHighlight.none
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey : Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
