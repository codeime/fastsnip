<div align="center">

<img src="../pics/macos/icon.png" width="96" alt="Fastsnip 图标">

# Fastsnip for macOS

**Fastsnip（原名 sniplite for Mac）：截图、标注、贴图、识别文字，约 2 MB**

[English](README.md) • [简体中文](README.zh-CN.md)

<img src="../pics/macos/zh/edit.png" alt="框选一块区域，直接在上面画圈、箭头、文字和序号" width="66%">
<br>
<img src="../pics/macos/zh/select.png" alt="自动识别鼠标下的窗口，放大镜能看清像素和颜色" width="32.5%"> <img src="../pics/macos/zh/pin.png" alt="把截图或文字贴在所有窗口之上" width="32.5%">
<br>
<img src="../pics/macos/zh/ocr.png" alt="识别选区里的文字，表格保持分列" width="66%">

</div>

sniplite 在 macOS 上的原生移植，用 Swift 和 AppKit 编写，功能和快捷键与 Windows 版一致。只用系统自带的能力：截图用 ScreenCaptureKit（和屏幕上一样带窗口阴影和边框；macOS 15.2 以前用系统窗口列表截屏），识别窗口和窗口内元素用辅助功能接口，识别文字用 Vision。应用约 2 MB（含图标），原生支持 Apple 芯片和 Intel，需要 macOS 14 Sonoma 或更高版本。

Windows 版（`../src`）没有任何改动；这个文件夹是一个独立的程序。

## 特色

- **截图**：按 F1，自动框出鼠标下的窗口或窗口里的元素（按钮、输入框、列表、面板），滚轮可以逐级扩大到外层、整个窗口、整个屏幕。也可以拖拽框选任意区域，放大镜显示像素和颜色。
- **标注**：矩形、椭圆、直线、箭头、画笔、记号笔、文字、序号，8 种颜色，可用透明度滑块（或 ⌥+滚轮）调透明度；用大小滑块或滚轮（触摸板双指上下滑动）调粗细。每个工具各自记住自己的大小和透明度。可撤销、重做。
- **打码**：框选（默认）或画笔，用马赛克或纯色遮挡（选马赛克色块，或任意颜色）；马赛克方块大小自动决定，保证下面的文字认不出来。
- **画完还能改**：点一下画好的内容就能选中（选着工具时只选同一种工具画的，其他的照常在上面画）：在虚线框内任意位置拖动可以移动，线段和箭头拖两端，其他的拖四个角缩放，方向键可以微调位置，滚轮调粗细或大小，点颜色换颜色，Delete 删除，双击文字重新编辑。输入文字时，拖输入框的边可以移动，拖四个角可以缩放。鼠标移开时控制点和虚线框会变淡，但仍保持选中，工具栏、Delete、方向键照样作用于它。都能用 ⌘Z 撤销。
- **顺滑**：高亮框从一个窗口或元素移到另一个时有过渡动画。
- **复制、保存、贴图**：Enter 复制，⌘S 保存（PNG 或 JPEG），⌘T 把截图贴在所有窗口之上。贴图可以拖动、滚轮缩放、⌥+滚轮调透明度，可以复制、保存、识别文字，还能再次编辑（右键"编辑"或 ⌘E：在贴图上打开截图工具，点复制按钮（或按 Enter）写回贴图）。
- **长截图**：框选区域后点长截图按钮（或 ⌘L），也可以从菜单栏或自己设的快捷键（设置 › 快捷键，默认没有）开始再框选区域，然后用滚轮或触摸板上下滚动区域下的页面，图片随滚动变长。固定不动的顶栏、底栏（吸顶标题栏、工具栏、悬浮按钮）只出现一次。区域旁的缩略图显示已拼好的部分，并标出当前屏幕的位置；页面滚得太快时边框变橙色、工具栏给出提示，往回滚一点即可。按回车或复制按钮完成，工具栏上还能保存、贴图、识别文字。按 Esc 放弃长图前会先确认一次。边滚边拼，每帧约 1 毫秒，内存按需占用，最长 32000 像素。工具栏上的按钮可以在设置的截图页里隐藏。
- **文字识别**（可选，默认关闭）：识别截图里的文字，表格保持分列（制表符分隔，或 Markdown）。用苹果的 Vision 在本机运行，并放在一个用完即退的辅助进程里，模型不会一直占着内存。
- **轻量**：空闲时内存约 15–25 MB。
- **外观**：浅色、深色或跟随系统；工具栏的透明度可以调节，带预览。复制、保存、文字识别等提示统一显示在你选的位置，每一种都可以单独关闭（设置 › 提示）。
- **多语言**：English、简体中文、繁體中文，默认跟随系统，也可以在设置里选。

