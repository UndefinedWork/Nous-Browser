#!/usr/bin/env python3
"""
Customizes the upstream OpenPencil source tree for embedding inside Nous Browser:
  1. Injects Nous Browser's loopback WebSocket automation bridge (nous-bridge.ts)
  2. Strips collaboration / P2P rooms / voice calls / telemetry / donation / cloud UI
  3. Removes all OpenPencil logos, icons, and product names in favor of Nous Design
  4. Applies Nous Browser's macOS 26 Liquid Glass visual harmony theme (nous-theme.css)

All transformations are idempotent so repeated builds produce identical output.
"""

from pathlib import Path
import re
import shutil
import sys


def replace_once(text: str, old: str, new: str, *, allow_missing: bool = False) -> str:
    if old not in text:
        if allow_missing:
            return text
        raise AssertionError(f"Expected snippet not found:\n{old[:200]}")
    return text.replace(old, new, 1)


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("Usage: apply-nous-studio.py <open-pencil-src-dir> <bridge-resources-dir>")

    src = Path(sys.argv[1]).resolve()
    res = Path(sys.argv[2]).resolve()

    # 1. Copy Nous automation bridge & Liquid Glass theme stylesheet
    shutil.copyfile(res / "nous-bridge.ts", src / "src/app/automation/nous-bridge.ts")
    shutil.copyfile(res / "nous-theme.css", src / "src/nous-theme.css")

    app_css = src / "src/app.css"
    css_text = app_css.read_text(encoding="utf-8")
    if "@import './nous-theme.css';" not in css_text:
        css_text = css_text.replace(
            "@import '../packages/theme/src/tokens.css';",
            "@import '../packages/theme/src/tokens.css';\n@import './nous-theme.css';",
            1,
        )
        app_css.write_text(css_text, encoding="utf-8")

    # 2. Replace BrandMark.vue with clean inline Nous Design geometric mark (no OpenPencil logo)
    brand_mark = src / "src/components/brand/BrandMark.vue"
    brand_mark.write_text(
        """<script setup lang="ts">
import { tv } from 'tailwind-variants'

import brandMarkTheme from '@/theme/brand'

import type { BrandMarkProps } from './types'

const brandMark = tv(brandMarkTheme)

const { decorative = false, class: className } = defineProps<BrandMarkProps>()
</script>

<template>
  <svg
    viewBox="0 0 24 24"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    :class="brandMark({ class: className })"
    :aria-hidden="decorative || undefined"
    :aria-label="decorative ? undefined : 'Nous Design'"
    role="img"
  >
    <rect
      x="3"
      y="3"
      width="11"
      height="11"
      rx="3"
      stroke="currentColor"
      stroke-width="1.8"
    />
    <circle
      cx="15"
      cy="15"
      r="6"
      fill="var(--color-accent)"
      fill-opacity="0.18"
      stroke="var(--color-accent)"
      stroke-width="1.8"
    />
  </svg>
</template>
""",
        encoding="utf-8",
    )

    # 3. Clean boot splash (no OpenPencil SVG icon; exact Nous Browser light/dark backing)
    splash_css = src / "src/splash/style.css"
    splash_css.write_text(
        """:root {
  --loader-bg: #161618;
  --loader-fg: 245, 245, 247;
}
@media (prefers-color-scheme: light) {
  :root {
    --loader-bg: #f2f2f5;
    --loader-fg: 29, 29, 31;
  }
}
html[data-theme='dark'] {
  --loader-bg: #161618;
  --loader-fg: 245, 245, 247;
}
html[data-theme='light'] {
  --loader-bg: #f2f2f5;
  --loader-fg: 29, 29, 31;
}
body {
  margin: 0;
  background: var(--loader-bg);
}
#boot-splash {
  position: fixed;
  inset: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  z-index: 9999;
  color: rgb(var(--loader-fg));
  background: var(--loader-bg);
}
#app:not(:empty) ~ #boot-splash {
  display: none;
}
html:has(#app:empty) {
  overscroll-behavior-x: none;
}
#boot-splash::before {
  content: '';
  width: 34px;
  height: 34px;
  opacity: 0.72;
  background: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none'%3E%3Crect x='3' y='3' width='11' height='11' rx='3' stroke='%238e8e93' stroke-width='1.8'/%3E%3Ccircle cx='15' cy='15' r='6' fill='%23007aff' fill-opacity='0.22' stroke='%23007aff' stroke-width='1.8'/%3E%3C/svg%3E") center / contain no-repeat;
}
#boot-splash .bar {
  position: absolute;
  bottom: 50%;
  left: 50%;
  transform: translate(-50%, 36px);
  width: 96px;
  height: 2px;
  background: rgba(var(--loader-fg), 0.1);
  border-radius: 999px;
  overflow: hidden;
}
#boot-splash .bar::after {
  content: '';
  display: block;
  height: 100%;
  width: 40%;
  background: rgba(var(--loader-fg), 0.3);
  border-radius: 999px;
  animation: slide 1s ease-in-out infinite;
}
@keyframes slide {
  0% { transform: translateX(-100%); }
  100% { transform: translateX(350%); }
}
@media (prefers-reduced-motion: reduce) {
  #boot-splash .bar::after {
    animation: none;
  }
}
""",
        encoding="utf-8",
    )

    # 4. Update index.html title & inline geometric favicon (no OpenPencil favicon/title)
    index_html = src / "index.html"
    idx_text = index_html.read_text(encoding="utf-8")
    idx_text = re.sub(r"<title>.*?</title>", "<title>Nous Design</title>", idx_text)
    idx_text = re.sub(
        r'\s*<link rel="(?:icon|apple-touch-icon)"[^>]*>\n?',
        "\n",
        idx_text,
    )
    inline_icon = (
        '    <link rel="icon" type="image/svg+xml" href="data:image/svg+xml,'
        "%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none'%3E"
        "%3Crect x='3' y='3' width='11' height='11' rx='3' stroke='%231d1d1f' stroke-width='1.8'/%3E"
        "%3Ccircle cx='15' cy='15' r='6' fill='%23007aff' fill-opacity='0.22' stroke='%23007aff' stroke-width='1.8'/%3E"
        '%3C/svg%3E" />\n'
    )
    if "data:image/svg+xml" not in idx_text:
        idx_text = idx_text.replace('<meta charset="UTF-8" />\n', '<meta charset="UTF-8" />\n' + inline_icon, 1)
    idx_text = idx_text.replace('content="#1e1e1e"', 'content="#161618"')
    index_html.write_text(idx_text, encoding="utf-8")

    # 5. Update App.vue titleTemplate
    app_vue = src / "src/App.vue"
    app_text = app_vue.read_text(encoding="utf-8")
    app_text = app_text.replace("`${title} — OpenPencil` : 'OpenPencil'", "`${title} — Nous Design` : 'Nous Design'")
    app_vue.write_text(app_text, encoding="utf-8")

    # 6. Patch WorkspaceView.vue: wire startNousBridge and disable telemetry/campaigns/room links
    ws_vue = src / "src/views/WorkspaceView.vue"
    ws_text = ws_vue.read_text(encoding="utf-8")
    if "import { startNousBridge } from '@/app/automation/nous-bridge'" not in ws_text:
        ws_text = replace_once(
            ws_text,
            "import { startWebMCP } from '@/app/automation/webmcp/runtime'",
            "import { startWebMCP } from '@/app/automation/webmcp/runtime'\nimport { startNousBridge } from '@/app/automation/nous-bridge'",
        )
    if "let stopNousBridge: (() => void) | undefined" not in ws_text:
        ws_text = replace_once(
            ws_text,
            "let stopWebMCP: (() => void) | undefined",
            "let stopWebMCP: (() => void) | undefined\nlet stopNousBridge: (() => void) | undefined",
        )
    if "stopNousBridge = startNousBridge(getActiveStore)" not in ws_text:
        ws_text = replace_once(
            ws_text,
            "  stopWebMCP = startWebMCP(getActiveStore)",
            "  stopWebMCP = startWebMCP(getActiveStore)\n  stopNousBridge = startNousBridge(getActiveStore)",
        )
    if "stopNousBridge?.()" not in ws_text:
        ws_text = replace_once(
            ws_text,
            "  stopWebMCP?.()",
            "  stopWebMCP?.()\n  stopNousBridge?.()",
        )
    # Disable telemetry / donation campaign prompts / first-run AI modal nag
    ws_text = ws_text.replace("offerUsageStatsPrompt('welcome')", "void 0")
    ws_text = ws_text.replace("offerUsageStatsPrompt('prompt')", "void 0")
    ws_text = ws_text.replace("if (showsCampaigns && !usageStatsPrompt.value) void offerCampaignPrompt()", "void 0")
    ws_text = ws_text.replace("const sharingStarted = startSharing()", "const sharingStarted = Promise.resolve()")
    ws_text = ws_text.replace("startCampaignClock()", "void 0")
    ws_vue.write_text(ws_text, encoding="utf-8")

    # 7. Strip Collaboration, VoiceCall, Cloud, Telemetry, Campaigns, Updates from EditorLayout.vue
    layout_vue = src / "src/views/EditorLayout.vue"
    layout_text = layout_vue.read_text(encoding="utf-8")
    for tag in [
        "  <CloudHosts />\n",
        "  <UsageStatsPrompt />\n",
        "  <CampaignPromptHost />\n",
        "  <ReportDialogHost />\n",
        "  <VoiceCallAudio />\n",
    ]:
        layout_text = layout_text.replace(tag, "")
    layout_text = layout_text.replace("void offerCrashReports()", "void 0")
    layout_text = layout_text.replace("void scheduleStartupUpdateCheck(updates)", "void 0")
    layout_vue.write_text(layout_text, encoding="utf-8")

    # 8. Strip CollabPanel & ActiveRoomOverlay from EditorWorkspace.vue (clean solo right header)
    ew_vue = src / "src/components/editor/EditorWorkspace.vue"
    ew_text = ew_vue.read_text(encoding="utf-8")
    ew_text = ew_text.replace(
        '<div class="flex shrink-0 items-center gap-1 border-b border-border px-1.5 py-1.5">\n          <CollabPanel class="min-w-0 flex-1" />',
        '<div class="flex shrink-0 items-center justify-end gap-1 border-b border-border px-2 py-1.5">',
    )
    ew_text = ew_text.replace("            <ActiveRoomOverlay />\n", "")
    ew_text = ew_text.replace("      <ActiveRoomOverlay />\n", "")
    ew_text = ew_text.replace('v-if="roomPending"', 'v-if="false"')
    ew_vue.write_text(ew_text, encoding="utf-8")

    # 9. Strip HomeJoinRoom from HomeSearchActions.vue
    home_actions = src / "src/components/home/search/HomeSearchActions.vue"
    ha_text = home_actions.read_text(encoding="utf-8")
    ha_text = ha_text.replace('      <HomeJoinRoom compact :size="isTouch ? \'lg\' : \'md\'" />\n', "")
    ha_text = ha_text.replace(
        '      <div class="col-span-2 grid md:contents">\n        <HomeJoinRoom :size="isTouch ? \'lg\' : \'md\'" />\n      </div>\n',
        "",
    )
    home_actions.write_text(ha_text, encoding="utf-8")

    # 10. Strip CollaborationNameSection, UpdatesSettingsSection, SupportSettingsSection from GeneralSettingsPanel.vue
    gen_settings = src / "src/components/settings/general/GeneralSettingsPanel.vue"
    gs_text = gen_settings.read_text(encoding="utf-8")
    for tag in [
        "    <CollaborationNameSection />\n",
        "    <UpdatesSettingsSection />\n",
        "    <SupportSettingsSection />\n",
    ]:
        gs_text = gs_text.replace(tag, "")
    gen_settings.write_text(gs_text, encoding="utf-8")

    # 11. Trim standalone/telemetry/cloud/mcp tabs from SettingsDialog.vue
    #     (MCP for Claude/Codex/Antigravity/Gemini is managed natively in Nous Browser Settings)
    settings_dialog = src / "src/components/settings/SettingsDialog.vue"
    sd_text = settings_dialog.read_text(encoding="utf-8")
    sd_text = sd_text.replace(
        "      { value: 'mcp', label: settings.value.mcp, icon: IconPlug },\n",
        "",
    )
    sd_text = re.sub(
        r",\s*\{\s*label:\s*settings\.value\.groupDataAndPrivacy,\s*sections:\s*\[.*?\]\s*\}",
        "",
        sd_text,
        flags=re.DOTALL,
    )
    settings_dialog.write_text(sd_text, encoding="utf-8")

    # 12. Clean Help & App menu schemas (remove OpenPencil external links, Discord, GitHub, Donate)
    help_schema = src / "src/app/shell/menu/schema/help.ts"
    help_schema.write_text(
        """import type { AppMenuActionItem, AppMenuGroupSchema } from './types'

export const CHECK_UPDATES_MENU_ITEM = {
  id: 'check-updates',
  label: 'Check for Updates…'
} satisfies AppMenuActionItem

export const HELP_MENU: AppMenuGroupSchema = {
  label: 'Help',
  items: [
    {
      id: 'help-shortcuts',
      label: 'Keyboard Shortcuts',
      handler: 'shell',
      palette: { keywords: ['hotkeys', 'keys', 'shortcuts'] }
    },
    { id: 'open-tour', label: 'Open the Tour', handler: 'shell' }
  ]
}
""",
        encoding="utf-8",
    )

    menu_index = src / "src/app/shell/menu/schema/index.ts"
    if menu_index.exists():
        mi_text = menu_index.read_text(encoding="utf-8")
        mi_text = mi_text.replace("About OpenPencil", "About Nous Design")
        mi_text = mi_text.replace("Quit OpenPencil", "Close Nous Design")
        menu_index.write_text(mi_text, encoding="utf-8")

    # 13. Upgrade overlay surface to translucent Liquid Glass matching Nous Browser
    overlay_ts = src / "src/theme/overlay.ts"
    overlay_ts.write_text(
        """export const floatingSurface =
  'rounded-xl bg-[var(--nous-glass-bg)] text-surface backdrop-blur-xl shadow-[0_0_0_0.5px_var(--nous-glass-border),0_12px_32px_rgb(0_0_0/0.18)] dark:shadow-[0_0_0_0.5px_var(--nous-glass-border),0_14px_36px_rgb(0_0_0/0.46)]'

export const tooltipSurface =
  'rounded-lg bg-[var(--nous-glass-bg)] text-surface backdrop-blur-xl shadow-[0_0_0_0.5px_var(--nous-glass-border),0_6px_18px_rgb(0_0_0/0.16)]'
""",
        encoding="utf-8",
    )

    # 14. Replace all user-facing "OpenPencil" string values in i18n catalogs & editor UI files
    #     (preserving JS/JSON object property keys like `updateOpenPencil:` and `supportOpenPencil:`).
    import json

    def scrub_value(value):
        if isinstance(value, str):
            return value.replace("OpenPencil Cloud", "Nous Design").replace("OpenPencil", "Nous Design")
        if isinstance(value, dict):
            return {k: scrub_value(v) for k, v in value.items()}
        if isinstance(value, list):
            return [scrub_value(v) for v in value]
        return value

    json_targets = list((src / "src/app/i18n").rglob("*.json"))
    json_targets += list((src / "packages/vue/src/i18n").rglob("*.json"))
    for path in json_targets:
        raw = path.read_text(encoding="utf-8")
        if "OpenPencil" in raw:
            parsed = json.loads(raw)
            updated = json.dumps(scrub_value(parsed), indent=2, ensure_ascii=False) + "\n"
            path.write_text(updated, encoding="utf-8")

    ts_targets = list((src / "src/app/i18n").rglob("*.ts"))
    ts_targets += list((src / "packages/vue/src/i18n").rglob("*.ts"))
    for extra in [
        src / "src/components/code-editor/extensions.ts",
        src / "src/components/settings/ai-setup/AISetupFlow.vue",
    ]:
        if extra.exists():
            ts_targets.append(extra)

    # Match OpenPencil only when not part of an identifier (e.g. updateOpenPencil / supportOpenPencil).
    ts_pattern = re.compile(r"(?<![A-Za-z0-9_$])OpenPencil(?:\s+Cloud)?(?![A-Za-z0-9_$])")
    for path in ts_targets:
        content = path.read_text(encoding="utf-8")
        if "OpenPencil" in content:
            updated = ts_pattern.sub("Nous Design", content)
            if updated != content:
                path.write_text(updated, encoding="utf-8")

    # Hide MobileHud presence/collab trigger if present
    mobile_hud = src / "src/components/MobileHud/MobileHud.vue"
    if mobile_hud.exists():
        mh_text = mobile_hud.read_text(encoding="utf-8")
        mh_text = re.sub(r"<MobilePresencePopover\b[^>]*/>", "", mh_text)
        mobile_hud.write_text(mh_text, encoding="utf-8")

    print("Applied Nous Design solo & Liquid Glass customizations cleanly.")


if __name__ == "__main__":
    main()
