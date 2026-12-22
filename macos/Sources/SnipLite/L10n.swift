import Foundation

/// The texts of the app. English and Simplified / Traditional Chinese; the language follows
/// the system unless one is picked in Settings.
enum L {
    enum Lang: String, CaseIterable { case system, en, zhHans = "zh-Hans", zhHant = "zh-Hant" }

    static var current: Lang {
        let pick = Lang(rawValue: Prefs.shared.language) ?? .system
        if pick != .system { return pick }
        let pref = Locale.preferredLanguages.first ?? "en"
        if pref.hasPrefix("zh-Hant") || pref.hasPrefix("zh-TW") || pref.hasPrefix("zh-HK") { return .zhHant }
        if pref.hasPrefix("zh") { return .zhHans }
        return .en
    }

    static func t(_ key: String) -> String {
        let table: [String: String]
        switch current {
        case .zhHans: table = zhHans
        case .zhHant: table = zhHant
        default: return en[key] ?? key
        }
        return table[key] ?? en[key] ?? key
    }

    static let en: [String: String] = [
        "longCapture": "Scrolling capture", "longButton": "Scrolling capture button on the toolbar", "longNoDrawings": "Scrolling capture keeps no drawings: undo them first", "longNoPin": "Not when editing a pin", "longUnsaved": "The scrolling capture is not saved. Throw it away?", "longSaveAgain": "Save…", "longThrowAway": "Throw Away", "longDiscard": "Press Esc or ✕ again to discard it", "long": "Scrolling capture (⌘L)", "longHint": "Scroll to stitch · Return: done · Esc: cancel", "longLost": "Too fast: scroll back a little", "longFull": "As long as it can get: press Return", "longOcr": "Read text", "longOcrCopy": "Copy text", "longPin": "Pin to screen", "longSave": "Save",
        "line.solid": "Solid line", "line.dashed": "Dashed line", "line.dotted": "Dotted line", "line.dashDot": "Dash-dot line", "lineStyle": "Line style", "cornerRadius": "Corner radius", "cornerRadiusTip": "Corner radius: %@ (⇧ + wheel)", "moreColors": "More colors…", "coverMosaic": "Cover with mosaic", "coverColor": "Cover with a color",
        "quickTab": "Quick capture",
        "quickEnable": "Turn on quick capture",
        "noticePosition": "Notice position", "posTopRight": "Top right", "posBottomRight": "Bottom right", "posTopCenter": "Top center", "posCenter": "Center",
        "noticeWhen": "Show a notice for", "noticeImage": "Copying an image", "noticeText": "Copying text", "noticeColor": "Copying a color", "noticeOcrDetail": "While reading, and when there is no text or it failed. Off, those two only beep.", "quickNoticeDetail": "The menu bar icon flashes either way; this adds a banner with the file, a click shows it.",
        "quickCapture": "Quick capture to a file", "quickSaved": "Screenshot saved", "showInFinder": "Click to show it in Finder", "quickFolder": "Save to", "quickDetail": "%@: the screen under the mouse, straight to a file.", "quickDetail0": "The screen under the mouse, straight to a file.", "chooseFolder": "Choose", "theme": "Theme", "glassReduced": "Off: macOS reduces transparency.", "toolbarGlass": "Toolbar transparency", "secLook": "Appearance", "themeSystem": "Same as macOS", "themeLight": "Light", "themeDark": "Dark",
        "capture": "Capture", "pinClipboard": "Pin from clipboard", "togglePins": "Hide / show pins",
        "ocrCapture": "Capture and read text", "ocrCopyCapture": "Capture and copy text",
        "renameFailed": "sniplite is now called Fastsnip", "renameFailedInfo": "It could not be put in place of sniplite (%@). Download Fastsnip from the page that opens, then delete sniplite.",
        "settings": "Settings…", "about": "About Fastsnip", "quit": "Quit Fastsnip",
        "rect": "Rectangle", "sizeTip": "Size %@", "opacityTip": "Opacity %@", "mosaicRect": "Hide a box", "mosaicBrush": "Hide with a brush", "ellipse": "Ellipse", "line": "Line", "arrow": "Arrow", "pen": "Pen",
        "marker": "Marker", "mosaic": "Hide (mosaic / color)", "text": "Text", "number": "Number",
        "undo": "Undo (⌘Z)", "redo": "Redo (⇧⌘Z)", "pin": "Pin to screen (⌘T)", "save": "Save (⌘S)",
        "close": "Cancel (Esc)", "ok": "Copy (Enter)", "ocr": "Read text (⌘O)", "ocrCopy": "Copy text (⇧⌘C)",
        "copy": "Copy", "editPin": "Edit", "close.pin": "Close", "closeAll": "Close all pins", "onTop": "Always on top",
        "readText": "Read text", "imageCopied": "Image copied", "colorCopied": "Color copied", "textCopied": "Text copied", "noText": "No text found", "later": "Later",
        "hotkeys": "Shortcuts", "general": "General", "language": "Language", "langSystem": "Same as system",
        "launchAtLogin": "Open at login", "pinTop": "Pins stay on top",
        "hkTaken": "%@ is already the shortcut of “%@”. The old one is kept.", "longPick": "Scrolling capture: click a window or drag an area to start", "hkCancel": "Cancel", "hkCancelTip": "Keep the old shortcut (Esc)", "recordHint": "Press keys", "offState": "Off", "goTurnOn": "Turn on ›", "aboutTab": "About", "versionFmt": "Version %@", "softwareUpdate": "Software update", "checkUpdates": "Check for Updates", "updSee": "See update…", "updTitle": "Fastsnip %@ is available", "updFrom": "You have %@", "updPerms": "After updating, allow again: %@.", "updPins": "Pins on the screen that will close: %d.", "updSkip": "Skip This Version", "updLater": "Later", "updGo": "Install and Reopen", "updCancel": "Cancel", "updRetry": "Try Again", "updProgress": "Downloading… %@ of %@", "updWaiting": "Ready. Fastsnip opens again when the capture is over.", "releaseNotes": "Release notes ›", "secUpdate": "Updates", "secLinks": "Links", "autoCheck": "Check for updates automatically", "autoCheckDetail": "Asks GitHub for the latest version; sends nothing.", "checkEvery": "How often", "everyDay": "Every day", "everyWeek": "Every week", "everyMonth": "Every month", "updNever": "Not checked yet.", "updLastChecked": "Last checked %@.", "updChecking": "Checking…", "updUpToDate": "Fastsnip is up to date.", "updAvailable": "Version %@ is available.", "updDownloading": "Downloading… %d%%", "updInstalling": "Installing; Fastsnip opens again in a moment…", "updFailed": "Could not update: %@", "updCheckFailed": "Could not check: %@", "updNoRelease": "no release found", "updDownloadFailed": "the download failed", "updUnzipFailed": "the download could not be opened", "updNotValid": "the download is not a valid Fastsnip", "updMenu": "Update to %@…", "homepage": "Project page", "feedback": "Report an issue", "originalWin": "Original (Windows)", "license": "License", "aboutFoot": "Fastsnip for Mac is based on sniplite by MrTangLuyao, and open source under the MIT License.", "desktopName": "Desktop", "currentVersion": "This is version %@.", "hkReset": "Reset to default", "hkResetAsk": "Reset to the default, %@?", "hkResetYes": "Reset", "hkClearAsk": "Clear the shortcut %@?", "hkClearYes": "Clear", "hkFoot": "Click a shortcut, then press the new keys. Delete clears it; Esc keeps the old one.", "secCapture": "Capture", "secPins": "Pins", "secApp": "App", "secNotice": "Notices", "permFoot": "Allowed once, they can be changed in System Settings › Privacy & Security.", "none": "None",
        "langRestart": "The new language is used from the next capture; restart for the menu.",
        "hkConflict": "This shortcut could not be registered; another app may be using it.",
        "copyColor": "C: copy color", "ocrTitle": "Text", "copyAll": "Copy all", "copyMarkdown": "Copy as Markdown",
        "reading": "Reading text…", "readingSlow": "One moment; the first time takes longer", "ocrFailed": "Text recognition failed", "noticePositionDetail": "For every notice: quick capture, copying, text recognition.",
        "permissions": "Permissions", "permMissing": "Not allowed yet: %@", "listSep": ", ", "ocrTitle2": "Text recognition", "ocrDetail": "%@ and the toolbar buttons; runs on this Mac.", "ocrDetail0": "The toolbar buttons; runs on this Mac.", "screenRecording": "Screen Recording", "granted": "Allowed", "grant": "Allow…",
        "accessibility": "Accessibility", "deviceControl": "Device Control and Data Access", "appProtection": "System & App Protection Override",
        "permPrompt": "After “Allow…”, macOS asks for permission: find Fastsnip in the list (or add it with +) and turn it on.",
        "promptBig": "Turn Fastsnip on in the list", "promptStep1": "Find Fastsnip", "promptStep2": "Turn on its switch", "promptStep3": "Confirm the macOS prompt", "promptAgain": "Ask Again",
        "whyScreen": "Lets Fastsnip read the screen; capturing needs it.", "whyAX": "Makes the F1–F12 shortcuts work, and picks buttons and fields inside windows.", "optional": "Optional", "openPane": "Allow…",
        "permDrag": "After “Allow…”, drag the Fastsnip icon under System Settings into the list and turn it on.",
        "permTitle2": "Welcome to Fastsnip", "permSubtitle": "Allow the permissions below once, and press %@ to capture.", "permSubtitle0": "Allow the permissions below once to capture.",
        "required": "Required", "done": "Done", "autoCloseIn": "Closes in %ds",
        "permDone": "All set.", "permRestart": "All set. Restarting Fastsnip to use Screen Recording…", "dragBig": "Drag Fastsnip into the list", "step1": "Hold this row", "stepUp": "Drag to the list above", "stepLeft": "Drag to the list on the left", "stepRight": "Drag to the list on the right", "step3": "Turn it on",
    ]

