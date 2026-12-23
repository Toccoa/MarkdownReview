# 墨页 · macOS 界面提案

自 v1.0.2 起，发布的 DMG 使用这套 AppKit 界面。此目录的构建脚本生成带独立应用标识的开发版。应用内的打开、编辑、保存连接真实本地文件，试用时可选内置示例。插图来自 Resources/kawaguchi.svg。另存湖畔手记后，若希望在其他应用中显示插图，也需要将该 SVG 放在文档旁边。

## 布局取舍

- 合并常驻图标栏和文件列表，宽度从 303 点缩至 228 点。文件与最近共用同一个搜索区域，文件名保留首尾，悬停显示路径。打开多个目录时合并文件，同名文件下方显示能区分它们的上级路径，搜索框也可以搜索这段路径。侧栏收起后，展开按钮出现在窗口左上方。
- 54 点标题栏容纳文档名、编辑模式与保存操作。保留 macOS 窗口按钮和菜单，模式使用图标和中文文字配对。打开目录和导入文件保留独立入口，也可从文件菜单调用。
- 双击工具栏空白处切换全屏。点标题旁的 × 或按 ⌘W 关闭当前文档，悬停侧栏文件行可单独关闭该文档。有未保存的修改时会先询问，关闭最后一篇后窗口仍然保留。
- 分屏默认按 46% 与 54% 分配宽度，源码使用 14 点等宽字体，行距增加 6 点。预览使用浅分隔线和低饱和引用线，独立阅读时最大正文宽度约 740 点。
- 应用跟随系统外观。对照页的深浅切换只影响设计快照。演示文档和架构文档均由原生视图与 WKWebView 生成快照。

参考 [Apple macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos)、[侧栏](https://developer.apple.com/design/human-interface-guidelines/sidebars) 和 [工具栏](https://developer.apple.com/design/human-interface-guidelines/toolbars)。尺寸、色彩和布局比例为本方案选择。

## 构建

在项目根目录执行 `Design/Ink/build.sh`。独立应用在 `build/Ink/墨页.app`。查看对照页可打开 `build/Ink/index.html`。其中长文、架构图和放大场景包含本地文档的内容，未打入应用。

如需更新界面快照，在图形会话中执行以下命令，第二个路径参数指向含有 architecture_v2.svg 的原始架构文档。快照程序与应用共用视图代码。

```sh
mkdir -p build/Ink/Test build/Ink/Screens
cp Design/Ink/Resources/* build/Ink/Test/
sed '/^@main/,$d' Design/Ink/Preview.swift > build/Ink/Test/Checks.swift
cat Design/Ink/Screenshots.swift >> build/Ink/Test/Checks.swift
swiftc -parse-as-library -framework WebKit Sources/MarkdownReviewApp/DocumentClosing.swift Sources/MarkdownReviewApp/DocumentPaths.swift build/Ink/Test/Checks.swift -o build/Ink/Test/Check
build/Ink/Test/Check "$PWD/build/Ink/Screens" "/架构文档的绝对路径.md"
cp build/QA/meeting.png build/Ink/Screens/old.png
cp Design/Ink/index.html build/Ink/index.html
```
