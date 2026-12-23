<h1 align="center">
  <img src="docs/images/icon.png" width="96" height="96" alt=""><br>
  墨页
</h1>

<p align="center">
  <strong>macOS 原生 Markdown 阅读器与编辑器</strong><br>
  拖入文件夹，搜索全文，边写边看排版。
</p>

<p align="center">
  <a href="https://github.com/Toccoa/MarkdownReview/releases/download/v1.0.1/Moye-1.0.1-arm64.dmg"><img src="docs/images/download-arm64.svg" width="152" height="48" alt="下载 Apple 芯片版 DMG（arm64）"></a>
  &nbsp;
  <a href="https://github.com/Toccoa/MarkdownReview/releases/download/v1.0.1/Moye-1.0.1-x86_64.dmg"><img src="docs/images/download-x86_64.svg" width="152" height="48" alt="下载 Intel 版 DMG（x86_64）"></a>
</p>

<p align="center">
  macOS 13+ · <a href="https://github.com/Toccoa/MarkdownReview/releases/tag/v1.0.1">v1.0.1 预发行版</a> · 尚未公证
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/workspace-dark.webp">
  <img src="docs/images/workspace-light.webp" width="100%" alt="墨页分屏显示《湖畔日记》。左侧是文件列表，中间是 Markdown 原文，右侧是群山插图、路线表格和引用的实时预览。">
</picture>

<p align="center">
  <a href="#安装">安装</a> &nbsp;·&nbsp;
  <a href="#使用技巧">使用技巧</a> &nbsp;·&nbsp;
  <a href="#快捷键">快捷键</a> &nbsp;·&nbsp;
  <a href="#开发">开发</a> &nbsp;·&nbsp;
  <a href="https://github.com/Toccoa/MarkdownReview/issues">反馈问题</a>
</p>

## 安装

