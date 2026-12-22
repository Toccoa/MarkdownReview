# 墨页（MarkdownReview）

这是一个 macOS 原生 AppKit Markdown 查看编辑工具。左侧窄栏可以在文件和打开历史之间切换，文件列表支持搜索、导入和新建，也可以收起隐藏。Markdown 文件或目录可以直接拖入编辑区和预览区，目录会递归加载其中的 Markdown、Markdown 扩展名和文本文件。右侧支持编辑、分屏、预览三种模式，分屏中间的分隔线可以拖动。预览区使用 `WKWebView` 加本地 Markdown 转 HTML 渲染器，表格使用 HTML `<table>` 呈现。

## 构建

需要 macOS 13 或更高版本以及 Swift 6 工具链。

```bash
swift build
swift run MarkdownReview
```

也可以在 Xcode 中打开 `Package.swift`，运行 `MarkdownReview` target。

## 一键生成安装包

在 Mac 上安装 Swift 6 工具链、Xcode 命令行工具及 Python 3.10 或更高版本后，在项目根目录执行

```bash
./scripts/release.sh 1.0.1
```

不传版本时读取 `Packaging/Info.plist`。首次运行会在项目的 `.venv` 里安装 `Packaging/requirements.txt` 指定的 DMG 工具，需要网络。脚本构建主程序的 Release 版本，用 `Design/Ink/Icon.swift` 生成多分辨率图标，用 `Packaging/Peaks.svg` 群峰插画生成标准和 Retina 安装背景，校验应用签名及镜像后输出 `dist/Moye-版本-架构.dmg`。同版本同架构再次打包会替换原 DMG。默认使用本机架构，也可以设置 `MOYE_ARCH=arm64` 或 `MOYE_ARCH=x86_64` 交叉编译。

当前安装包使用本地临时签名，未做 Apple 公证，适合内部测试。打开 DMG 后将「墨页」拖入「应用程序」。安装包只包含主程序，`Design/Ink` 里的独立预览程序不参与构建。

## GitHub Actions 构建与发布

[查看构建记录或手动运行](https://github.com/Toccoa/MarkdownReview/actions/workflows/release.yml)。两个 macOS 构建任务分别运行回归测试、编译和校验 Apple 芯片与 Intel 版本。任一任务失败都会阻止发布。

默认在 macOS 26 的 Apple 芯片和 macOS 15 的 Intel 芯片上分别原生测试和打包。打包时还会检查镜像内可执行文件的架构。如果 Apple 芯片构建机长时间不可用，可在仓库的 **Settings → Secrets and variables → Actions → Variables** 将 `MOYE_ARM_RUNNER` 设为 `macos-15-intel`，再重新触发工作流。此时 arm64 包使用交叉编译，界面测试只在 Intel 上运行。删除该变量即可恢复原生测试。

| 触发方式 | 版本号 | 结果 |
| --- | --- | --- |
| 推送到 `main` | `Packaging/Info.plist` 中的版本 | 仅生成构建产物 |
| 点击 **Run workflow** | 可输入 `1.0.2`，留空使用配置中的版本 | 仅生成构建产物 |
| 推送 `v主版本.次版本.修订号` 格式的标签 | 从标签移除开头的 `v` | 自动创建 [GitHub 预发行版](https://github.com/Toccoa/MarkdownReview/releases) 并生成更新说明 |

在成功运行的 **Artifacts** 中下载 `Moye-macOS`，解压后有两份 DMG 和 `SHA256SUMS.txt`，保留期 14 天。在解压目录运行 `shasum -a 256 -c SHA256SUMS.txt` 可核对文件。Apple 芯片使用 `arm64`，Intel 芯片使用 `x86_64`。

确认目标提交的构建通过后，在该提交上创建并推送新标签即可公开发布。以下命令以 `v1.0.2` 为例，执行前请换成尚未发布的版本号。

```bash
git tag v1.0.2
git push origin v1.0.2
```

仅标签发布任务有仓库内容写权限。当前使用临时签名，未配置 Apple Developer ID 或公证。已发布版本不会被工作流覆盖。

## 用 Finder 打开 Markdown

安装后，在 Finder 里右键点按 `.md` 或 `.markdown` 文件，选择「打开方式」中的「墨页」。如已有其他默认编辑器，可选中文件按 ⌘I，在「打开方式」选择「墨页」，点「全部更改…」，然后双击文件验证。根据需要分别设置两种扩展名。应用不会主动修改系统默认编辑器，也不会注册为 `.txt` 的处理程序。

## 操作

- ⌘1 和 ⌘2 分别打开文件列表和当前工作区的打开历史。⌘B 隐藏或展开列表，收起后也可点击左侧栏的侧栏图标。
- ⌘O 导入文件，⇧⌘O 打开目录。在系统选择器中按 ⇧⌘G 可直接输入路径。切换目录会替换当前工作区。
- ⌘N 新建，⌘S 保存。首次保存需要选择文件位置。退出或切换目录时会提示处理尚未保存的修改。
- 分屏模式可以拖动中线。预览中点击图片进入放大视图，用加减按钮、适应按钮或滚动查看细节，按 Esc 或点击图片退出。

## 回归测试

在有图形会话的 macOS 上执行 `Tests/run.sh`。脚本使用临时文件检查打开、编辑、保存和异常处理，加载真实 AppKit 视图和 WKWebView，输出逐项结果和界面快照的临时路径。任何断言失败都会返回非零退出码。

可选的 `Tests/run.sh "/绝对路径/架构示例.md"` 需要自行提供与测试断言匹配的文档，包含 12 张图片、12 张表格、替代文字为「系统分层架构」的 PNG 和指向 `architecture_v2.svg` 的链接。原文仅供读取，请保留原文和图片的相对位置。快照会包含文档内容，请保存在本机。

拖入测试使用原生文件剪贴板和接收回调。发布前还需从 Finder 实拖，检查系统文件选择器、保存面板和分隔线拖动。
