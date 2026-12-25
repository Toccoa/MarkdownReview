
@main @MainActor struct PreviewCheck {
    static func main() async throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let delegate=AppDelegate()
        let window=WorkspaceWindow(contentRect:NSMakeRect(0,0,1320,826),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.titleVisibility = .hidden;window.titlebarAppearsTransparent = true;window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unified;window.toolbar=NSToolbar(identifier:"Ink")
        window.contentViewController=delegate.controller
        window.setContentSize(NSMakeSize(1320,826))
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps:true)
        window.makeFirstResponder(nil)
        try await delegate.controller.check(window)
        window.orderOut(nil)
    }
}
extension WorkspaceViewController {
    func check(_ window:NSWindow) async throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1])
        func snap(_ name:String) async throws {
            try await Task.sleep(nanoseconds:380_000_000)
            for _ in 0..<60 where preview.isLoading { try await Task.sleep(nanoseconds:100_000_000) }
            view.layoutSubtreeIfNeeded()
            let frame=window.contentView!.superview!
            let rep = frame.bitmapImageRepForCachingDisplay(in:frame.bounds)!
            frame.cacheDisplay(in:frame.bounds,to:rep)
            let web=previewPane.isHiddenOrHasHiddenAncestor ? nil : try await preview.takeSnapshot(configuration:nil)
            let image=NSImage(size:frame.bounds.size)
            image.lockFocus()
            rep.draw(in:frame.bounds)
            web?.draw(in:preview.convert(preview.bounds,to:frame))
            image.unlockFocus()
            let png=NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!
            try png.write(to:root.appendingPathComponent(name+".png"))
            print(name, editorPane.bounds.width,previewPane.bounds.width,documentTitle.frame.width,editor.frame.width)
        }
        window.appearance=NSAppearance(named:.aqua)
        try await snap("split")
        for button in [railToggleButton!,modeButtons[0],modeButtons[2]] {
            let p=button.convert(NSPoint(x:button.bounds.midX,y:button.bounds.midY), to:nil)
            print("hit",button.toolTip!,String(describing:window.contentView?.superview?.hitTest(p)))
        }
        window.appearance=NSAppearance(named:.darkAqua)
        try await snap("dark")
        window.appearance=NSAppearance(named:.aqua)
        toggleSidebar(); changeMode(modeButtons[2])
        try await snap("reading")
        window.appearance=NSAppearance(named:.darkAqua)
        try await snap("reading-dark")
        changeMode(modeButtons[0])
        try await snap("writing-dark")
        window.appearance=NSAppearance(named:.aqua)
        try await snap("writing")
        showFiles()
        changeMode(modeButtons[1])
        currentID=files.first(where:{$0.name.contains("会议记录")})!.id; loadCurrentFile()
        showRecent()
        window.setContentSize(NSMakeSize(980,650))
        try await snap("compact")
        window.appearance=NSAppearance(named:.darkAqua)
        try await snap("compact-dark")
        window.appearance=NSAppearance(named:.aqua)
        showFiles()
        window.setContentSize(NSMakeSize(980,622))
        try await snap("meeting")
        if CommandLine.arguments.count>2 {
            openURLs([URL(fileURLWithPath:CommandLine.arguments[2])])
            try await snap("technical")
            window.appearance=NSAppearance(named:.darkAqua)
            try await snap("technical-dark")
            window.appearance=NSAppearance(named:.aqua)
            window.setContentSize(NSMakeSize(1320,826))
            changeMode(modeButtons[2])
            try await Task.sleep(nanoseconds:200_000_000)
            print("images",try await preview.evaluateJavaScript("[...document.images].filter(i=>i.naturalWidth>0).length") ?? 0)
            _=try await preview.evaluateJavaScript("document.querySelector('a[href$=\"architecture_v2.svg\"]').scrollIntoView({block:'center'})")
            try await snap("diagram")
            window.appearance=NSAppearance(named:.darkAqua)
            try await snap("diagram-dark")
            let info=try await preview.evaluateJavaScript("[document.querySelectorAll('table').length,document.documentElement.scrollWidth<=innerWidth]")
            print("table & fit",info ?? "")
            _=try await preview.evaluateJavaScript("document.querySelector('a[href$=\"architecture_v2.svg\"]').click()")
            try await snap("zoom-dark")
            window.appearance=NSAppearance(named:.aqua)
            try await snap("zoom")
        }
        // Close the read-only fixtures first. Opening a directory now keeps existing files.
        for doc in files {
            guard !doc.isDirty else { exit(1) }
            closeFile(doc.id) { _ in .cancel }
        }
        // Use only temporary files for the save / discard / reopen checks.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await checkDiagrams(in: folder)
        let url = folder.appendingPathComponent("关闭测试.md")
        try "# 原文".write(to:url, atomically:true, encoding:.utf8)
        openURLs([folder])
        changeMode(modeButtons[1])
        let id = currentID!
        editor.string = "# 草稿"
        textDidChange(Notification(name:NSText.didChangeNotification, object:editor))
        closeFile(id) { _ in .cancel }
        guard editor.string == "# 草稿", currentID == id else { exit(1) }
        closeFile(id) { _ in .discard }
        try await snap("empty")
        guard currentID == nil, !emptyPane.isHidden, editor.string.isEmpty,
              try String(contentsOf:url, encoding:.utf8) == "# 原文",
              try await preview.evaluateJavaScript("document.body.innerText") as? String == "" else { exit(1) }
        showRecent()
        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection:false)
        guard editor.string == "# 原文", emptyPane.isHidden, files.count == 1 else { exit(1) }
        editor.string = "# 修改后保存"
        textDidChange(Notification(name:NSText.didChangeNotification, object:editor))
        closeFile(currentID!) { _ in .save }
        guard currentID == nil, try String(contentsOf:url, encoding:.utf8) == "# 修改后保存" else { exit(1) }
        print("PASS Ink close, cancel, discard, empty, recent, save")

        let projects = folder.appendingPathComponent("项目")
        let a = projects.appendingPathComponent("旅行/文档/README.md")
        let b = projects.appendingPathComponent("摄影/文档/README.md")
        defer { try? FileManager.default.removeItem(at: folder) }
        for (url, title) in [(a, "# 徒步路线"), (b, "# 摄影笔记")] {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(), withIntermediateDirectories:true)
            try title.write(to:url, atomically:true, encoding:.utf8)
        }
        openURLs([a.deletingLastPathComponent()])
        let first = currentID!
        openURLs([b.deletingLastPathComponent()])
        guard files.count == 2, files.contains(where: { $0.id == first }), editor.string == "# 摄影笔记"
        else { print("FAIL second folder replaced first"); exit(1) }
        let second = currentID!
        guard locations[first] == "旅行/文档", locations[second] == "摄影/文档",
              documentTitle.stringValue.contains("摄影/文档") else { exit(1) }
        try await snap("same-name")
        editor.string = "# 摄影修改"
        textDidChange(Notification(name:NSText.didChangeNotification, object:editor))
        openURLs([projects, a.deletingLastPathComponent(), a])
        guard files.count == 2, currentID == first, editor.string == "# 徒步路线",
              files.contains(where: { $0.id == second && $0.isDirty && $0.content == "# 摄影修改" }) else { exit(1) }
        editor.string = "# 旅行修改"
        textDidChange(Notification(name:NSText.didChangeNotification, object:editor))
        saveFile()
        guard try String(contentsOf:a, encoding:.utf8) == "# 旅行修改",
              try String(contentsOf:b, encoding:.utf8) == "# 摄影笔记" else { exit(1) }
        openURLs([b])
        guard currentID == second, editor.string == "# 摄影修改", files.count == 2 else { exit(1) }
        saveFile()
        guard try String(contentsOf:a, encoding:.utf8) == "# 旅行修改",
              try String(contentsOf:b, encoding:.utf8) == "# 摄影修改" else { exit(1) }
        closeFile(first) { _ in .cancel }
        showRecent()
        searchField.stringValue = "旅行"
        controlTextDidChange(Notification(name:NSControl.textDidChangeNotification))
        guard filteredFiles().map(\.id) == [first], locations[second] == "摄影/文档" else { exit(1) }
        tableView.selectRowIndexes(IndexSet(integer:0), byExtendingSelection:false)
        guard editor.string == "# 旅行修改", files.count == 2, documentTitle.stringValue.contains("旅行/文档"),
              files.contains(where: { $0.id == second && $0.content == "# 摄影修改" }) else { exit(1) }
        print("PASS Ink same names: merge, paths, unsaved edits, independent disk writes, filtered history, reopen")
        let finder = AppDelegate()
        finder.applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
        let originalToolbar = finder.window.toolbar
        let entering = Notification(name: NSWindow.willEnterFullScreenNotification, object: finder.window)
        finder.windowWillEnterFullScreen(entering)
        guard originalToolbar != nil, finder.window.toolbar == nil else { exit(1) }
        finder.windowDidFailToEnterFullScreen(finder.window)
        guard finder.window.toolbar === originalToolbar else { exit(1) }
        finder.windowWillEnterFullScreen(entering)
        finder.windowDidExitFullScreen(Notification(name: NSWindow.didExitFullScreenNotification, object: finder.window))
        guard finder.window.toolbar === originalToolbar else { exit(1) }
        print("PASS Ink detach blank toolbar and restore on exit or failed entry")
        finder.application(NSApp, open: [a])
        finder.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let opened = finder.controller
        guard finder.window.representedURL?.path == a.standardizedFileURL.path,
              opened.editor.string == "# 旅行修改" else { exit(1) }
        opened.editor.string = "# 未保存"
        opened.textDidChange(Notification(name:NSText.didChangeNotification, object:opened.editor))
        finder.application(NSApp, open: [b])
        guard finder.window.representedURL?.path == b.standardizedFileURL.path,
              opened.editor.string == "# 摄影修改" else { exit(1) }
        finder.application(NSApp, open: [a])
        guard opened.editor.string == "# 未保存", !finder.window.isReleasedWhenClosed else { exit(1) }
        finder.window.orderOut(nil)
        print("PASS Ink Finder cold and warm open, preserve unsaved edits")
    }

    private func checkDiagrams(in folder: URL) async throws {
        let url = folder.appendingPathComponent("流程图.md")
        let markdown = """
        # 工作流

        阅读说明

        ## 分支

        ```mermaid
        flowchart TD
          A[开始] --> B{有数据吗}
          B -->|是| C[校验] --> E[整理] --> F[合并] --> G[发送] --> H[完成]
          B -->|否| D[查询] --> B
        ```

        ## 错误示例

        ```mermaid
        flowchart TD
          A[
        ```

        ## 时序

        ~~~ Mermaid
        sequenceDiagram
          A->>B: 中文消息
        ~~~

        ```swift
        let text = "mermaid"
        ```
        """
        try markdown.write(to: url, atomically: true, encoding: .utf8)
        openURLs([url])
        changeMode(modeButtons[1])
        func waitFor(_ condition: String) async throws {
            for _ in 0..<100 {
                try await Task.sleep(nanoseconds: 100_000_000)
                if try await preview.evaluateJavaScript("Boolean(" + condition + ")") as? Bool == true { return }
            }
            print("FAIL Mermaid", condition)
            exit(1)
        }
        try await waitFor("""
        document.querySelectorAll('img.mermaid-diagram').length === 2 &&
        [...document.querySelectorAll('img.mermaid-diagram')].every(i => i.naturalWidth > 0) &&
        document.querySelector('.diagram-error + pre:not([hidden]) code')?.textContent.includes('A[') &&
        document.querySelector('pre code.language-swift')?.textContent.includes('let text') &&
        document.documentElement.scrollWidth <= innerWidth
        """)
        try await waitFor("""
        document.querySelectorAll('.flow-reader').length === 1 &&
        document.querySelector('.flow-steps:not([hidden])')?.innerText.includes('完成') &&
        document.querySelector('.flow-map[hidden]') && !document.querySelector('.flow-loop')
        """)
        _ = try await preview.evaluateJavaScript("document.querySelector('.flow-choices button:last-child').click()")
        try await waitFor("""
        document.querySelector('.flow-loop button')?.innerText.includes('第 2 步') &&
        document.querySelector('.flow-steps').innerText.includes('查询') &&
        !document.querySelector('.flow-steps').innerText.includes('完成')
        """)
        let window = view.window!
        let originalSize = view.bounds.size
        changeMode(modeButtons[2])
        window.setContentSize(NSMakeSize(1920, 1000))
        try await waitFor("""
        document.querySelector('.outline[open] button[aria-current]') &&
        document.querySelector('article p').offsetWidth > 900 &&
        document.querySelector('.flow-reader[data-mode=compare] .flow-loop') &&
        decodeURIComponent(document.querySelector('.mermaid-diagram').src).includes('opacity: 0.36') &&
        document.documentElement.scrollWidth <= innerWidth
        """)
        _ = try await preview.evaluateJavaScript("document.querySelectorAll('.outline button')[1].click()")
        try await waitFor("document.querySelector('.outline [aria-current]')?.innerText === '分支'")
        _ = try await preview.evaluateJavaScript("document.querySelector('.outline summary').click()")
        try await waitFor("!document.querySelector('.outline').open && !document.querySelector('.outline button').offsetWidth")
        window.setContentSize(originalSize)
        changeMode(modeButtons[1])
        try await waitFor("""
        !document.querySelector('.outline').offsetWidth &&
        document.querySelector('.flow-reader[data-mode=steps] .flow-loop') &&
        document.documentElement.scrollWidth <= innerWidth
        """)
        print("PASS Ink wide reading, outline navigation, compare and narrow route retention")
        _ = try await preview.evaluateJavaScript("document.querySelector('.flow-tabs button:last-child').click()")
        try await waitFor("document.querySelector('.flow-map:not([hidden]) .mermaid-diagram')?.width > 0")
        print("PASS Ink flowchart branches, loop return and original diagram")
        _ = try await preview.evaluateJavaScript("document.querySelector('.mermaid-diagram').click()")
        try await waitFor("document.querySelector('.zoom-canvas img')?.naturalWidth > 0")
        _ = try await preview.evaluateJavaScript("document.querySelector('.zoom-tools button:last-child').click()")
        editor.string = "```mermaid\nflowchart LR\n  A[修改后] --> B[已更新]\n```"
        textDidChange(Notification(name:NSText.didChangeNotification, object:editor))
        try await waitFor("""
        document.querySelectorAll('.mermaid-diagram').length === 1 &&
        decodeURIComponent(document.querySelector('.mermaid-diagram').src).includes('修改后')
        """)
        closeFile(currentID!) { _ in .discard }
        try FileManager.default.removeItem(at: url)
        print("PASS Ink Mermaid offline diagrams, invalid syntax, plain code, zoom and live edits")
    }
}
