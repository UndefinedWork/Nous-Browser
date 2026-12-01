<div align="center">

<img src="Resources/AppIcon.png" alt="Nous Browser" width="96" height="96" />

# Nous Browser

**More room for the web.**

A lightweight, native macOS browser crafted with Swift 6, SwiftUI, AppKit, Liquid Glass, SF Symbols, and **NousCore** — a direct Chromium framework embedding modeled after Dia/Arc.

**English** | [简体中文](README.zh-CN.md)

[Download Latest Release](https://github.com/UndefinedWork/Nous-Browser/releases/latest) · [All Releases](https://github.com/UndefinedWork/Nous-Browser/releases) · [Release Notes (1.4.25)](Docs/releases/1.4.25.md) · [MCP Guide](Docs/MCP.md) · [Chromium Build Guide](Docs/Chromium-Build.md)

</div>

---

**Nous Browser** combines macOS 26's native **Liquid Glass** interface with a full **Chromium (`156.0.8078.80`)** engine compiled directly into `NousCore.framework` (`//chrome` + `//nous`, with no CEF layer). Beyond clean, distraction-free browsing with Spaces, Groups, and an adaptive sidebar, it ships with a turnkey **Built-in Video Downloader** (X / Twitter, YouTube, Bilibili, TikTok, Instagram, HLS, and 1,000+ sites), an on-device **Screenshot & Screen Recording Studio** (with local Vision OCR, Spotlight highlight, and Apple Translation image overlays), a native **Liquid Glass Picture-in-Picture player** and **Webpage EyeDropper**, a unified iCloud-synced **Library** with privacy-first **Browsing Insights**, **Chrome Extensions**, and a built-in **MCP server** for local AI agents.

> Current source version: **1.4.27 (Build 83)** · Requires **macOS 26.0+** on **Apple Silicon (`arm64`)**.

## Table of Contents

- [Features at a Glance](#features-at-a-glance)
  - [Spaces, Pins, Groups & Adaptive Sidebar](#spaces-pins-groups--adaptive-sidebar)
  - [Floating Address Palette & Smart Search](#floating-address-palette--smart-search)
  - [Multi-Window, Live Tab Transfer & Popups](#multi-window-live-tab-transfer--popups)
  - [Built-in Video Downloader](#built-in-video-downloader)
  - [Built-in Screenshot Studio (OCR, Spotlight & Translation)](#built-in-screenshot-studio-ocr-spotlight--translation)
  - [Built-in Screen Recorder & Video Editor](#built-in-screen-recorder--video-editor)
  - [Liquid Glass Picture-in-Picture & Webpage EyeDropper](#liquid-glass-picture-in-picture--webpage-eyedropper)
  - [Library, Browsing Insights & iCloud Sync](#library-browsing-insights--icloud-sync)
  - [Downloads & Native Dialogs](#downloads--native-dialogs)
  - [Privacy, Passwords & Persistent Sessions](#privacy-passwords--persistent-sessions)
  - [Chrome Extensions](#chrome-extensions)
  - [AI Agents (MCP Server)](#ai-agents-mcp-server)
  - [Settings, Performance & Localization](#settings-performance--localization)
- [Keyboard Shortcuts](#keyboard-shortcuts)
- [Installation & Updates](#installation--updates)
- [Local Data Storage](#local-data-storage)
- [Architecture](#architecture)
- [Building from Source, Testing & Packaging](#building-from-source-testing--packaging)
- [Acknowledgments & Notices](#acknowledgments--notices)

---

## Features at a Glance

### Spaces, Pins, Groups & Adaptive Sidebar

- **Spaces**: Organize work, reading, and projects into independent Spaces — each with its own pinned items, tab groups, and tabs. Switch Spaces with a two-finger horizontal swipe over the sidebar, the bottom dot strip, `⌥⌘←` / `⌥⌘→`, or the `+` menu. Right-click a Space dot to rename it, choose an SF Symbol or emoji icon, or delete it.
- **Pinned Tabs**: Frequently used sites appear as compact icon tiles at the top of each Space. Pinned tabs are shared across all windows and survive closing all windows. Closing a pinned tab unloads the page while leaving its tile ready in place.
- **Tab Groups**: Create groups with `⌥⌘N` or from the context menu, drag tabs in or out, reorder freely, rename, assign an SF Symbol or emoji icon, or pin an entire group. Collapsed groups still surface their currently active tab and automatically expand when you hover a dragged tab over them. Group expansion state is tracked independently per window.
- **Three-State Sidebar**:
  - **Expanded**: Full resizable list with drag-to-resize handle (double-click the handle to restore default width).
  - **Compact Icon Rail (`⌘/`)**: 60 pt favicon-only strip supporting clicking, drag-reordering, cross-window drag, right-click actions, and Liquid Glass tooltips after a 300 ms hover.
  - **Completely Hidden (`⌘.`)**: Maximizes webpage space and remembers whether the sidebar was expanded or compact when toggled back. Transitions use spring physics and respect macOS Reduce Motion.
- **Unified Navigation & `+` Menu**: Back, Forward, and Reload are combined into a single Liquid Glass control (vertical in compact mode). The `+` **Add New** button opens a native menu for New Tab, New Group, New Window, New Private Window, Spaces, Extensions, Screenshot, Record Screen, **Download Video**, and Settings.
- **Customizable Window Chrome**: Optional traffic-light buttons inside the sidebar (hidden automatically when the sidebar is hidden) and adjustable window corner radius (`0–40 pt`, default `28 pt`; full screen always uses square corners).

### Floating Address Palette & Smart Search

- Press **`⌘L`** to open the centered Liquid Glass address and command palette.
- **Quick Access Grid**: When empty, displays your customizable Quick Access sites (defaulting to Apple, Google, Wikipedia, and ChatGPT; editable and reorderable in **Settings → Quick Access**).
- **Unified Suggestions**: Typing matches across **Open Tabs** (*Switch to Open Tab*), **Bookmarks** (starred), and **Local History** ranked by local visit frequency.
- **9 Search Engines**: Choose between **Google**, **Bing**, **DuckDuckGo**, **Baidu**, **Yahoo!**, **Brave Search**, **Ecosia**, **Qwant**, and **Startpage** in **Settings → Search**.
- **CJK-Friendly Address Parsing**: Chinese punctuation (such as full-width stops) is automatically normalized for bare domain hosts while preserving search queries, paths, and query parameters verbatim.

### Multi-Window, Live Tab Transfer & Popups

- **Live Tab Dragging**: Drag any tab out of the sidebar to open it in a new window, or drop it into another window's sidebar at an exact slot — preserving form inputs, scroll position, and navigation history. Dragged tabs float in an unclipped overlay with spring insertion gaps.
- **Smart Link Opening**: Command-clicking a link or choosing **Open in New Tab** places the new tab directly beneath its opener (or right below the pinned area if opened from a pinned tab). **Open Link in New Window** creates an independent window.
- **Transient Sign-In & Payment Popups**: Pages launched via `window.open()` open in clean, sidebar-free transient popup windows that always show the site hostname in the title bar subtitle for phishing protection and automatically close without cluttering your saved session.
- **Page Tools**: In-page find (`⌘F` / `⌘G` / `⇧⌘G`), per-site zoom (`⌘+` / `⌘−` / `⌘0`), cache-bypassing reload (`⇧⌘R`, preserving cookies and site data), native printing (`⌘P`), copy current URL (`⇧⌘C`), and an isolated IME composition guard for Zoom Slides.

### Built-in Video Downloader

Open the native **`nous://video-downloader`** tab from the sidebar **`+` (Add New) → Download Video** menu or **File → Download Video**. When opened from a video page, Nous automatically offers a one-click **Use Current Tab** chip.

- **Zero-Setup Out of the Box**: Ships with SHA-256 verified standalone `yt-dlp`, `Deno`, and static `FFmpeg` / `FFprobe` bundled inside the app so downloading works immediately on first launch, with a one-click in-app engine updater backed by direct GitHub Releases downloads (no anonymous API rate limits).
- **Wide Platform & Link Support**: Paste links or share text from **X / Twitter** (including `fxtwitter`/`vxtwitter` links), **YouTube**, **Bilibili**, **TikTok**, **Douyin**, **Instagram**, **Xiaohongshu / RedNote**, **Vimeo**, **Twitch**, **Reddit**, **Facebook**, **HLS (`.m3u8`)** streams, direct media URLs, and 1,000+ other sites — automatically unwrapping redirect links and sanitizing filenames within macOS APFS byte limits.
- **Preview Formats, Quality & Clips**: Analyze any link first to inspect thumbnail, duration, orientation, available resolution tiers (`4K`, `1440p`, `1080p`, `720p`, `480p`, `360p`) with estimated file sizes, and multi-video posts or playlists with per-item checkboxes. Choose macOS-compatible **MP4 (H.264/AAC)**, **Original (Best)**, or audio-only **M4A / MP3 / FLAC**; optionally embed subtitles, download a specific time range (`From` – `To` with optional frame-accurate cutting), or record live streams with graceful **Stop & Save**.
- **System Proxy & Native Nous Browser Cookies**: Automatically inherits macOS system proxy settings (HTTP / HTTPS / SOCKS5 with bypass exceptions) and masks proxy URLs in logs. Public links never send cookies by default; for age-gated or sign-in-only videos, retry with domain-scoped temporary cookies exported safely from your active **Nous Browser** session (or Chrome, Safari, Firefox, Edge, Brave, or `cookies.txt`), deleted immediately after download.

### Built-in Screenshot Studio (OCR, Spotlight & Translation)

Trigger screenshots from **any app** with `⌥⇧⌘S` (interactive macOS selection crosshair, `Space` for window capture, `Esc` to cancel) or capture the current webpage with `⌥⇧⌘P`. Captures open directly in a native `nous://screenshot/...` editor tab with non-destructive sidecar edits and 200-step Undo/Redo.

- **Framing & Export**: 10 preset multi-stop gradients, 5 solid colors, or transparent background; adjustable Padding, Corner Radius, Shadow, and Aspect Ratios (`Auto`, `1:1`, `4:3`, `16:9`, `9:16`); zoomable canvas (`⌘+` / `⌘−` / `⌘0`); one-click **Copy** (PNG + TIFF), **Save…** (PNG), **Share**, and **Show Original in Finder**.
- **Annotation Tools**: Select/Move (`V`), tapered Arrow (`A`), Rectangle (`R`), Ellipse (`O`), Line (`L`), smoothed Freehand Pen (`P`), numbered Step badges (`N`), Mosaic Pixelate (`B`), inline Text (`T`), and non-destructive Crop (`C`). Hold `Shift` to constrain lines to 45° increments or draw squares/circles.
- **Spotlight Region Highlight (`S`)**: Focus viewers on one or more regions while dimming the rest of the screenshot under a single unified even-odd mask (no double-darkening when adding multiple spotlights), with **Light (35%)**, **Medium (55%)**, and **Dark (75%)** backdrop dimming presets and a crisp luminous border.
- **Adaptive Highlighter (`H`)**: Samples the underlying pixel luminance inside each highlight stroke — using `.multiply` blending on light backgrounds and `.screen` blending with a deepened tint on dark backgrounds so highlighted text stays legible in both Light and Dark Mode screenshots.
- **Local On-Device OCR (`X` — Recognize Text)**:
  - Powered 100% locally by **Apple Vision** (`VNRecognizeTextRequest`, `.accurate` recognition level).
  - Tall screenshots (`> 2560 px`) are automatically processed in overlapping `2048 px` horizontal bands with seam deduplication so small text stays crisp; pure-Latin screenshots automatically run a Latin pass to preserve exact ASCII punctuation and casing.
  - Click individual lines or drag a marquee (`Shift`-drag to add) to select any subset of text, press `⌘A` to select all, or press `⌘C` / click the floating Liquid Glass bar (**Copy Selected**, **Copy All**, **Translate**).
- **Local On-Device Screenshot Translation & Annotated Images**:
  - Powered locally by **Apple's `Translation` framework**, **`NaturalLanguage`**, and **ICU** (instant Simplified ↔ Traditional Chinese conversion without downloading language packs).
  - Smart filtering automatically skips URLs, file paths, code identifiers, and numeric metrics, while batching short UI labels for cleaner context. When an offline language pair is not yet installed, Nous automatically triggers macOS's native language pack download sheet.
  - Supports **11 preset target languages** plus **Automatic** target selection (foreign text → your primary language; primary-language text → your secondary language).
  - Two non-destructive visual modes exported directly into PNGs and clipboard copies:
    - **Replace**: Samples border background color and contrasting foreground ink to seamlessly replace text in place.
    - **Annotate**: Keeps original text visible with subtle accent framing and renders adaptive high-contrast bilingual callout cards beside each block.
  - Hold **`Option`** at any time to peek at the original untranslated screenshot; copy all translated text or toggle visibility with one click.

### Built-in Screen Recorder & Video Editor

Trigger screen recording from **any app** with `⌥⇧⌘R` (using Carbon global hotkeys — **no Accessibility permission required**).

- **Capture Setup**: Dims everything outside the selected display, custom region, or window (`Space` toggles window vs. area selection). Choose **Microphone**, **System Audio**, and a **Camera Bubble** (built-in, Continuity Camera, or external cameras) from the floating Liquid Glass setup bar.
- **Non-Destructive Video Editor (`nous://recording/...`)**:
  - **Auto-Zoom on Clicks**: Automatically generates smooth zoom segments following your recorded mouse clicks, with full timeline controls to add, adjust, or remove zooms.
  - **Smoothed Cursor & Click Ripples**: Renders a smooth interpolated cursor and configurable click ripple effects.
  - **Framing & Trimming**: Apply the same gradient/solid backgrounds, padding, corner radius, shadow, and aspect ratios as screenshots; trim start/end on a filmstrip timeline; export via the same GPU-accelerated Core Image compositor used for live preview.

### Liquid Glass Picture-in-Picture & Webpage EyeDropper

- **Liquid Glass Picture-in-Picture**: Videos popped out into Picture-in-Picture render in a rounded floating window topped with a non-activating Liquid Glass control overlay (hover to reveal, auto-fades during playback) featuring **Play/Pause**, **Back 10s / Forward 10s**, a scrubbable progress bar, **Back to Page**, and **Close**.
- **Liquid Glass Webpage EyeDropper**: Replaces Chromium's default eyedropper with a native SwiftUI/AppKit color magnifier for the web `EyeDropper` API (`NBEyeDropper`). Tracks smoothly across multiple displays, shows live **sRGB Hex** and **RGB** values, supports **scroll-wheel zoom** (`7×7`–`19×19` pixel grid) and **arrow-key 1px fine nudging**, and samples webpage pixels directly even without Screen Recording permission.

### Library, Browsing Insights & iCloud Sync

Open the unified native Library tab with **`⇧⌘L`** (`nous://library`), featuring a centered Liquid Glass pill navigation bar, inline search, and **9 sections**:

| Section | Shortcut | Description |
| --- | --- | --- |
| **All** | `⇧⌘L` | Overview of recent captures, bookmarks, and activity |
| **History** | `⌘Y` | Searchable local browsing history (bookmarked items starred) |
| **Bookmarks** | `⌥⌘B` | Manage bookmarks toggled with `⌘D` |
| **Downloads** | `⇧⌘J` | Live progress indicator, open/reveal in Finder, clear finished |
| **Screenshots** | — | Browse, reopen in Screenshot Editor, rename, or move to Trash |
| **Recordings** | — | Browse, reopen in Video Editor, rename, or move to Trash |
| **Extensions** | — | Installed Chrome extensions and quick link to Chrome Web Store |
| **Insights** | — | Local-only browsing time and focus analytics |
| **Updates** | — | Release notes, manual update check, and one-click install |

- **iCloud Drive Sync**: Captures, bookmarks, history, and download records sync through iCloud Drive (`Nous Browser/`) when iCloud Drive is enabled, falling back cleanly to local storage otherwise.
- **Privacy-First Browsing Insights**: Screen-Time-style analytics recorded **strictly on this Mac (never synced)**. Only site domains are stored (never full URLs or page titles), retained for up to 400 days. View **Day / Week / Month** summaries with period-over-period comparisons, **Top Sites**, **Time per Space**, an hourly **When You Browse** heatmap, **Focus** metrics (average & longest focus stretches), **Sessions**, **Searches**, **Tabs Opened**, and **Tab / Space / Site switches**. Pause or clear anytime.

### Downloads & Native Dialogs

- **Application-Owned Downloads**: Chromium's `ChromeDownloadManagerDelegate` handles Safe Browsing checks and filenames while Nous coordinates a native `NSSavePanel` queue. Active downloads continue cleanly even if you close the source tab, show live progress in **Library → Downloads**, and prompt before quitting if transfers are still running.
- **Native System Integration**: Tab-modal JavaScript dialogs, HTTP authentication sheets, website permission prompts (camera, microphone, location, clipboard, MIDI, local network, etc.), native file choosers, and confirmation dialogs before handing external protocols (`mailto:`, custom app schemes) to other macOS apps.

### Privacy, Passwords & Persistent Sessions

- **Private Browsing (`⇧⌘N`)**: Opens a dark-appearance Private Window with an isolated session. Browsing history is never saved, and all site data is discarded when the last private window closes.
- **Native Save & Update Password Prompts**: Signing in on websites presents a native macOS sheet (**Save**, **Update**, **Not Now**, **Never for This Site**) backed directly by Chromium's password store (`Login Data`), so credentials are remembered and autofilled automatically.
- **Encrypted Password Vault & CSV Import (`⇧⌘P`)**:
  - Import exported CSV files from **Apple Passwords** or **Chrome** via **Settings → Passwords → Import Passwords…**.
  - Stored in an **AES-GCM encrypted vault** (`Passwords.vault`) requiring **Touch ID or Mac login password** verification before every import or autofill.
  - Press **`⇧⌘P`** on an HTTPS sign-in page to unlock and fill matching credentials. Matching strictly checks scheme, host, and port; passwords are never written to logs, tab files, or the clipboard, and forms are never auto-submitted.
- **Persistent Logins Across Updates**: Website cookies, sessions, and saved passwords survive browser updates without triggering macOS keychain password loops.

### Chrome Extensions

- Powered by Chromium's extension runtime and connected to the **Chrome Web Store**.
- Open **Library → Extensions** or the sidebar `+` **→ Extensions** menu to visit Chrome Web Store, launch extension popups or options pages, toggle extensions on/off, or uninstall them with native confirmation sheets.
- *Compatibility note*: Extensions that rely on Chrome's native `TabStripModel` window/tab-strip UI APIs or Chrome Side Panel currently have compatibility limitations.

### AI Agents (MCP Server)

Nous Browser includes a built-in **Model Context Protocol (MCP)** stdio server (`NousBrowserMCP`, built with the official Swift MCP SDK `0.12.1`) — **disabled by default**, requiring **no Node.js or Python**, and communicating solely over a per-user local Unix socket (no LAN or public HTTP ports).

- **One-Click Setup (`Settings → AI Agents (MCP)`)**:
  - One-click **Add** buttons for **Codex / ChatGPT** (`~/.codex/config.toml`) and **Claude Desktop** (`claude_desktop_config.json`).
  - One-click **Copy Command** for **Claude Code**.
  - Expandable JSON configuration for any other local MCP stdio client.
  - Auto-launches Nous Browser when a configured agent connects, and displays recent agent activity in Settings.
- **23 Exposed Tools**:
  - **Windows & Tabs**: `browser_list_windows`, `browser_list_tabs`, `browser_new_window`, `browser_new_tab`, `browser_select_tab`, `browser_close_tab`
  - **Navigation & Reading**: `browser_navigate`, `browser_back`, `browser_forward`, `browser_reload`, `browser_snapshot` (up to 50,000 chars and 300 visible interactive elements; password fields excluded), `browser_screenshot` (PNG up to 2,000 px wide)
  - **Interaction**: `browser_click`, `browser_fill` (blocks password and file inputs), `browser_press_key`, `browser_scroll`
  - **Spaces, Groups & Layout**: `browser_get_layout`, `browser_apply_layout` (declarative, idempotent Spaces/Groups/Pins/Tabs builder), `browser_space`, `browser_delete_space`, `browser_group`, `browser_close_group`, `browser_tab`

See [Docs/MCP.md](Docs/MCP.md) for full configuration details, safety boundaries, and troubleshooting.

### Settings, Performance & Localization

Press **`⌘,`** to open the Safari-style multi-pane Settings window with **8 panes**:

1. **Search**: Choose default search engine (9 engines).
2. **Default Browser**: Check status and set Nous Browser as your macOS default HTTP/HTTPS browser.
3. **Quick Access**: Add, edit, reorder, remove, or restore default `⌘L` Quick Access websites.
4. **Passwords**: Import CSV passwords from Apple Passwords or Chrome.
5. **Appearance**: Follow System / Light / Dark mode (live switching without reloading pages), toggle sidebar traffic-light buttons, and customize window corner radius (`0–40 pt`).
6. **Capture**: Record custom shortcuts for Take Screenshot, Record Screen, and Capture Page with conflict detection.
7. **Performance**: Configure Chromium **Memory Saver** (**Off**, **Moderate**, **Balanced**, **Maximum**) and manage an **Always active** domain exclusion list (subdomains included).
8. **AI Agents (MCP)**: Enable/disable local MCP access, one-click client setup, and recent agent activity.

**11 Built-in Languages** (automatically follows macOS or per-app language settings, falling back to English):
English · 简体中文 · 繁體中文 · 日本語 · 한국어 · Deutsch · Français · Español · Português (Brasil) · Italiano · Русский.

---

## Keyboard Shortcuts

You can also view shortcuts anytime inside the app via **Help → Keyboard Shortcuts** (see [Docs/KeyboardShortcuts.md](Docs/KeyboardShortcuts.md)).

### Browser & Navigation

| Shortcut | Action |
| --- | --- |
| `⌘ L` | Open / close floating Address & Search Palette |
| `⌘ T` | New tab |
| `⌘ N` / `⇧ ⌘ N` | New window / New private window |
| `⌘ W` / `⇧ ⌘ W` | Close tab (closes window on last tab) / Close window |
| `⇧ ⌘ T` | Reopen recently closed tab |
| `⌘ ,` | Open Settings |
| `⌘ /` | Toggle Expanded Sidebar ↔ Compact Icon Rail |
| `⌘ .` | Hide / show Sidebar (restores previous state) |
| `⌥ ⌘ ←` / `⌥ ⌘ →` | Previous / Next Space |
| `⌥ ⌘ N` | New tab group |
| `⇧ ⌘ ]` / `⇧ ⌘ [` (or `⌃ Tab` / `⌃ ⇧ Tab`) | Next / Previous tab |
| `⌘ 1`–`8` / `⌘ 9` | Select tab by position / Select last tab |
| `⌘ [` or `⌘ ←` / `⌘ ]` or `⌘ →` | Back / Forward (text editing keeps `⌘←` / `⌘→`) |
| `⌘ R` / `⇧ ⌘ R` | Reload / Reload without cache |
| `Esc` | Dismiss palette or Find bar, otherwise Stop Loading |
| `⌘ F` / `⌘ G` / `⇧ ⌘ G` | Find on page / Next match / Previous match |
| `⌘ +` (`⌘ =`) / `⌘ −` / `⌘ 0` | Zoom in / Zoom out / Actual size (100%) |
| `⌃ ⌘ F` | Enter / exit Full Screen |
| `⌘ P` | Print page |
| `⇧ ⌘ C` | Copy current page link |
| `⇧ ⌘ P` | Unlock and fill saved password |
| `⌘ D` | Add / remove bookmark |
| `⇧ ⌘ L` / `⌘ Y` / `⇧ ⌘ J` / `⌥ ⌘ B` | Open Library / History / Downloads / Bookmarks |
| `⌥ ⇧ ⌘ S` / `⌥ ⇧ ⌘ R` / `⌥ ⇧ ⌘ P` | Take Screenshot (global) / Record Screen (global) / Capture Page (customizable) |

### Screenshot Editor Shortcuts

| Shortcut | Action |
| --- | --- |
| `V` / `A` / `R` / `O` / `L` / `P` | Select / Arrow / Rectangle / Ellipse / Line / Pen |
| `H` / `S` | Adaptive Highlight / Spotlight Region Highlight |
| `T` / `N` / `B` / `C` | Text / Step Number / Pixelate / Crop |
| `X` | Recognize Text (On-Device OCR) |
| `Hold ⌥ (Option)` | Peek at original untranslated screenshot |
| `⌘ A` / `⌘ C` (in OCR mode) | Select all recognized lines / Copy selected or all text |
| `⌘ C` / `⌘ S` | Copy rendered PNG / Save PNG As… |
| `⌘ Z` / `⇧ ⌘ Z` | Undo / Redo |
| `⌘ +` / `⌘ −` / `⌘ 0` | Canvas zoom in / out / fit |

---

## Installation & Updates

### System Requirements

- **macOS 26.0 or later**
- **Apple Silicon (`arm64`)** Mac (no Intel build is distributed)

### Install from Release DMG

1. Download the latest `.dmg` from [GitHub Releases](https://github.com/UndefinedWork/Nous-Browser/releases/latest).
2. Open the disk image and drag **Nous Browser.app** into **Applications**.
3. Launch Nous Browser from Applications and eject the disk image.
4. *(Optional)* Set as your default browser in **Settings → Default Browser**.

### Automatic Updates (Sparkle)

GitHub releases ship with **Sparkle `2.10.1`** and EdDSA-signed update feeds and archives:

- Checks automatically every 4 hours (never downloads or restarts without your confirmation).
- Check manually anytime via **Nous Browser → Check for Updates…** or **Library → Updates**.
- See [Docs/Updates.md](Docs/Updates.md) for signing, verification, and release publishing details.

---

## Local Data Storage

Removing the `.app` bundle does **not** automatically delete your user data.

| Data | Location |
| --- | --- |
| Windows, tabs, and groups | `~/Library/Application Support/Nous Browser/session*.json`, `session-windows/` |
| Shared Spaces and pinned items | `~/Library/Application Support/Nous Browser/session-spaces.json` |
| Local history & address suggestions | `~/Library/Application Support/Nous Browser/history.json` |
| Browsing Insights (local only) | `~/Library/Application Support/Nous Browser/insights.json` |
| Library (bookmarks, screenshots, recordings, edits) | iCloud Drive `Nous Browser/` (or `~/Library/Application Support/Nous Browser/Library/` when iCloud Drive is off) |
| Chromium profile (cookies, storage, extensions, saved passwords) | `~/Library/Application Support/Nous Browser/Chromium/Local/GitHub/` |
| Local storage encryption key | `~/Library/Application Support/Nous Browser/Secrets/storage.key` |
| Imported encrypted password vault | `~/Library/Application Support/Nous Browser/Passwords.vault` |
| Favicon cache | `~/Library/Caches/Nous Browser/Favicons/` |
| MCP local Unix socket | `~/.local/share/NousBrowser/automation/bridge.sock` |
| Preferences & capture shortcuts | macOS `UserDefaults` (`com.cellier.nous-browser`) |

---

## Architecture

Nous Browser uses a **Dia/Arc-style direct Chromium embedding** rather than CEF ([Engine/README.md](Engine/README.md), [Docs/Dia-Architecture-Research.md](Docs/Dia-Architecture-Research.md)):

```text
Nous Browser.app/Contents/
├── MacOS/
│   ├── NousBrowser                  # Swift 6 (AppKit + SwiftUI + Liquid Glass), links NousCore
│   └── NousBrowserMCP               # Standalone MCP stdio bridge (Swift MCP SDK 0.12.1)
├── Frameworks/
│   ├── NousCore.framework/          # Chromium 156.0.8078.80 //chrome + //nous ObjC/C++ bridge
│   │   └── Versions/156.0.8078.80/
│   │       ├── NousCore             # Framework binary (exported Clang module)
│   │       ├── Helpers/             # Chromium Renderer, GPU, Alerts, Utility helpers
│   │       └── Resources/ Libraries/
│   └── Sparkle.framework/           # Sparkle 2.10.1 signed auto-updater
└── Resources/
    ├── *.lproj/                     # 11 localizations
    └── Fonts/                       # Instrument Serif (OFL)
```

### Swift Targets (`Package.swift`)

- **`Sources/NousBrowser/`**: Main macOS browser application (`BrowserShell`, `SpaceSidebar`, `AddressPalette`, `LibraryView`, `InsightsView`, `Capture/*`, `EyeDropper`, `PictureInPicturePlayer`, `BrowserExtensionStore`, `BrowserPasswordStore`, `BrowserAutomationService`, `BrowserUpdater`).
- **`Sources/NousAutomation/`**: Shared typed MCP tool catalog (23 tools), strict JSON schema validator, and Unix-socket IPC protocol.
- **`Sources/NousMCP/`**: Lightweight standalone stdio executable (`NousBrowserMCP`) bridging MCP clients to the running browser.
- **`Engine/nous/` & `Engine/patches/`**: Custom Objective-C++/C++ embedding layer (`NousBrowserApplication`, `NBChromiumView`, downloads, extensions, eyedropper, Picture-in-Picture, password save prompt hook) plus idempotent Chromium patches (`apply_chromium_patches.py`).

---

## Building from Source, Testing & Packaging

Building requires **Xcode** with **Swift 6.2+** on Apple Silicon macOS 26+. Building `NousCore.framework` from scratch requires a local Chromium source tree and `depot_tools` — see [Docs/Chromium-Build.md](Docs/Chromium-Build.md) and [Engine/README.md](Engine/README.md).

### Build

```sh
# Full build: NousCore engine + Swift + app bundle
zsh Scripts/build.sh

# Swift-only build (reuses prebuilt .build/nouscore/sdk/NousCore.framework)
NOUS_SKIP_ENGINE_BUILD=1 zsh Scripts/build.sh

# Launch the built app
open "build/Nous Browser.app"
```

### Test

```sh
# Run unit tests (requires NousCore SDK from Scripts/build-nouscore.sh)
zsh Scripts/test.sh
```

For manual QA of sessions, logins, downloads, full screen, and popups, run the local test fixture server:

```sh
python3 Tests/Fixtures/browser_test_server.py
```

Then visit `http://127.0.0.1:8765/` (plus `/browser-profile`, `/web-compatibility`, and `/downloads`) in Nous Browser.

### Package a Release

```sh
zsh Scripts/package-release.sh --for-github
```

Produces and verifies `Nous-Browser-<version>-macOS-arm64.dmg`, `.zip`, and `SHA256SUMS.txt` under `dist/`. Follow [Docs/Updates.md](Docs/Updates.md) to publish via the GitHub Actions `Publish Nous Update` workflow.

---

## Acknowledgments & Notices

- New tab and Library display headings use **Instrument Serif**, bundled under the SIL Open Font License ([Resources/Fonts/OFL.txt](Resources/Fonts/OFL.txt)).
- Open-source and third-party license notices (Chromium, Sparkle, Swift MCP SDK, and bundled components) are included in [Resources/ThirdPartyNotices.txt](Resources/ThirdPartyNotices.txt).