本仓库只维护 macOS 版。Windows 版请到原仓库下载：[MrTangLuyao/sniplite](https://github.com/MrTangLuyao/sniplite/releases/latest)。

## 安装

从 [Releases](https://github.com/codeime/fastsnip/releases/latest) 下载 `Fastsnip_<版本>_mac.dmg`，打开后把 `Fastsnip.app` 拖到"应用程序"（也可以下载 `.zip`，解压后移过去）。也可以自己编译（见下文），然后把 `build/Fastsnip.app` 复制到"应用程序"文件夹并打开。菜单栏会出现图标（四个角框加一道闪电），程序坞里没有图标。

Fastsnip 没有用 Apple 开发者证书签名，也没有公证，所以从网上下载的版本会被 macOS 拦下（提示"无法打开"或"已损坏"）。复制到"应用程序"文件夹后，运行一次下面的命令去掉隔离标记：

```bash
xattr -dr com.apple.quarantine "/Applications/Fastsnip.app"
```

### 权限

第一次启动会显示**权限**页，列出 Fastsnip 需要的权限：

| 权限 | 用途 |
| --- | --- |
| **屏幕录制** | 截取屏幕画面 |
| **辅助功能**（macOS 27.0–27.2 上叫"设备控制和数据访问"，27.3 起叫"系统和应用保护覆盖"） | F1–F12 快捷键，以及识别窗口里的元素 |

逐项点**去开启…**：系统设置会打开到对应页面，旁边出现一个带 Fastsnip 的小面板，把 Fastsnip 拖进列表并打开开关即可。macOS 27.3 起辅助功能列表不再接受拖入：点**去开启…**后会先弹出系统授权提示，Fastsnip 会出现在列表里，找到它（或点 + 添加）、打开开关并确认系统提示即可。之后系统设置会自动关闭，权限页回到前台，接着授权下一项。全部授权完之前权限页不能关闭；授权屏幕录制后 Fastsnip 会自动重启一次，这是 macOS 的要求。菜单栏的"权限…"和设置里也能打开这一页。

系统自带的辅助功能授权提示（`AXIsProcessTrustedWithOptions` 加 `kAXTrustedCheckOptionPrompt`）只在一种情况下弹出：用户在 macOS 27.3 及以上点了辅助功能的**去开启…**。启动、安装或更新后、菜单栏、检查到权限被撤销时都不会主动弹。清理旧授权项（`tccutil reset`）也只在点这个按钮时做，启动时不做。

## 快捷键

和 Windows 版一样，Ctrl 换成 ⌘。都可以在设置里修改。

<p align="center"><img src="../pics/macos/zh/settings.png" alt="设置：快捷键、通用和截图页面" width="66%"></p>

| 按键 | 作用 |
| --- | --- |
| **F1** | 截图 |
| **⇧F1** | 快速截图：把鼠标所在的屏幕直接存成文件（文件夹在设置里选，默认桌面）；点提示可在访达中显示 |
| **F3** | 把复制的图片或文字贴到屏幕上 |
| **⇧F3** | 隐藏 / 显示所有贴图 |
| **F4** | 截图并识别文字（开启文字识别时） |
| **⇧F4** | 截图并复制文字（开启文字识别时） |
| **Enter** / 双击 | 复制截图 |
| **⌘S** | 保存截图 |
| **⌘T** / 鼠标中键 | 贴图 |
| **⌘L** | 对选区长截图（然后滚动页面，回车完成，Esc 取消） |
| **⌘O** / **⇧⌘C** | 识别 / 复制选区里的文字 |
| **⌘Z** / **⇧⌘Z** | 撤销 / 重做 |
| **Esc** | 逐级后退：结束输入、取消选中、放下工具；最后取消截图 |
| **Delete** | 删除选中的内容 |
| **右键** | 和 Esc 一样逐级后退；然后回到选择区域（编辑贴图时直接退出）；再按一次取消 |
| **方向键**、**W A S D** | 移动光标、选中的标注或截图区域 1 像素；按住 Shift 移动 10 像素 |
| **C**（选择区域时） | 复制光标下的颜色 |
| **滚轮** / 双指滑动 | 选择区域时：更大或更小的元素；选了工具时：调大小；贴图上：缩放 |
| **⌥+滚轮** | 选了工具时：调透明度；贴图上：调贴图透明度 |
| **双击** / **Esc** | 关闭贴图 |
| **⌘E**（在贴图上） | 用截图工具编辑贴图 |

F1–F12 快捷键依赖辅助功能权限：Fastsnip 会接管绑定为快捷键的那几个键，所以在 Mac 键盘上按 F1 是截图，而不是调亮度。

## 编译

只需要 Xcode 命令行工具（`xcode-select --install`），不需要安装 Xcode。

```bash
cd macos
./build.sh          # 生成 build/Fastsnip.app（Apple 芯片 + Intel）
./build.sh --zip    # 同时生成 build/Fastsnip_<版本>_mac.zip
dmg/make-dmg.sh build/Fastsnip.app build/Fastsnip.dmg   # 生成 DMG（由访达排好窗口）
./test.sh           # 单元测试（Swift Testing）
```

**图标。** `Resources/AppIcon.icns` 由 `./make-icon.sh` 从 `Resources/AppIcon.png` 生成（需要装有 Pillow 的 Python）：大尺寸各只存一份压缩过的 PNG，16 和 32 px 的 1x 图用 ARGB（某些系统会把这里的 PNG 画成花屏），体积约为 `iconutil` 生成的一半。修改图标后重新运行一次即可。

**签名。** 默认是临时签名，macOS 会把每次编译的结果当成一个新应用：每次重新编译后都要重新授权（Fastsnip 会自动清掉失效的旧授权项，列表里不会出现"看着开着、其实不生效"的条目）。想在重新编译后保留权限，需要用固定的身份签名：

- 运行一次 `./make-cert.sh`，在登录钥匙串里创建本地签名证书"sniplite Local Signing"，之后 `build.sh` 会自动使用。这个证书只能在这台 Mac 上签名，可以随时在"钥匙串访问"里删除。
- 或者用你自己的 Apple 证书：`SIGN_ID="Developer ID Application: …" ./build.sh`（要分发给别人且不弹警告，还需要公证）。

诊断日志写在 `~/Library/Logs/Fastsnip.log`（快捷键、权限、识别耗时）。

## 还没有做的

Windows 版的命令行；跨显示器选区（目前每块屏幕单独截取）。

## 代码

| 文件 | 内容 |
| --- | --- |
| `App.swift`、`main.swift` | 菜单栏图标和菜单、启动 |
| `HotKeys.swift` | 全局快捷键（Carbon `RegisterEventHotKey`） |
| `TopRowKeys.swift` | Mac 键盘上的 F1–F12 快捷键（事件监听） |
| `Capture.swift` | 截取所有显示器（ScreenCaptureKit，macOS 15.2 以前用窗口列表截屏）和可吸附的窗口 |
| `Elements.swift` | 鼠标下的窗口元素（辅助功能接口） |
| `Overlay.swift` | 截图界面：选择、编辑、放大镜、生成结果 |
| `Annotation.swift`、`Toolbar.swift` | 标注工具和工具栏 |
| `Pin.swift` | 贴图 |
| `ScrollCapture.swift`、`Stitcher.swift` | 长截图：区域的画面流、工具栏和缩略图；把各帧拼成一张 |
| `OCR.swift` | 文字识别（Vision，辅助进程）和文字面板 |
| `Permissions.swift` | 权限页和系统设置旁的引导卡片（拖拽授权；macOS 27.3 起辅助功能改为打开开关） |
| `Settings.swift` | 设置和快捷键录制 |
| `Updater.swift` | 在 GitHub 上检查新版本并安装 |
| `L10n.swift`、`Notice.swift`、`Util.swift` | 文案；提示；剪贴板、保存、日志 |

## 致谢

拖拽授权面板参考了 jaywcjlove 的 [PermissionFlow](https://github.com/jaywcjlove/PermissionFlow)（MIT）的做法，用 AppKit 重写，这样不装 Xcode 也能编译。

## 许可证

[MIT](../LICENSE)
