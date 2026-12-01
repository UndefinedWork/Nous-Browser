<div align="center">

<img src="Resources/AppIcon.png" alt="Nous Browser" width="96" height="96" />

# Nous Browser

**给网页多一点空间。**

一款轻量、简洁的原生 macOS 浏览器，使用 Swift 6、SwiftUI、AppKit、Liquid Glass、SF Symbols 与 **NousCore**（参照 Dia/Arc 路线的 Chromium 直连框架）打造。

[English](README.md) | **简体中文**

[下载最新正式版](https://github.com/UndefinedWork/Nous-Browser/releases/latest) · [查看所有 Release](https://github.com/UndefinedWork/Nous-Browser/releases) · [版本说明 (1.4.25)](Docs/releases/1.4.25.md) · [MCP 使用说明](Docs/MCP.md) · [Chromium 构建说明](Docs/Chromium-Build.md)

</div>

---

**Nous Browser** 将 macOS 26 原生 **Liquid Glass** 界面与完整的 **Chromium（`156.0.8078.80`）** 内核结合在一起，通过自研嵌入层 `//nous` 与 Chromium `//chrome` 层直接编译成 `NousCore.framework` 嵌入主程序（不再经过 CEF）。除空间、标签分组和三态自适应侧边栏外，还内置开箱即用的**视频下载器**（支持 X / Twitter、YouTube、Bilibili、TikTok、Instagram、HLS 等上千个网站）、全套基于 macOS 本地能力的**截图与录屏工作台**（支持本地 Vision OCR 文字识别复制、聚光高亮与 Apple Translation 翻译注释图）、原生 **Liquid Glass 画中画播放器**与**网页取色器**、支持 iCloud 同步的统一**资料库**与本机隐私**浏览洞察**、**Chrome 扩展**以及内置 **MCP 服务器**供本机 AI Agent 调用。

> 当前源码版本：**1.4.27（Build 83）** · 系统要求：**macOS 26.0+**，**Apple Silicon（`arm64`）**。

## 目录

- [核心功能总览](#核心功能总览)
  - [空间、固定项、标签分组与三态侧边栏](#空间固定项标签分组与三态侧边栏)
  - [悬浮地址栏与智能搜索](#悬浮地址栏与智能搜索)
  - [多窗口、无损标签拖放与独立弹窗](#多窗口无损标签拖放与独立弹窗)
  - [内置视频下载器](#内置视频下载器)
  - [内置截图工作台（本地 OCR、聚光高亮与翻译注释图）](#内置截图工作台本地-ocr聚光高亮与翻译注释图)
  - [内置录屏与视频编辑器](#内置录屏与视频编辑器)
  - [Liquid Glass 画中画与网页取色器](#liquid-glass-画中画与网页取色器)
  - [资料库、浏览洞察与 iCloud 同步](#资料库浏览洞察与-icloud-同步)
  - [下载管理与原生系统交互](#下载管理与原生系统交互)
  - [隐私浏览、密码管理与持久登录状态](#隐私浏览密码管理与持久登录状态)
  - [Chrome 扩展](#chrome-扩展)
  - [AI 助手连接（MCP 服务器）](#ai-助手连接mcp-服务器)
  - [设置、性能与多语言](#设置性能与多语言)
- [快捷键一览](#快捷键一览)
- [安装与自动更新](#安装与自动更新)
- [本地数据存储](#本地数据存储)
- [架构概览](#架构概览)
- [从源码构建、测试与打包](#从源码构建测试与打包)
- [致谢与开源许可声明](#致谢与开源许可声明)

---

## 核心功能总览

### 空间、固定项、标签分组与三态侧边栏

- **空间（Spaces）**：为工作、阅读或项目建立独立空间，每个空间拥有独立的固定项、分组和标签页。可在侧边栏左右双指滑动、点击底部圆点、按 `⌥⌘←` / `⌥⌘→` 或通过左上角 `+` 菜单切换；右键圆点可改名、更换 SF Symbol / emoji 图标或删除空间。
- **固定标签页（Pins）**：常用网页以图标方块固定在空间顶部，所有窗口共享并在关闭所有窗口后依然保留。关闭已固定的标签只会卸载网页，图标仍留在原位。
- **标签分组（Groups）**：按 `⌥⌘N` 或右键新建分组，自由拖入／拖出标签与排序，支持改名、自定义 SF Symbol 或 emoji 图标、整体固定分组。收起分组时仍会显示当前激活的标签；拖着标签悬停在收起的分组上会自动展开。展开／收起状态按窗口独立记忆。
- **三种侧边栏状态**：
  - **展开状态**：完整标签列表，可拖动边缘自由调整宽度（双击边缘恢复默认宽度）。
  - **60 pt 图标竖条（`⌘/`）**：仅显示网站图标，依然支持点击、拖拽排序、跨窗口拖放与右键菜单；鼠标悬停 **300 ms** 后显示 Liquid Glass 标题提示。
  - **完全隐藏（`⌘.`）**：最大化网页浏览面积，再次按 `⌘.` 恢复隐藏前的展开或竖条状态。过渡使用 Spring 动效并遵循系统“减少动态效果”设置。
- **三合一玻璃导航与 `+` 快捷菜单**：后退、前进、刷新合并为一枚玻璃控件（竖条模式下纵向排列）。点击 `+` **添加** 按钮可快速新建标签、分组、窗口、隐私窗口、切换空间、运行／管理扩展、发起截图／录屏、**下载视频**或打开设置。
- **可定制窗口外观**：可在设置中选择是否在侧边栏顶部显示系统红黄绿窗口按钮（侧边栏隐藏时自动隐藏），并支持调节窗口圆角半径（`0–40 pt`，默认 `28 pt`；全屏模式始终使用直角）。

### 悬浮地址栏与智能搜索

- 按 **`⌘L`** 唤出居中的 Liquid Glass 悬浮地址与命令面板。
- **快速访问网站宫格**：输入为空时展示常用网站快捷入口（默认含 Apple、Google、Wikipedia、ChatGPT，可在 **设置 → 快速访问** 增删改与排序）。
- **统一智能建议**：输入时同时匹配 **已打开的标签页**（直接“切换到已打开标签”）、**书签**（带星标）与 **本机浏览历史**，并按本机访问频率排序。
- **9 种内置搜索引擎**：支持 **Google**、**Bing**、**DuckDuckGo**、**百度**、**Yahoo!**、**Brave Search**、**Ecosia**、**Qwant** 与 **Startpage**（在 **设置 → 搜索** 切换）。
- **中文标点友好解析**：直接输入网址时自动归一化中文句号等主机标点，同时完整保留搜索词、URL 路径与查询参数原文。

### 多窗口、无损标签拖放与独立弹窗

- **跨窗口无损拖放**：将任意标签从侧边栏拖出即可生成新窗口，或直接拖入另一窗口侧边栏的指定位置——页面输入内容、滚动位置和前后退历史全部保留。拖动中的标签以不被窗口裁切的独立浮层跟随指针，落位时预留弹性插入空位。
- **符合直觉的链接打开**：按住 `⌘` 点击链接或右键 **在新标签页打开** 会在来源标签正下方打开（来源已固定时则置于固定区下方）；右键 **在新窗口打开链接** 会建立独立窗口。
- **轻量登录／支付弹窗**：网页通过 `window.open()` 打开的登录或支付页会以简洁无侧边栏的临时弹窗显示，标题栏副标题始终标明真实域名以防钓鱼，且不污染持久会话。
- **网页常用工具**：页内查找（`⌘F` / `⌘G` / `⇧⌘G`）、页面缩放（`⌘+` / `⌘−` / `⌘0`）、忽略缓存强刷（`⇧⌘R`，保留登录 Cookie 与站点数据）、原生打印（`⌘P`）、复制当前网址（`⇧⌘C`），以及面向 Zoom Slides 的独立中文输入法兼容保护。

### 内置视频下载器

通过侧边栏 **`+`（添加）→ 下载视频** 或顶部菜单 **文件 → 下载视频** 即可打开原生 **`nous://video-downloader`** 标签页；从视频网页打开时自动提供一键 **使用当前标签页** 填充。

- **开箱即用、零配置**：应用内预置经 SHA-256 校验的独立版 `yt-dlp`、`Deno` 与静态 `FFmpeg` / `FFprobe`，首次打开即可直接解析与下载，并支持在页面右上角一键直连 GitHub Releases 更新引擎（不经过易限流的匿名 API）。
- **广泛站点与链接清洗**：支持直接粘贴整段分享文案或链接，涵盖 **X / Twitter**（含 `fxtwitter`/`vxtwitter` 镜像链接）、**YouTube**、**Bilibili**、**TikTok**、**抖音**、**Instagram**、**小红书 / RedNote**、**Vimeo**、**Twitch**、**Reddit**、**Facebook**、**HLS（`.m3u8`）** 直播流、直链媒体文件及 1,000+ 站点；自动解包跳转链接并按 APFS 字节上限安全截断中文文件名。
- **格式预览、画质与片段裁剪**：先解析查看封面、时长、横竖屏方向与各清晰度档位（`4K`、`1440p`、`1080p`、`720p`、`480p`、`360p`）预估体积；支持多视频推文与播放列表勾选批量下载；提供 macOS 原生兼容 **MP4（H.264/AAC）**、**原始最佳画质** 及 **M4A / MP3 / FLAC** 仅音频提取，支持内嵌字幕、指定时间段裁剪下载（可选帧级精准裁剪）及直播录制与优雅 **停止并保存**。
- **系统代理与 Nous 原生登录态复用**：自动继承 macOS 系统代理（支持 HTTP / HTTPS / SOCKS5 与绕过规则）并在日志中自动脱敏。公开视频默认不发送 Cookie；遇到需登录或验证的视频，可一键使用当前 **Nous Browser** 登录态（仅导出目标站点域名的临时 `0600` Cookie 文件，任务结束即删、绝不落盘历史），也支持 Chrome、Safari、Firefox、Edge、Brave 或 `cookies.txt`。

### 内置截图工作台（本地 OCR、聚光高亮与翻译注释图）

在**任意应用**中按 `⌥⇧⌘S` 即可调起 macOS 系统选区截图（按 `Space` 切换窗口截图，`Esc` 取消），或在浏览器内按 `⌥⇧⌘P` 截取当前网页。截图会自动在原生标签页（`nous://screenshot/...`）打开编辑器，所有编辑无损保存在原图旁并支持 200 步撤销／重做。

- **画面美化与导出**：内置 10 组多段渐变背景、5 种纯色及透明背景，支持调节边距、圆角、阴影与画幅比例（`自动`、`1:1`、`4:3`、`16:9`、`9:16`）；支持画布缩放（`⌘+` / `⌘−` / `⌘0`）；一键 **复制**（PNG + TIFF）、**存储…**（PNG）、**共享** 与 **在访达中显示原图**。
- **矢量与图形标注**：选择／移动（`V`）、渐粗箭头（`A`）、矩形（`R`）、椭圆（`O`）、直线（`L`）、平滑画笔（`P`）、序号气泡（`N`）、马赛克像素化（`B`）、行内文字（`T`）与无损裁剪（`C`）。绘制时按住 `Shift` 可锁定 45° 直线或正方／正圆。
- **聚光高亮（`S` — Spotlight）**：圈选一块或多块重点区域，其余画面自动压暗突出焦点。多个聚光区域共享同一层 `eoFill` 统一压暗遮罩，避免重叠二次变暗，提供 **浅（35%）／中（55%）／深（75%）** 三档背景压暗与清晰高光描边。
- **深浅背景自适应荧光笔（`H`）**：自动采样划选区域的像素明度——浅底采用 `.multiply` 正片叠底，深底自动切换 `.screen` 滤色与压暗色相，深色网页或终端截图高亮后文字依然锐利清晰。
- **本地 OCR 文字识别与复制（`X` — 识别文字）**：
  - 100% 端侧运行，调用 **Apple Vision**（`VNRecognizeTextRequest` `.accurate` 高精度模式）。
  - 超过 `2560 px` 的长截图自动按 `2048 px` 重叠水平分带识别并去重，保证小字清晰；纯英文／代码截图自动复跑拉丁模型以保留精确的 ASCII 标点与大小写。
  - 支持点击单行切换、拖拽框选（按住 `Shift` 追加选择）、`⌘A` 全选、`⌘C` 复制，以及底部 Liquid Glass 悬浮条一键 **复制所选**、**复制全部** 或直接 **翻译**。
- **本地截图翻译与双语对照注释图**：
  - 纯端侧整合 **Apple `Translation` 框架**、**`NaturalLanguage`** 与 **ICU**（简繁中文间直接由 ICU 即时转换，无需下载语言包）。
  - 自动跳过 URL、文件路径、代码符号与纯数值单位，并将短 UI 标签合并批量翻译以保留语境；若本机尚未下载所需离线语言包，自动拉起 macOS 原生语言包下载弹窗。
  - 支持 **11 种预设目标语言** 及 **自动目标语言**（外语自动译为主语言，主语言自动译为第二语言）。
  - 提供两种无损呈现模式，直接随 PNG 导出和剪贴板复制生效：
    - **覆盖替换（Replace）**：自动采样原文边缘底色与高对比前景色，无缝替换成译文图。
    - **对照注释（Annotate）**：保留原文并加淡色高亮框，在旁侧附带自适应深浅背景的译文注释卡片，直接生成**双语翻译注释图**。
  - 按住 **`Option`** 键可实时透视对比原图；支持一键复制全部译文或切换译文显隐。

### 内置录屏与视频编辑器

在**任意应用**中按 `⌥⇧⌘R` 即可开启录屏（通过 Carbon 全局热键实现，**无需辅助功能权限**）。

- **录制准备**：录制时自动遮罩非录制区域，支持全屏、自选区域或指定窗口录制（按 `Space` 在窗口与区域之间切换）。悬浮 Liquid Glass 工具条可按需开启 **麦克风**、**系统音频** 与 **摄像头气泡**（内置镜头、连续互通相机或外接摄像头）。
- **无损视频编辑器（`nous://recording/...`）**：
  - **点击自动缩放**：根据录制时的鼠标点击轨迹自动生成平滑缩放片段，并可在时间轴上手动新增、调整或删除缩放。
  - **光标平滑与点击波纹**：支持平滑光标轨迹与鼠标点击波纹特效。
  - **画幅包装与剪辑**：支持与截图一致的渐变／纯色背景、边距、圆角、阴影、比例与时间轴裁剪；预览与导出共用同一套 Core Image 渲染管线，所见即所得。

### Liquid Glass 画中画与网页取色器

- **Liquid Glass 画中画播放器**：网页视频进入画中画后，以圆角浮窗呈现并叠加一层不抢焦点的 Liquid Glass 控制面板（悬停显示、播放时自动淡出），提供 **播放／暂停**、**快退／快进 10 秒**、可拖动进度条、**返回原网页** 与 **关闭**。
- **Liquid Glass 网页取色器**：为网页标准 `EyeDropper` API 提供原生 SwiftUI/AppKit 放大镜实现（`NBEyeDropper`）。跨多屏平滑跟随鼠标，实时显示 **sRGB Hex** 与 **RGB** 数值，支持 **滚轮缩放**（`7×7`–`19×19` 像素网格）与 **方向键 1px 像素级微调**，且即使未授予屏幕录制权限也能直接采样网页像素。

### 资料库、浏览洞察与 iCloud 同步

按 **`⇧⌘L`** 打开统一的原生资料库页面（`nous://library`），顶部集成 Liquid Glass 胶囊导航、实时搜索与 **9 大分区**：

| 分区 | 快捷键 | 功能说明 |
| --- | --- | --- |
| **全部** | `⇧⌘L` | 汇集最近截图／录屏、书签与动态总览 |
| **历史记录** | `⌘Y` | 可搜索的本机浏览记录（已收藏网址带星标） |
| **书签** | `⌥⌘B` | 管理通过 `⌘D` 收藏的网页书签 |
| **下载** | `⇧⌘J` | 实时下载进度指示、访达定位与清除已完成项 |
| **截图** | — | 浏览、再次进入截图编辑器、重命名或移到废纸篓 |
| **录屏** | — | 浏览、再次进入视频编辑器、重命名或移到废纸篓 |
| **插件** | — | 管理已安装的 Chrome 扩展与直达 Chrome 网上应用店 |
| **洞察** | — | 仅存本机的浏览时长与专注度统计 |
| **更新** | — | 查看版本说明、手动检查与一键更新 |

- **iCloud 云盘同步**：开启 iCloud 云盘后，资料库中的截图、录屏、书签、历史与下载记录默认通过 `Nous Browser/` 同步，未开启时自动回退至本机目录。
- **隐私优先的浏览洞察（Insights）**：类似系统“屏幕使用时间”，**仅记录在这台 Mac 本机，绝不同步**；仅保存网站域名（绝不保存完整网址或标题），最多保留 400 天。支持按 **日／周／月** 切换并对比上一周期，展示 **最常访问网站**、**各空间时长**、**浏览时段热力图**、**专注统计**（平均与最长连续专注时长）、**会话数**、**搜索次数**、**打开标签数** 及 **标签／空间／网站切换次数**，可随时暂停或清空。

### 下载管理与原生系统交互

- **应用级下载管理**：由 Chromium `ChromeDownloadManagerDelegate` 完成安全浏览检查与文件名判定，由 Nous 统一调度原生 `NSSavePanel` 选择保存位置。即使关闭来源标签页，下载也会持续进行并在 **资料库 → 下载** 显示进度；退出应用时若有未完成下载会自动弹出确认。
- **完整原生对话框**：支持标签内模态 JavaScript 对话框、HTTP 认证框、网页权限请求弹窗（摄像头、麦克风、位置、剪贴板、MIDI、本地网络等）、原生文件选择器，以及向其他 macOS 应用移交外部协议链接前的安全确认。

### 隐私浏览、密码管理与持久登录状态

- **隐私浏览（`⇧⌘N`）**：打开深色外观的独立隐私窗口，不记录浏览历史；关闭所有隐私窗口后自动清除该次会话的全部网站数据。
- **原生保存／更新密码提示**：在网站登录或修改密码时自动弹出原生 macOS 提示框（**保存**、**更新**、**暂不**、**此网站永不保存**），直接存入 Chromium 本地密码库并在下次登录时自动填充。
- **加密密码库与 CSV 导入（`⇧⌘P`）**：
  - 支持在 **设置 → 密码 → 导入密码…** 中导入 **Apple「密码」** 或 **Chrome** 导出的 CSV 文件。
  - 导入的密码以 **AES-GCM** 加密保存在 `Passwords.vault`，每次导入或读取前都需通过 **Touch ID 或 Mac 登录密码** 验证。
  - 在支持的 HTTPS 登录页按 **`⇧⌘P`** 即可解锁并填写匹配账号（严格匹配协议、主机和端口）；绝不写入日志、标签文件或剪贴板，也不会自动提交表单。
- **更新后保留登录状态**：网站登录 Cookie、本地存储与已保存密码在应用更新后继续保留，不再反复弹出钥匙串密码框。

### Chrome 扩展

- 基于 Chromium 原生扩展运行时与 **Chrome 网上应用店**（`chromewebstore.google.com`）。
- 可通过 **资料库 → 插件** 或侧边栏 `+` **→ 插件** 菜单访问商店安装扩展、直接运行扩展弹窗或选项页、启用／停用或通过原生确认弹窗移除扩展。
- *兼容性说明*：依赖 Chrome 原生 `TabStripModel` 窗口／标签条 API 或 Chrome Side Panel 的少数扩展目前仍有兼容性限制。

### AI 助手连接（MCP 服务器）

Nous Browser 内置标准 **MCP（Model Context Protocol）** stdio 服务器（`NousBrowserMCP`，基于官方 Swift MCP SDK `0.12.1`）——**默认关闭**，无需安装 Node.js 或 Python，仅通过当前用户的本机 Unix Socket 通信（不开放局域网或公网端口）。

- **一键接入（设置 → AI 助手 (MCP)）**：
  - 一键 **添加** 到 **Codex / ChatGPT**（`~/.codex/config.toml`）和 **Claude Desktop**（`claude_desktop_config.json`）。
  - 一键 **复制命令** 接入 **Claude Code**。
  - 展开 **其他应用** 可复制通用 MCP stdio JSON 配置。
  - Agent 调用时可自动拉起 Nous Browser，并在设置页实时显示最近一次调用活动。
- **内置 23 项工具**：
  - **窗口与标签**：`browser_list_windows`、`browser_list_tabs`、`browser_new_window`、`browser_new_tab`、`browser_select_tab`、`browser_close_tab`
  - **导航与读取**：`browser_navigate`、`browser_back`、`browser_forward`、`browser_reload`、`browser_snapshot`（最多 50,000 字符与 300 个可见交互元素，自动排除密码字段）、`browser_screenshot`（PNG 截图，最宽 2,000 px）
  - **页面交互**：`browser_click`、`browser_fill`（禁止填写密码和文件域）、`browser_press_key`、`browser_scroll`
  - **空间、分组与侧边栏编排**：`browser_get_layout`、`browser_apply_layout`（声明式幂等构建空间／分组／固定项／标签）、`browser_space`、`browser_delete_space`、`browser_group`、`browser_close_group`、`browser_tab`

完整配置、安全边界与排查指南见 [Docs/MCP.md](Docs/MCP.md)。

### 设置、性能与多语言

按 **`⌘,`** 打开 Safari 风格多面板设置窗口，共 **8 个面板**：

1. **搜索**：选择默认搜索引擎（9 种可选）。
2. **默认浏览器**：查看状态并一键将 Nous Browser 设为系统默认 HTTP/HTTPS 浏览器。
3. **快速访问**：添加、编辑、排序、移除或恢复 `⌘L` 快速访问网站。
4. **密码**：从 Apple「密码」或 Chrome 导出的 CSV 导入密码。
5. **外观**：切换跟随系统／浅色／深色（实时生效不刷新网页）、控制侧边栏窗口按钮显示，以及调节窗口圆角半径（`0–40 pt`）。
6. **截图与录屏**：自定义截图、录屏与网页截取快捷键，并自动检测快捷键冲突。
7. **性能**：配置 Chromium **内存节省程序（Memory Saver）**（**关闭**、**适中**、**平衡**、**最大**），并可维护 **始终保持活跃的网站** 白名单（自动包含子域名）。
8. **AI 助手 (MCP)**：开关本机 MCP 访问、一键配置客户端并查看最近活动。

**内置 11 种界面语言**（默认跟随 macOS 或系统应用语言设置，不支持时回退至英语）：
English · 简体中文 · 繁體中文 · 日本語 · 한국어 · Deutsch · Français · Español · Português (Brasil) · Italiano · Русский。

---

## 快捷键一览

也可在应用内通过 **Help → Keyboard Shortcuts** 随时查看（详细核对见 [Docs/KeyboardShortcuts.md](Docs/KeyboardShortcuts.md)）。

### 浏览器与导航

| 快捷键 | 功能 |
| --- | --- |
| `⌘ L` | 打开／关闭悬浮地址与搜索栏 |
| `⌘ T` | 新建标签页 |
| `⌘ N` / `⇧ ⌘ N` | 新建窗口／新建隐私窗口 |
| `⌘ W` / `⇧ ⌘ W` | 关闭当前标签页（最后一项时关闭窗口）／关闭当前窗口 |
| `⇧ ⌘ T` | 重新打开最近关闭的标签页 |
| `⌘ ,` | 打开设置 |
| `⌘ /` | 在展开侧边栏与图标竖条之间切换 |
| `⌘ .` | 完全隐藏／显示侧边栏（恢复隐藏前的状态） |
| `⌥ ⌘ ←` / `⌥ ⌘ →` | 上一个／下一个空间 |
| `⌥ ⌘ N` | 新建标签分组 |
| `⇧ ⌘ ]` / `⇧ ⌘ [`（或 `⌃ Tab` / `⌃ ⇧ Tab`） | 下一个／上一个标签页 |
| `⌘ 1`–`8` / `⌘ 9` | 按列表位置选择标签页／选择最后一个标签页 |
| `⌘ [` 或 `⌘ ←` / `⌘ ]` 或 `⌘ →` | 后退／前进（输入框与网页编辑区保留 `⌘←` / `⌘→` 文本移动） |
| `⌘ R` / `⇧ ⌘ R` | 刷新／忽略缓存重新验证刷新 |
| `Esc` | 关闭地址栏或查找栏；无浮层时停止加载 |
| `⌘ F` / `⌘ G` / `⇧ ⌘ G` | 页面查找／下一个／上一个匹配 |
| `⌘ +`（`⌘ =`）/ `⌘ −` / `⌘ 0` | 页面放大／缩小／恢复 100% |
| `⌃ ⌘ F` | 进入／退出全屏 |
| `⌘ P` | 打印当前网页 |
| `⇧ ⌘ C` | 复制当前网址 |
| `⇧ ⌘ P` | 验证并填写当前网站保存的密码 |
| `⌘ D` | 添加／移除书签 |
| `⇧ ⌘ L` / `⌘ Y` / `⇧ ⌘ J` / `⌥ ⌘ B` | 打开资料库／历史记录／下载／书签 |
| `⌥ ⇧ ⌘ S` / `⌥ ⇧ ⌘ R` / `⌥ ⇧ ⌘ P` | 截图（全局）／录屏（全局）／截取当前网页（可在设置中修改） |

### 截图编辑器快捷键

| 快捷键 | 功能 |
| --- | --- |
| `V` / `A` / `R` / `O` / `L` / `P` | 选择／箭头／矩形／椭圆／直线／画笔 |
| `H` / `S` | 自适应荧光笔／聚光高亮 |
| `T` / `N` / `B` / `C` | 文字／序号／马赛克／裁剪 |
| `X` | 识别文字（本地 OCR） |
| `按住 ⌥（Option）` | 透视对比未翻译的原图 |
| `⌘ A` / `⌘ C`（OCR 模式） | 全选识别出的文字行／复制所选或全部文字 |
| `⌘ C` / `⌘ S` | 复制渲染后的 PNG／存储 PNG 为… |
| `⌘ Z` / `⇧ ⌘ Z` | 撤销／重做 |
| `⌘ +` / `⌘ −` / `⌘ 0` | 放大／缩小／适配画布 |

---

## 安装与自动更新

### 系统要求

- **macOS 26.0 或更新版本**
- **Apple Silicon（`arm64`）** Mac（暂无 Intel 发行包）

### 从 Release DMG 安装

1. 前往 [最新 GitHub Release](https://github.com/UndefinedWork/Nous-Browser/releases/latest) 下载 `.dmg` 安装包。
2. 打开磁盘映像，将 **Nous Browser.app** 拖入 **Applications／应用程序** 文件夹。
3. 从“应用程序”打开 Nous Browser，然后推出磁盘映像。
4. *（可选）* 在 **设置 → 默认浏览器** 中将其设为系统默认浏览器。

### 应用内自动更新（Sparkle）

GitHub 发行版集成 **Sparkle `2.10.1`**，更新包与 `appcast.xml` 均采用 EdDSA 签名验证：

- 默认每 4 小时自动检查更新（发现新版时仅提示，不自动下载或重启）。
- 随时可通过 **Nous Browser → 检查更新…** 或 **资料库 → 更新** 手动检查与安装。
- 签名、校验与发版流程详见 [Docs/Updates.md](Docs/Updates.md)。

---

## 本地数据存储

删除 `.app` 应用文件不会自动清除以下个人数据：

| 数据 | 存储位置 |
| --- | --- |
| 窗口、标签页与分组 | `~/Library/Application Support/Nous Browser/session*.json`、`session-windows/` |
| 各窗口共享的空间与固定项 | `~/Library/Application Support/Nous Browser/session-spaces.json` |
| 本机浏览历史与地址栏推荐 | `~/Library/Application Support/Nous Browser/history.json` |
| 浏览洞察（仅存本机） | `~/Library/Application Support/Nous Browser/insights.json` |
| 资料库（书签、截图、录屏与编辑记录） | iCloud 云盘 `Nous Browser/`（关闭 iCloud 云盘时为 `~/Library/Application Support/Nous Browser/Library/`） |
| Chromium 资料（Cookie、站点存储、扩展、保存的密码） | `~/Library/Application Support/Nous Browser/Chromium/Local/GitHub/` |
| 本机加密密钥 | `~/Library/Application Support/Nous Browser/Secrets/storage.key` |
| 导入的加密密码库 | `~/Library/Application Support/Nous Browser/Passwords.vault` |
| 网站图标缓存 | `~/Library/Caches/Nous Browser/Favicons/` |
| MCP 本机 Unix Socket | `~/.local/share/NousBrowser/automation/bridge.sock` |
| 应用偏好与快捷键 | macOS `UserDefaults`（`com.cellier.nous-browser`） |

---

## 架构概览

Nous Browser 采用 **Dia/Arc 式直连 Chromium 框架嵌入方案**，彻底告别 CEF（详见 [Engine/README.md](Engine/README.md) 与 [Docs/Dia-Architecture-Research.md](Docs/Dia-Architecture-Research.md)）：

```text
Nous Browser.app/Contents/
├── MacOS/
│   ├── NousBrowser                  # Swift 6（AppKit + SwiftUI + Liquid Glass），直接链接 NousCore
│   └── NousBrowserMCP               # 独立 MCP stdio 桥接程序（Swift MCP SDK 0.12.1）
├── Frameworks/
│   ├── NousCore.framework/          # Chromium 156.0.8078.80 //chrome + //nous ObjC/C++ 嵌入层
│   │   └── Versions/156.0.8078.80/
│   │       ├── NousCore             # 框架二进制（导出 Clang 模块供 Swift 直接 import）
│   │       ├── Helpers/             # Chromium Renderer、GPU、Alerts 等子进程 Helper
│   │       └── Resources/ Libraries/
│   └── Sparkle.framework/           # Sparkle 2.10.1 签名自动更新框架
└── Resources/
    ├── *.lproj/                     # 11 种语言本地化资源
    └── Fonts/                       # Instrument Serif 字体（OFL）
```

### 代码模块（`Package.swift`）

- **`Sources/NousBrowser/`**：macOS 主浏览器应用（`BrowserShell`、`SpaceSidebar`、`AddressPalette`、`LibraryView`、`InsightsView`、`Capture/*`、`EyeDropper`、`PictureInPicturePlayer`、`BrowserExtensionStore`、`BrowserPasswordStore`、`BrowserAutomationService`、`BrowserUpdater`）。
- **`Sources/NousAutomation/`**：23 项 MCP 工具的统一目录定义、严格 JSON Schema 校验器与 Unix Socket IPC 协议。
- **`Sources/NousMCP/`**：轻量化独立 stdio 可执行程序（`NousBrowserMCP`），负责连接外部 MCP 客户端与运行中的浏览器。
- **`Engine/nous/` 与 `Engine/patches/`**：自研 Objective-C++/C++ 嵌入层（应用生命周期、标签页、下载、扩展、取色器、画中画、密码保存提示钩子）及幂等 Chromium 源码补丁集（`apply_chromium_patches.py`）。

---

## 从源码构建、测试与打包

构建需要 Apple Silicon macOS 26+ 及包含 **Swift 6.2+** 的 **Xcode**。从零构建 `NousCore.framework` 需要本机 Chromium 源码树与 `depot_tools`，详见 [Docs/Chromium-Build.md](Docs/Chromium-Build.md) 与 [Engine/README.md](Engine/README.md)。

### 构建

```sh
# 完整构建：NousCore 引擎 + Swift + 应用打包
zsh Scripts/build.sh

# 仅修改 Swift 代码时跳过引擎构建（复用 .build/nouscore/sdk/NousCore.framework）
NOUS_SKIP_ENGINE_BUILD=1 zsh Scripts/build.sh

# 启动构建出的应用
open "build/Nous Browser.app"
```

### 测试

```sh
# 运行单元测试（需先通过 Scripts/build-nouscore.sh 生成 NousCore SDK）
zsh Scripts/test.sh
```

需要手动验证登录态保留、下载、全屏与弹窗行为时，可启动本机测试页面服务：

```sh
python3 Tests/Fixtures/browser_test_server.py
```

随后在应用中访问 `http://127.0.0.1:8765/`（以及 `/browser-profile`、`/web-compatibility`、`/downloads`）。

### 打包发行文件

```sh
zsh Scripts/package-release.sh --for-github
```

脚本会在 `dist/` 生成并严格校验 `Nous-Browser-<version>-macOS-arm64.dmg`、`.zip` 与 `SHA256SUMS.txt`。通过 GitHub Actions `Publish Nous Update` 签名并正式发布请参考 [Docs/Updates.md](Docs/Updates.md)。

---

## 致谢与开源许可声明

- 新标签页与资料库标题使用 **Instrument Serif** 字体，随应用打包，采用 SIL Open Font License 许可（[Resources/Fonts/OFL.txt](Resources/Fonts/OFL.txt)）。
- 第三方开源组件许可声明（Chromium、Sparkle、Swift MCP SDK 等）详见 [Resources/ThirdPartyNotices.txt](Resources/ThirdPartyNotices.txt)。