1. 在苹果菜单中打开「关于本机」。看到 **Apple M 系列** 芯片，下载 [Apple Silicon 版](https://github.com/Toccoa/MarkdownReview/releases/download/v1.0.1/Moye-1.0.1-arm64.dmg)。看到 **Intel** 处理器，下载 [Intel 版](https://github.com/Toccoa/MarkdownReview/releases/download/v1.0.1/Moye-1.0.1-x86_64.dmg)。
2. 打开下载的 DMG，将「墨页」拖到右侧的「应用程序」文件夹。
3. 在 Finder 中右键点按一份 Markdown 文档，选择「打开方式 → 墨页」。

> [!IMPORTANT]
> v1.0.1 使用临时签名，未使用 Developer ID 签名，也未通过 Apple 公证。首次打开时，macOS 可能会阻止启动。请先核对下载来源和文件校验值，再阅读 [Apple 关于安全打开 App 的说明](https://support.apple.com/zh-cn/102445)。

<details>
<summary><strong>如何核对安装包？</strong></summary>

如果安装包保存在默认的「下载」文件夹，在终端运行以下命令。只下载了一个架构的安装包也可以校验。

```bash
cd ~/Downloads
shasum -a 256 Moye-1.0.1-*.dmg
```

将输出与 [SHA256SUMS.txt](https://github.com/Toccoa/MarkdownReview/releases/download/v1.0.1/SHA256SUMS.txt) 中**文件名相同**的那一行比较。校验值不一致时，请勿安装。

</details>

<details>
<summary><strong>查看安装窗口</strong></summary>

<p align="center">
  <img src="docs/images/installer.webp" width="620" alt="墨页安装窗口。将左侧的墨页图标拖到右侧的 Applications 文件夹。">
</p>

</details>

<details>
<summary><strong>如何让 Markdown 文件双击后默认用墨页打开？</strong></summary>

在 Finder 中选中一个 `.md` 文件，按 <kbd>⌘ I</kbd> 打开「显示简介」。在「打开方式」中选中「墨页」，点按「全部更改…」。如需关联 `.markdown`，对该扩展名再操作一次。

墨页不会主动更改默认编辑器。`.txt` 可以在应用内打开，但不会注册 Finder 文件关联。

</details>

## 使用技巧

### 在一组笔记里找一句话

把文件夹拖到编辑区或预览区。墨页会递归读取其中的 UTF-8 文档（`.md`、`.markdown`、`.txt`）。在侧栏输入文件名或正文片段，即可筛选文件。想回到刚才读过的那篇，按 <kbd>⌘ 2</kbd> 查看打开历史，按 <kbd>⌘ B</kbd> 收起或展开侧栏。

### 边改边核对排版

在「编辑」「分屏」「预览」之间切换，拖动分隔线给表格或代码块留出空间。预览会随输入更新，支持标题、引用、任务清单、表格和围栏代码块，也会跟随系统切换深浅外观。

### 读一份带图的项目文档

保留原有的目录结构，墨页就能按相对路径加载图片。点击预览中的文档链接，可以直接打开另一篇 Markdown。点按 PNG 或 SVG 可放大，使用「＋」「−」或「适应」查看细节，按 <kbd>Esc</kbd> 或再次点按图片返回。

<details>
<summary><strong>在墨页里试试截图中的《湖畔日记》</strong></summary>

克隆仓库后，把下面的内容保存为仓库内的 `docs/湖畔日记.md`，再用墨页打开。文中的相对路径指向安装窗口也用到的[群峰插画](Packaging/Peaks.svg)。试着改一处里程，看看右侧的表格如何更新。

```markdown
# 在群山之间，等一场日落

绕过最后一道弯，湖面忽然亮了起来。一条小船正从两座山的影子之间穿过。

![山影与归舟](../Packaging/Peaks.svg)

## 沿湖步道

| 路段 | 距离 | 用时 |
| --- | ---: | ---: |
| 松林入口 → 旧码头 | 2.4 km | 40 分钟 |
| 旧码头 → 观景台 | 1.2 km | 25 分钟 |

> 等太阳落到山脊下面，再多留十分钟。

## 回来以后

- [x] 在地图上标出拍摄的位置
- [ ] 整理相机里的照片
- [ ] 把路线发给同行的朋友
```

</details>

## 快捷键

| 文件 | 快捷键 | 导航 | 快捷键 |
| --- | --- | --- | --- |
| 导入文件 | <kbd>⌘ O</kbd> | 文件列表 | <kbd>⌘ 1</kbd> |
| 打开目录 | <kbd>⇧ ⌘ O</kbd> | 打开历史 | <kbd>⌘ 2</kbd> |
| 新建文档 | <kbd>⌘ N</kbd> | 切换侧栏 | <kbd>⌘ B</kbd> |
| 保存文档 | <kbd>⌘ S</kbd> | 退出放大 | <kbd>Esc</kbd> |

在系统文件选择器中按 <kbd>⇧ ⌘ G</kbd> 可直接输入路径。新文档首次保存时需要选择位置。

**v1.0.1 打开新目录会替换当前工作区。** 切换目录或退出应用前，墨页会提示处理未保存的修改。如果只想补充几篇文档，使用「导入」即可。

<details>
<summary><strong>开发中的功能</strong>（尚未包含在 v1.0.1 中）</summary>

- **多目录工作区**。一次打开多个目录，合并文件列表并保留草稿。同名文件按完整路径区分，列表和标题显示足以区分它们的上级目录。
- **单独关闭文档**。按 <kbd>⌘ W</kbd> 或点标题旁的 × 关闭当前文档，也可悬停在其他文件上点 ×。有修改时可选择保存、不保存或取消。关闭不会删除原文件，已打开过的磁盘文件可从当前工作区的历史中重新读取。
- **保留空窗口**。关闭最后一篇文档后，仍可新建、打开或拖入文件。

</details>

## 开发

[![macOS 双架构构建状态](https://github.com/Toccoa/MarkdownReview/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/Toccoa/MarkdownReview/actions/workflows/release.yml)

墨页（MarkdownReview）使用 Swift 和 AppKit 构建。编辑器使用原生文本视图，本地渲染器将 Markdown 转成 HTML，由 WKWebView 显示预览。

在 macOS 13 或更高版本上准备好 Swift 6 工具链，运行以下命令，或用 Xcode 打开 [Package.swift](Package.swift) 并运行 `MarkdownReview`。

```bash
git clone https://github.com/Toccoa/MarkdownReview.git
cd MarkdownReview
swift build
swift run MarkdownReview
```

<details>
<summary><strong>运行回归测试</strong></summary>

在有图形会话的 Mac 上，从仓库根目录执行以下命令。

```bash
Tests/run.sh
```

脚本使用临时文件检查打开、编辑、保存和异常处理，加载真实的 AppKit 视图和 WKWebView，输出逐项结果及快照路径。断言失败时返回非零退出码。拖入测试覆盖文件剪贴板和接收回调，发布前还需从 Finder 实际拖入文件，并手动验证文件选择器、保存面板和分隔线。

可选的 `Tests/run.sh "/绝对路径/架构示例.md"` 需要自备与[测试断言](Tests/WorkspaceChecks.swift)匹配的文档。文档需包含 12 张图片、12 张表格、替代文字为「系统分层架构」的 PNG 和指向 `architecture_v2.svg` 的链接。脚本只读取原文，请保留图片相对位置。快照包含文档内容，请勿上传私有资料。

</details>

<details>
<summary><strong>试用 Ink 单侧栏界面</strong></summary>

[Ink](Design/Ink/README.md) 是独立构建的界面预览，提供单侧栏、行号和一体式工具栏。发布的 DMG 仅包含主程序。

```bash
Design/Ink/build.sh
open build/Ink/墨页.app
```

</details>

<details>
<summary><strong>在本机生成 DMG</strong></summary>

除 Swift 6 外，还需要 Xcode 命令行工具和 Python 3.10 或更高版本。首次运行时，[打包脚本](scripts/release.sh) 会在项目的 `.venv` 中联网安装 [DMG 工具](Packaging/requirements.txt)。

```bash
./scripts/release.sh
```

默认使用本机架构和 [Info.plist](Packaging/Info.plist) 中的版本号。也可以指定架构和版本，例如 `MOYE_ARCH=arm64 ./scripts/release.sh 1.0.2`。Intel 目标使用 `MOYE_ARCH=x86_64`。

脚本编译 Release 版本，用 [Icon.swift](Design/Ink/Icon.swift) 生成多尺寸图标，使用 [Peaks.svg](Packaging/Peaks.svg) 生成标准与 Retina 安装背景。通过架构、签名和镜像校验后，安装包写入 `dist/Moye-版本-架构.dmg`。再次打包会替换同版本、同架构的文件。

</details>

<details>
<summary><strong>GitHub Actions 构建与发布</strong></summary>

[构建工作流](.github/workflows/release.yml) 分别测试、构建和校验两个架构。任一任务失败都会阻止发布。

| 触发方式 | 版本来源 | 结果 |
| --- | --- | --- |
| 推送到 `main` | `Packaging/Info.plist` | 构建产物 |
| [手动运行](https://github.com/Toccoa/MarkdownReview/actions/workflows/release.yml) | 输入版本号，留空则读取配置 | 构建产物 |
| 推送 `vX.Y.Z` 标签 | 去掉标签开头的 `v` | 创建 [GitHub 预发行版](https://github.com/Toccoa/MarkdownReview/releases) 并生成更新说明 |

在成功运行的 **Artifacts** 中下载 `Moye-macOS`，保留期为 14 天。解压后，在同时包含两份 DMG 和 `SHA256SUMS.txt` 的目录运行 `shasum -a 256 -c SHA256SUMS.txt`。

默认在 macOS 26 的 Apple 芯片和 macOS 15 的 Intel 芯片上原生构建。若 Apple 芯片运行器长期不可用，可在 **Settings → Secrets and variables → Actions → Variables** 将 `MOYE_ARM_RUNNER` 设为 `macos-15-intel`，再触发工作流。此时 arm64 包由交叉编译生成，界面测试只在 Intel 上运行。删除该变量即可恢复。

确认目标提交构建通过、版本号未占用后，在该提交上创建并推送标签。以下以 `v1.0.2` 为例。

```bash
git tag v1.0.2
git push origin v1.0.2
```

只有标签发布任务有仓库内容写权限。工作流不会覆盖已发布版本。发布后请同步更新本页的版本号、下载链接和校验示例。

</details>

## 参与贡献

遇到问题时，请在 [Issues](https://github.com/Toccoa/MarkdownReview/issues) 中附上墨页版本、macOS 版本、芯片型号和复现步骤。排版问题最好附一小段可复现的 Markdown，提交前请移除私人内容与路径。

欢迎提交 [Pull Request](https://github.com/Toccoa/MarkdownReview/pulls)。修改文档读写或渲染逻辑时，请补充相应的回归用例。界面改动建议附上浅色和深色截图。

墨页采用 [MIT 许可证](LICENSE)。