    static let zhHans: [String: String] = [
        "longCapture": "长截图", "longButton": "工具栏显示长截图按钮", "longNoDrawings": "长截图不保留标注，请先撤销标注", "longNoPin": "编辑贴图时不能长截图", "longUnsaved": "长截图还没有保存，要丢弃吗？", "longSaveAgain": "保存…", "longThrowAway": "丢弃", "longDiscard": "再按一次 Esc 或 ✕ 放弃长图", "long": "长截图 (⌘L)", "longHint": "滚动页面自动拼接 · 回车完成 · Esc 取消", "longLost": "滚得太快了，往回滚一点", "longFull": "已到最大长度，按回车完成", "longOcr": "识别文字", "longOcrCopy": "复制文字", "longPin": "贴到屏幕", "longSave": "保存",
        "line.solid": "实线", "line.dashed": "虚线", "line.dotted": "点线", "line.dashDot": "点划线", "lineStyle": "线型", "cornerRadius": "圆角", "cornerRadiusTip": "圆角：%@（⇧ + 滚轮）", "moreColors": "更多颜色…", "coverMosaic": "用马赛克遮挡", "coverColor": "用颜色遮挡",
        "quickTab": "快速截图",
        "quickEnable": "启用快速截图",
        "noticePosition": "提示位置", "posTopRight": "右上", "posBottomRight": "右下", "posTopCenter": "中上", "posCenter": "居中",
        "noticeWhen": "显示这些提示", "noticeImage": "复制图片", "noticeText": "复制文字", "noticeColor": "复制颜色", "noticeOcrDetail": "正在识别、没有文字或识别失败时提示；关闭后，后两种情况只响一声。", "quickNoticeDetail": "菜单栏图标都会闪一下；打开后还会显示带文件位置的横幅，点击可在访达中显示。",
        "quickCapture": "快速截图（存为文件）", "quickSaved": "截图已保存", "showInFinder": "点击在访达中显示", "quickFolder": "保存到", "quickDetail": "%@：把鼠标所在的屏幕直接存成文件。", "quickDetail0": "把鼠标所在的屏幕直接存成文件。", "chooseFolder": "选择", "theme": "主题", "glassReduced": "系统已“减弱透明度”，不生效。", "toolbarGlass": "工具栏透明度", "secLook": "外观", "themeSystem": "跟随系统", "themeLight": "浅色", "themeDark": "深色",
        "capture": "截图", "pinClipboard": "贴图（剪贴板）", "togglePins": "隐藏 / 显示贴图",
        "ocrCapture": "截图并识别文字", "ocrCopyCapture": "截图并复制文字",
        "renameFailed": "sniplite 已更名为 Fastsnip", "renameFailedInfo": "无法自动替换 sniplite（%@）。请从接下来打开的页面下载 Fastsnip，然后删除 sniplite。",
        "settings": "设置…", "about": "关于 Fastsnip", "quit": "退出 Fastsnip",
        "rect": "矩形", "sizeTip": "大小 %@", "opacityTip": "透明度 %@", "mosaicRect": "框选打码", "mosaicBrush": "画笔打码", "ellipse": "椭圆", "line": "直线", "arrow": "箭头", "pen": "画笔",
        "marker": "记号笔", "mosaic": "打码（马赛克 / 色块）", "text": "文字", "number": "序号",
        "undo": "撤销 (⌘Z)", "redo": "重做 (⇧⌘Z)", "pin": "贴到屏幕 (⌘T)", "save": "保存 (⌘S)",
        "close": "取消 (Esc)", "ok": "复制 (Enter)", "ocr": "识别文字 (⌘O)", "ocrCopy": "复制文字 (⇧⌘C)",
        "copy": "复制", "editPin": "编辑", "close.pin": "关闭", "closeAll": "关闭所有贴图", "onTop": "置顶",
        "readText": "识别文字", "imageCopied": "图片已复制", "colorCopied": "颜色已复制", "textCopied": "文字已复制", "noText": "没有识别到文字", "later": "稍后",
        "hotkeys": "快捷键", "general": "通用", "language": "语言", "langSystem": "跟随系统",
        "launchAtLogin": "登录时打开", "pinTop": "贴图置顶",
        "hkTaken": "%@ 已用于“%@”，保留原来的快捷键。", "longPick": "长截图：点选窗口或拖出区域，松手即开始", "hkCancel": "取消", "hkCancelTip": "保留原来的快捷键 (Esc)", "recordHint": "请按快捷键", "offState": "未开启", "goTurnOn": "去开启 ›", "aboutTab": "关于", "versionFmt": "版本 %@", "softwareUpdate": "软件更新", "checkUpdates": "检查更新", "updSee": "查看更新…", "updTitle": "Fastsnip %@ 可以更新了", "updFrom": "你现在用的是 %@", "updPerms": "更新后需要重新允许：%@。", "updPins": "屏幕上的 %d 个贴图会关闭。", "updSkip": "跳过此版本", "updLater": "稍后", "updGo": "安装并重新打开", "updCancel": "取消", "updRetry": "重试", "updProgress": "正在下载… %@，共 %@", "updWaiting": "已就绪，截图结束后会重新打开 Fastsnip。", "releaseNotes": "更新说明 ›", "secUpdate": "更新", "secLinks": "链接", "autoCheck": "自动检查更新", "autoCheckDetail": "向 GitHub 查询最新版本，不发送任何信息。", "checkEvery": "检查频率", "everyDay": "每天", "everyWeek": "每周", "everyMonth": "每月", "updNever": "尚未检查。", "updLastChecked": "上次检查：%@。", "updChecking": "正在检查…", "updUpToDate": "已是最新版本。", "updAvailable": "有新版本 %@。", "updDownloading": "正在下载… %d%%", "updInstalling": "正在安装，Fastsnip 稍后会重新打开…", "updFailed": "更新失败：%@", "updCheckFailed": "检查失败：%@", "updNoRelease": "没有找到发布版本", "updDownloadFailed": "下载失败", "updUnzipFailed": "无法打开下载的文件", "updNotValid": "下载的文件不是有效的 Fastsnip", "updMenu": "更新到 %@…", "homepage": "项目主页", "feedback": "反馈问题", "originalWin": "原版（Windows）", "license": "许可证", "aboutFoot": "Fastsnip for Mac 源自 MrTangLuyao 的 sniplite，以 MIT 许可证开源。", "desktopName": "桌面", "currentVersion": "当前版本 %@。", "hkReset": "恢复默认", "hkResetAsk": "恢复为默认的 %@？", "hkResetYes": "恢复", "hkClearAsk": "清除快捷键 %@？", "hkClearYes": "清除", "hkFoot": "点一下快捷键，再按下新的按键。Delete 清除，Esc 保留原来的。", "secCapture": "截图", "secPins": "贴图", "secApp": "应用", "secNotice": "提示", "permFoot": "只需授权一次，之后可在“系统设置 › 隐私与安全性”中更改。", "none": "无",
        "langRestart": "新语言从下次截图开始生效；菜单需重启后更新。",
        "hkConflict": "无法注册这个快捷键，可能已被其他应用占用。",
        "copyColor": "C：复制颜色", "ocrTitle": "文字", "copyAll": "全部复制", "copyMarkdown": "复制为 Markdown",
        "reading": "正在识别文字…", "readingSlow": "请稍候，首次识别会慢一些", "ocrFailed": "文字识别失败", "noticePositionDetail": "所有提示统一显示在这里：快速截图、复制、文字识别。",
        "permissions": "权限", "permMissing": "尚未授权：%@", "listSep": "、", "ocrTitle2": "文字识别", "ocrDetail": "%@ 和工具栏按钮，在本机运行。", "ocrDetail0": "用工具栏按钮，在本机运行。", "screenRecording": "屏幕录制", "granted": "已允许", "grant": "去授权…",
        "accessibility": "辅助功能", "deviceControl": "设备控制和数据访问", "appProtection": "系统和应用保护覆盖",
        "permPrompt": "点击「去开启…」后会弹出系统授权提示，在列表中找到 Fastsnip（或点 + 添加）并打开开关。",
        "promptBig": "在列表中打开 Fastsnip", "promptStep1": "找到 Fastsnip", "promptStep2": "打开右侧开关", "promptStep3": "确认系统提示", "promptAgain": "重新提示",
        "whyScreen": "用来读取屏幕画面，截图离不开它。", "whyAX": "让 F1–F12 快捷键生效，并识别窗口里的按钮、输入框等元素。", "optional": "可选", "openPane": "去开启…",
        "permDrag": "点“去开启”后，把系统设置下方的 Fastsnip 图标拖进列表，再打开开关。",
        "permTitle2": "欢迎使用 Fastsnip", "permSubtitle": "授予下面的权限后，按 %@ 即可截图。只需设置一次。", "permSubtitle0": "授予下面的权限后即可截图。只需设置一次。",
        "required": "必需", "done": "完成", "autoCloseIn": "%d 秒后自动关闭",
        "permDone": "全部完成。", "permRestart": "全部完成，Fastsnip 将重新启动以启用屏幕录制。", "dragBig": "把 Fastsnip 拖进列表", "step1": "按住下面这一行", "stepUp": "拖到上方列表", "stepLeft": "拖到左侧列表", "stepRight": "拖到右侧列表", "step3": "打开开关",
    ]

