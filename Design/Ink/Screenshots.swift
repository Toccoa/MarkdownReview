
@main @MainActor struct PreviewCheck {
    static func main() async throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let delegate=AppDelegate()
        let window=NSWindow(contentRect:NSMakeRect(0,0,1320,826),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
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
            let web=previewPane.isHidden ? nil : try await preview.takeSnapshot(configuration:nil)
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
    }
}