    static let zhHant: [String: String] = [
        "longCapture": "長截圖", "longButton": "工具列顯示長截圖按鈕", "longNoDrawings": "長截圖不保留標註，請先復原標註", "longNoPin": "編輯貼圖時不能長截圖", "longUnsaved": "長截圖還沒有儲存，要丟棄嗎？", "longSaveAgain": "儲存…", "longThrowAway": "丟棄", "longDiscard": "再按一次 Esc 或 ✕ 放棄長圖", "long": "長截圖 (⌘L)", "longHint": "捲動頁面自動拼接 · Return 完成 · Esc 取消", "longLost": "捲得太快了，往回捲一點", "longFull": "已達最大長度，按 Return 完成", "longOcr": "辨識文字", "longOcrCopy": "複製文字", "longPin": "貼到螢幕", "longSave": "儲存",
        "line.solid": "實線", "line.dashed": "虛線", "line.dotted": "點線", "line.dashDot": "點劃線", "lineStyle": "線型", "cornerRadius": "圓角", "cornerRadiusTip": "圓角：%@（⇧ + 滾輪）", "moreColors": "更多顏色…", "coverMosaic": "用馬賽克遮擋", "coverColor": "用顏色遮擋",
        "quickTab": "快速截圖",
        "quickEnable": "啟用快速截圖",
        "noticePosition": "提示位置", "posTopRight": "右上", "posBottomRight": "右下", "posTopCenter": "中上", "posCenter": "置中",
        "noticeWhen": "顯示這些提示", "noticeImage": "複製圖片", "noticeText": "複製文字", "noticeColor": "複製顏色", "noticeOcrDetail": "正在辨識、沒有文字或辨識失敗時提示；關閉後，後兩種情況只響一聲。", "quickNoticeDetail": "選單列圖示都會閃一下；開啟後還會顯示帶檔案位置的橫幅，點一下可在 Finder 中顯示。",
        "quickCapture": "快速截圖（存成檔案）", "quickSaved": "截圖已儲存", "showInFinder": "點擊在 Finder 中顯示", "quickFolder": "儲存到", "quickDetail": "%@：把滑鼠所在的螢幕直接存成檔案。", "quickDetail0": "把滑鼠所在的螢幕直接存成檔案。", "chooseFolder": "選擇", "theme": "主題", "glassReduced": "系統已「減少透明度」，不生效。", "toolbarGlass": "工具列透明度", "secLook": "外觀", "themeSystem": "跟隨系統", "themeLight": "淺色", "themeDark": "深色",
        "capture": "截圖", "pinClipboard": "貼圖（剪貼簿）", "togglePins": "隱藏 / 顯示貼圖",
        "ocrCapture": "截圖並辨識文字", "ocrCopyCapture": "截圖並複製文字",
        "renameFailed": "sniplite 已更名為 Fastsnip", "renameFailedInfo": "無法自動取代 sniplite（%@）。請從接下來開啟的頁面下載 Fastsnip，然後刪除 sniplite。",
        "settings": "設定…", "about": "關於 Fastsnip", "quit": "結束 Fastsnip",
        "rect": "矩形", "sizeTip": "大小 %@", "opacityTip": "透明度 %@", "mosaicRect": "框選打碼", "mosaicBrush": "畫筆打碼", "ellipse": "橢圓", "line": "直線", "arrow": "箭頭", "pen": "畫筆",
        "marker": "螢光筆", "mosaic": "打碼（馬賽克 / 色塊）", "text": "文字", "number": "序號",
        "undo": "復原 (⌘Z)", "redo": "重做 (⇧⌘Z)", "pin": "貼到螢幕 (⌘T)", "save": "儲存 (⌘S)",
        "close": "取消 (Esc)", "ok": "複製 (Enter)", "ocr": "辨識文字 (⌘O)", "ocrCopy": "複製文字 (⇧⌘C)",
        "copy": "複製", "editPin": "編輯", "close.pin": "關閉", "closeAll": "關閉所有貼圖", "onTop": "置頂",
        "readText": "辨識文字", "imageCopied": "圖片已複製", "colorCopied": "顏色已複製", "textCopied": "文字已複製", "noText": "沒有辨識到文字", "later": "稍後",
        "hotkeys": "快速鍵", "general": "一般", "language": "語言", "langSystem": "跟隨系統",
        "launchAtLogin": "登入時打開", "pinTop": "貼圖置頂",
        "hkTaken": "%@ 已用於「%@」，保留原來的快速鍵。", "longPick": "長截圖：點選視窗或拖出區域，放開即開始", "hkCancel": "取消", "hkCancelTip": "保留原來的快速鍵 (Esc)", "recordHint": "請按快速鍵", "offState": "未開啟", "goTurnOn": "去開啟 ›", "aboutTab": "關於", "versionFmt": "版本 %@", "softwareUpdate": "軟體更新", "checkUpdates": "檢查更新", "updSee": "查看更新…", "updTitle": "Fastsnip %@ 可以更新了", "updFrom": "你現在用的是 %@", "updPerms": "更新後需要重新允許：%@。", "updPins": "螢幕上的 %d 個貼圖會關閉。", "updSkip": "跳過此版本", "updLater": "稍後", "updGo": "安裝並重新開啟", "updCancel": "取消", "updRetry": "重試", "updProgress": "正在下載… %@，共 %@", "updWaiting": "已就緒，截圖結束後會重新開啟 Fastsnip。", "releaseNotes": "更新說明 ›", "secUpdate": "更新", "secLinks": "連結", "autoCheck": "自動檢查更新", "autoCheckDetail": "向 GitHub 查詢最新版本，不傳送任何資訊。", "checkEvery": "檢查頻率", "everyDay": "每天", "everyWeek": "每週", "everyMonth": "每月", "updNever": "尚未檢查。", "updLastChecked": "上次檢查：%@。", "updChecking": "正在檢查…", "updUpToDate": "已是最新版本。", "updAvailable": "有新版本 %@。", "updDownloading": "正在下載… %d%%", "updInstalling": "正在安裝，Fastsnip 稍後會重新開啟…", "updFailed": "更新失敗：%@", "updCheckFailed": "檢查失敗：%@", "updNoRelease": "沒有找到發佈版本", "updDownloadFailed": "下載失敗", "updUnzipFailed": "無法開啟下載的檔案", "updNotValid": "下載的檔案不是有效的 Fastsnip", "updMenu": "更新到 %@…", "homepage": "專案主頁", "feedback": "回報問題", "originalWin": "原版（Windows）", "license": "授權", "aboutFoot": "Fastsnip for Mac 源自 MrTangLuyao 的 sniplite，以 MIT 授權開源。", "desktopName": "桌面", "currentVersion": "目前版本 %@。", "hkReset": "還原預設", "hkResetAsk": "還原為預設的 %@？", "hkResetYes": "還原", "hkClearAsk": "清除快速鍵 %@？", "hkClearYes": "清除", "hkFoot": "點一下快速鍵，再按下新的按鍵。Delete 清除，Esc 保留原來的。", "secCapture": "截圖", "secPins": "貼圖", "secApp": "App", "secNotice": "提示", "permFoot": "只需授權一次，之後可在「系統設定 › 隱私權與安全性」中更改。", "none": "無",
        "langRestart": "新語言從下次截圖開始生效；選單需重新啟動後更新。",
        "hkConflict": "無法註冊這個快速鍵，可能已被其他 App 佔用。",
        "copyColor": "C：複製顏色", "ocrTitle": "文字", "copyAll": "全部複製", "copyMarkdown": "複製為 Markdown",
        "reading": "正在辨識文字…", "readingSlow": "請稍候，首次辨識會慢一些", "ocrFailed": "文字辨識失敗", "noticePositionDetail": "所有提示統一顯示在這裡：快速截圖、複製、文字辨識。",
        "permissions": "權限", "permMissing": "尚未授權：%@", "listSep": "、", "ocrTitle2": "文字辨識", "ocrDetail": "%@ 和工具列按鈕，在本機執行。", "ocrDetail0": "用工具列按鈕，在本機執行。", "screenRecording": "螢幕錄製", "granted": "已允許", "grant": "去授權…",
        "accessibility": "輔助使用", "deviceControl": "裝置控制和資料取用", "appProtection": "系統和 App 保護覆寫",
        "permPrompt": "點「去開啟…」後會跳出系統授權提示，在列表中找到 Fastsnip（或點 + 加入）並打開開關。",
        "promptBig": "在列表中打開 Fastsnip", "promptStep1": "找到 Fastsnip", "promptStep2": "打開右側開關", "promptStep3": "確認系統提示", "promptAgain": "重新提示",
        "whyScreen": "截圖一定要有。", "whyAX": "讓 F1–F12 快速鍵生效，並辨識視窗裡的按鈕、輸入框等元素。", "optional": "可選", "openPane": "去開啟…",
        "permDrag": "點「去開啟」後，把系統設定下方的 Fastsnip 圖示拖進列表，再打開開關。",
        "permTitle2": "歡迎使用 Fastsnip", "permSubtitle": "授予下面的權限後，按 %@ 即可截圖。只需設定一次。", "permSubtitle0": "授予下面的權限後即可截圖。只需設定一次。",
        "required": "必需", "done": "完成", "autoCloseIn": "%d 秒後自動關閉",
        "permDone": "全部完成。", "permRestart": "全部完成，正在重新啟動 Fastsnip 以啟用螢幕錄製…", "dragBig": "把 Fastsnip 拖進列表", "step1": "按住下面這一行", "stepUp": "拖到上方列表", "stepLeft": "拖到左側列表", "stepRight": "拖到右側列表", "step3": "打開開關",
    ]
}
