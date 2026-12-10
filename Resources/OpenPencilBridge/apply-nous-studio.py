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

    # 1. Copy Nous automation bridge, built-in Library storage provider, & Liquid Glass theme stylesheet
    shutil.copyfile(res / "nous-bridge.ts", src / "src/app/automation/nous-bridge.ts")
    nous_storage_dst = src / "src/app/integrations/storage/nous/adapter.ts"
    nous_storage_dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(res / "nous-storage.ts", nous_storage_dst)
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

    # 3. Clean boot splash (no OpenPencil SVG icon; exact Nous Browser LibraryStyle backing)
    splash_css = src / "src/splash/style.css"
    splash_css.write_text(
        """:root {
  --loader-bg: #1b1b1b;
  --loader-fg: 245, 245, 247;
}
@media (prefers-color-scheme: light) {
  :root {
    --loader-bg: #f6f6f6;
    --loader-fg: 29, 29, 31;
  }
}
html[data-theme='dark'] {
  --loader-bg: #1b1b1b;
  --loader-fg: 245, 245, 247;
}
html[data-theme='light'] {
  --loader-bg: #f6f6f6;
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
    idx_text = idx_text.replace('content="#1e1e1e"', 'content="#1b1b1b"')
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

    # 15. Wire zero-config Nous Browser Library storage (iCloud Drive / Local Library,
    #     matching Screenshots & Recordings) as the built-in default storage & Home view.

    # 15a. Register NOUS_STORAGE_PROVIDER in storage/providers.ts
    providers_ts = src / "src/app/integrations/storage/providers.ts"
    prov_text = providers_ts.read_text(encoding="utf-8")
    if "NOUS_STORAGE_PROVIDER" not in prov_text:
        prov_text = replace_once(
            prov_text,
            "import { defineStorageProvider, StorageProviderRegistry } from './registry'",
            "import { NOUS_STORAGE_PROVIDER } from './nous/adapter'\nimport { defineStorageProvider, StorageProviderRegistry } from './registry'",
        )
        prov_text = replace_once(
            prov_text,
            "export const storageProviderRegistry = new StorageProviderRegistry([\n  S3_STORAGE_PROVIDER,",
            "export const storageProviderRegistry = new StorageProviderRegistry([\n  NOUS_STORAGE_PROVIDER,\n  S3_STORAGE_PROVIDER,",
        )
        providers_ts.write_text(prov_text, encoding="utf-8")

    # 15b. Lock activeStorageProviderID to 'nous-library' so zero storage setup is ever required
    prefs_ts = src / "src/app/integrations/storage/preferences.ts"
    prefs_ts.write_text(
        """import { useLocalStorage } from '@vueuse/core'
import { computed } from 'vue'

import { NOUS_STORAGE_PROVIDER_ID } from './nous/adapter'
import { storageProviderRegistry } from './providers'
import type { StorageFieldID, StorageProviderID } from './types'

export type StoragePreferences = Record<StorageProviderID, Record<StorageFieldID, string>>

export const activeStorageProviderID = computed<StorageProviderID>({
  get: () => NOUS_STORAGE_PROVIDER_ID,
  set: () => {
    // Nous Browser Library storage is always active (synced via Library iCloud Drive setting).
  }
})

const storedPreferences = useLocalStorage<StoragePreferences>('open-pencil:storage:preferences', {})

export function readStoragePreferences(
  providerID: StorageProviderID
): Readonly<Record<StorageFieldID, string>> {
  return { ...storedPreferences.value[providerID] }
}

export function writeStoragePreference(
  providerID: StorageProviderID,
  field: StorageFieldID,
  value: string
): void {
  const provider = storageProviderRegistry.get(providerID)
  if (!provider.preferenceFields.some((definition) => definition.id === field)) {
    throw new Error(`Unknown preference field for ${providerID}: ${field}`)
  }
  storedPreferences.value = {
    ...storedPreferences.value,
    [providerID]: {
      ...storedPreferences.value[providerID],
      [field]: value.trim()
    }
  }
}

export function storagePreferencesComplete(providerID: StorageProviderID): boolean {
  const provider = storageProviderRegistry.get(providerID)
  const preferences = readStoragePreferences(providerID)
  return provider.preferenceFields.every(
    (field) => !field.required || Boolean(preferences[field.id]?.trim())
  )
}
""",
        encoding="utf-8",
    )

    # 15c. Guard bucketDestinations() in save-to/destinations.ts for zero-field Nous provider
    dest_ts = src / "src/app/storage/save-to/destinations.ts"
    dest_ts.write_text(
        """import { cloudSaveDestinations } from '@/app/cloud/integration'
import {
  activeStorageProviderID,
  isStorageConfigured,
  readStoragePreferences
} from '@/app/integrations/storage'
import { NOUS_STORAGE_PROVIDER_ID, nousStorageInfo } from '@/app/integrations/storage/nous/adapter'

import { saveDestinationKey, type SaveDestination } from './model'

async function bucketDestinations(): Promise<SaveDestination[]> {
  const providerId = activeStorageProviderID.value
  if (!(await isStorageConfigured(providerId))) return []
  const location = { providerId }
  if (providerId === NOUS_STORAGE_PROVIDER_ID) {
    return [
      {
        key: saveDestinationKey(location),
        location,
        label: 'Designs',
        kind: 'bucket',
        place: nousStorageInfo.value.isUsingICloud ? 'iCloud Drive' : 'Local'
      }
    ]
  }
  const bucket = readStoragePreferences(providerId).bucket?.trim() ?? ''
  return [
    {
      key: saveDestinationKey(location),
      location,
      label: bucket || providerId,
      kind: 'bucket',
      place: null
    }
  ]
}

export async function listSaveDestinations(): Promise<SaveDestination[]> {
  const sources = [cloudSaveDestinations(), bucketDestinations()]
  const results = await Promise.allSettled(sources)
  return results.flatMap((result) => (result.status === 'fulfilled' ? result.value : []))
}
""",
        encoding="utf-8",
    )

    # 15d. Default Home location to stored Designs ('storage') so stored .fig files show immediately
    home_loc_ts = src / "src/app/home/location.ts"
    hl_text = home_loc_ts.read_text(encoding="utf-8")
    hl_text = hl_text.replace("const RECENT: HomeLocation = { kind: 'recent' }", "const RECENT: HomeLocation = { kind: 'storage' }")
    hl_text = hl_text.replace("'open-pencil:home-location'", "'nous-design:home-location'")
    home_loc_ts.write_text(hl_text, encoding="utf-8")

    home_locs_ts = src / "src/app/home/locations.ts"
    hls_text = home_locs_ts.read_text(encoding="utf-8")
    hls_text = hls_text.replace("return { kind: 'recent' }", "return { kind: 'storage' }")
    home_locs_ts.write_text(hls_text, encoding="utf-8")

    # 15e. Simplify HomeSidebar.vue: Designs (storage) first, Recent second, zero "Configure storage" gear
    home_sidebar = src / "src/components/home/sidebar/HomeSidebar.vue"
    home_sidebar.write_text(
        """<script setup lang="ts">
import { computed } from 'vue'

import { useMessages } from '@open-pencil/vue/i18n'

import { sideList } from '@/components/ui/list/side-list'

import type { HomeCloudAccount, HomeLocation } from '../cloud/types'

const {
  active,
  storage = null
} = defineProps<{
  active: HomeLocation
  cloud?: boolean
  checking?: boolean
  account?: HomeCloudAccount | null
  workspaces?: {
    id: string
    name: string
    documentCount?: number
    attention?: boolean
    public?: boolean
  }[]
  sharedCount?: number
  storage?: { label: string; detail: string } | null
}>()

const emit = defineEmits<{
  select: [location: HomeLocation]
  connect: []
  openAccount: []
  storageSettings: []
  settings: []
  switchServer: []
  newWorkspace: []
  signOut: []
}>()

const ui = sideList()
const t = useMessages('cloud/editor')
const settings = useMessages('settings')
const isActive = (location: HomeLocation) =>
  active.kind === location.kind && active.id === location.id
const storageItem = computed(() => storage ?? { label: 'Designs', detail: '' })
</script>

<template>
  <nav :class="ui.root()" :aria-label="t.homeLocations">
    <div :class="ui.scroll()">
      <div :class="ui.group()">
        <div :class="ui.items()">
          <button
            type="button"
            :class="ui.item()"
            :data-active="isActive({ kind: 'storage', id: 'storage' })"
            @click="emit('select', { kind: 'storage', id: 'storage' })"
          >
            <icon-lucide-folder-open :class="ui.icon()" />
            <span :class="ui.label()">{{ storageItem.label }}</span>
            <span v-if="storageItem.detail" :class="ui.trailing()">{{ storageItem.detail }}</span>
          </button>
          <button
            type="button"
            :class="ui.item()"
            :data-active="isActive({ kind: 'recent', id: 'recent' })"
            @click="emit('select', { kind: 'recent', id: 'recent' })"
          >
            <icon-lucide-clock :class="ui.icon()" />
            <span :class="ui.label()">{{ t.homeRecent }}</span>
          </button>
        </div>
      </div>
    </div>

    <div :class="ui.footer()">
      <button
        type="button"
        data-test-id="home-settings-trigger"
        :class="ui.item()"
        @click="emit('settings')"
      >
        <icon-lucide-settings :class="ui.icon()" />
        <span :class="ui.label()">{{ settings.title }}</span>
      </button>
    </div>
  </nav>
</template>
""",
        encoding="utf-8",
    )

    # 15f. Update HomeLocationMenu.vue mobile icon (folder instead of database)
    loc_menu = src / "src/components/home/sidebar/HomeLocationMenu.vue"
    if loc_menu.exists():
        lm_text = loc_menu.read_text(encoding="utf-8")
        lm_text = lm_text.replace("icon-lucide-database", "icon-lucide-folder-open")
        loc_menu.write_text(lm_text, encoding="utf-8")

    # 15g. Redesign HomeWorkspace.vue to mirror Nous Browser's native LibraryView aesthetic:
    #      centered 1000px column, Instrument Serif display title, Liquid Glass capsule bar +
    #      search pill + circular glass controls (iCloud/Local Finder, Grid/List, Refresh, Settings),
    #      clean Quick Create strip, and LibraryCard-styled design tiles.
    home_ws = src / "src/components/home/HomeWorkspace.vue"
    home_ws.write_text(
        """<script setup lang="ts">
import { useLocalStorage } from '@vueuse/core'
import { computed, onMounted, onUnmounted, ref, shallowRef, watch } from 'vue'

import type { DocumentKind } from '@open-pencil/scene-graph'
import { errorMessage, isAbortError } from '@open-pencil/std/errors'
import { searchFold } from '@open-pencil/std/strings'
import { useDocumentWorkspace } from '@open-pencil/vue/document/workspace'
import { useMessages } from '@open-pencil/vue/i18n'

import { useHomeLocations } from '@/app/home/locations'
import { useDateFormat } from '@/app/i18n/date'
import {
  activeStorageProviderID,
  type StorageDocument,
  type StorageLocation
} from '@/app/integrations/storage'
import { nousStorageInfo, revealNousDesign } from '@/app/integrations/storage/nous/adapter'
import { forgetRecentDocument, recentDocumentKind, type RecentDocument } from '@/app/recent-files'
import {
  matchingRecentFiles,
  openRecentDocument,
  useRecentFilesWorkspace
} from '@/app/recent-files/workspace'
import { openSettingsDialog } from '@/app/settings/dialog'
import { openFileDialog } from '@/app/shell/menu/use'
import { createStoredDocument } from '@/app/storage/workspace/create'
import { activeStorageLocation, createStorageWorkspaceSource } from '@/app/storage/workspace/source'
import { activeTab, openStorageDocumentInNewTab } from '@/app/tabs'
import { recoverable } from '@/app/tabs/recovery'
import { DOCUMENT_KIND_ICONS } from '@/components/document/kinds'
import DocumentDeleteDialog from '@/components/home/document/DocumentDeleteDialog.vue'
import DocumentEntry from '@/components/home/document/DocumentEntry.vue'
import { ofKind, type DocumentKindFilter } from '@/components/home/document/filter'
import RecoverySection from '@/components/home/recovery/RecoverySection.vue'
import AppButton from '@/components/ui/button/AppButton.vue'
import Tip from '@/components/ui/overlay/Tip.vue'

defineEmits<{ 'new-document': [kind: DocumentKind] }>()
const storage = useMessages('storage')
const files = useMessages('files')
const menu = useMessages('menu')
const common = useMessages('common')
const settings = useMessages('settings')
const cloudEditor = useMessages('cloud/editor')
const libraryMessages = useMessages('panels/libraries')

const view = useLocalStorage<'grid' | 'list'>('open-pencil:home-files-view', 'grid')
const kindFilter = useLocalStorage<DocumentKindFilter>('open-pencil:home-files-kind', 'all')
const query = ref('')
const openError = ref<string | null>(null)
const places = useHomeLocations()

const CREATE_CHOICES = [
  { kind: 'design', label: 'createDesign', icon: DOCUMENT_KIND_ICONS.design, tone: 'text-accent bg-accent/10' },
  { kind: 'board', label: 'createBoard', icon: DOCUMENT_KIND_ICONS.board, tone: 'text-board bg-board/10' },
  { kind: 'slides', label: 'createSlides', icon: DOCUMENT_KIND_ICONS.slides, tone: 'text-slides bg-slides/10' }
] as const

const kindOptions = computed(() => [
  { value: 'all' as const, label: files.value.allFiles },
  { value: 'design' as const, label: files.value.createDesign },
  { value: 'board' as const, label: files.value.createBoard },
  { value: 'slides' as const, label: files.value.createSlides }
])

function newDocument(kind: DocumentKind) {
  void createStoredDocument({ providerId: activeStorageProviderID.value }, kind)
}

const workspace = useRecentFilesWorkspace()
const documents = workspace.documents

const storageWorkspace = useDocumentWorkspace<StorageDocument>({
  source: createStorageWorkspaceSource(() => undefined),
  refreshInterval: 30_000,
  previewConcurrency: 6
})
const storageDocuments = storageWorkspace.documents
const storageLocation = computed<StorageLocation>(() => activeStorageLocation())
const deletingStorageDocument = shallowRef<StorageDocument | null>(null)

function documentMenu(document: StorageDocument) {
  return {
    actions: files.value.documentActions({ name: document.name }),
    delete: files.value.deleteDocument
  }
}

function recentMenu(document: RecentDocument) {
  return {
    actions: files.value.documentActions({ name: document.name }),
    delete: files.value.removeFromRecent,
    destructive: false
  }
}

const storageLoading = storageWorkspace.loading
const storageError = computed(() => {
  const error = storageWorkspace.error.value
  if (error == null) return null
  return errorMessage(error)
})

const storageTooltip = computed(() => {
  const info = nousStorageInfo.value
  if (!info.loaded) return storage.value.workspace
  return info.isUsingICloud
    ? `iCloud Drive · ${info.folderPath || 'Nous Browser/Designs'}`
    : `Local Library · ${info.folderPath || 'Designs'}`
})

const storageSubtitle = computed(() => {
  const info = nousStorageInfo.value
  if (!info.loaded) return storage.value.loadingDocuments
  const count = storageDocuments.value.length
  const mode = info.isUsingICloud ? 'iCloud Drive' : 'Local Library'
  return `${mode} · ${count}`
})

const storagePreviewURL = storageWorkspace.previewURL
const vStoragePreview = storageWorkspace.previewDirective
const recentPreviewURL = workspace.previewURL
const vRecentPreview = workspace.previewDirective

const normalizedQuery = computed(() => searchFold(query.value.trim()))
const searchedRecentFiles = computed(() =>
  matchingRecentFiles(documents.value, normalizedQuery.value)
)
const filteredRecentFiles = computed(() =>
  searchedRecentFiles.value.filter((document) =>
    ofKind(recentDocumentKind(document), kindFilter.value)
  )
)
const searchedStorageDocuments = computed(() =>
  storageDocuments.value.filter(
    (document) =>
      !normalizedQuery.value || searchFold(document.name).includes(normalizedQuery.value)
  )
)
const filteredStorageDocuments = computed(() =>
  searchedStorageDocuments.value.filter((document) =>
    ofKind(document.kind ?? 'design', kindFilter.value)
  )
)
const filteredRecoverable = computed(() =>
  recoverable.value.filter((snapshot) =>
    searchFold(snapshot.documentName).includes(normalizedQuery.value)
  )
)
const noSearchMatches = computed(() => {
  if (!normalizedQuery.value || filteredRecoverable.value.length > 0) return false
  if (places.location.value.kind !== 'storage') return searchedRecentFiles.value.length === 0
  return (
    searchedStorageDocuments.value.length === 0 &&
    !(storageLoading.value && storageDocuments.value.length === 0)
  )
})

async function openRecent(document: RecentDocument): Promise<void> {
  openError.value = null
  try {
    const listed = storageWorkspace.lastRefreshedAt.value ? storageDocuments.value : undefined
    await openRecentDocument(document, listed)
  } catch (error) {
    if (isAbortError(error)) return
    openError.value = errorMessage(error)
  }
}

async function openStorageDocument(document: StorageDocument): Promise<void> {
  openError.value = null
  try {
    await openStorageDocumentInNewTab(document)
  } catch (error) {
    if (isAbortError(error)) return
    openError.value = errorMessage(error)
  }
}

let lastAutoRefreshAt = 0
function refreshIfStale(): void {
  if (document.visibilityState === 'hidden') return
  const now = Date.now()
  if (now - lastAutoRefreshAt < 2_500) return
  lastAutoRefreshAt = now
  void storageWorkspace.refresh()
}

watch(
  () => activeTab.value?.kind,
  (kind) => {
    if (kind && kind !== 'document') {
      refreshIfStale()
    }
  }
)

onMounted(() => {
  window.addEventListener('focus', refreshIfStale)
  document.addEventListener('visibilitychange', refreshIfStale)
})

onUnmounted(() => {
  window.removeEventListener('focus', refreshIfStale)
  document.removeEventListener('visibilitychange', refreshIfStale)
})

const dates = useDateFormat()
function formattedDate(updatedAt: string): string {
  return Date.parse(updatedAt) === 0 ? '' : dates.format(updatedAt, 'dateTime')
}
</script>

<template>
  <div
    data-test-id="recent-files-home"
    class="nous-home-scroll flex min-h-0 flex-1 flex-col overflow-x-hidden overflow-y-auto bg-canvas text-surface"
  >
    <div class="mx-auto flex w-full max-w-[1000px] flex-col px-5 pt-9 pb-12 sm:px-7 lg:px-10">
      <!-- Editorial header matching Nous Browser LibraryView -->
      <header class="mb-6 flex flex-col gap-4">
        <div class="flex items-baseline justify-between gap-4">
          <h1 class="nous-display-title select-none">Design Studio</h1>
          <span class="text-xs text-muted">{{ storageSubtitle }}</span>
        </div>

        <!-- Unified Liquid Glass capsule bar + search capsule + circular controls -->
        <div class="flex flex-wrap items-center gap-2.5">
          <nav
            class="nous-glass-capsule flex h-[34px] max-w-full items-center gap-0.5 overflow-x-auto p-[3px]"
            aria-label="Design Studio sections"
          >
            <button
              type="button"
              class="nous-glass-pill flex h-7 shrink-0 cursor-pointer items-center gap-1.5 px-3 text-xs font-medium text-muted hover:text-surface"
              :data-active="places.location.value.kind === 'storage'"
              @click="places.select({ kind: 'storage', id: 'storage' })"
            >
              <span>{{ storage.workspace }}</span>
            </button>
            <button
              type="button"
              class="nous-glass-pill flex h-7 shrink-0 cursor-pointer items-center gap-1.5 px-3 text-xs font-medium text-muted hover:text-surface"
              :data-active="places.location.value.kind === 'recent'"
              @click="places.select({ kind: 'recent', id: 'recent' })"
            >
              <span>{{ cloudEditor.homeRecent }}</span>
            </button>
            <span class="mx-1 h-3.5 w-px shrink-0 bg-border" aria-hidden="true" />
            <button
              v-for="option in kindOptions"
              :key="option.value"
              type="button"
              class="nous-glass-pill flex h-7 shrink-0 cursor-pointer items-center px-2.5 text-xs font-medium text-muted hover:text-surface"
              :data-active="kindFilter === option.value"
              @click="kindFilter = option.value"
            >
              {{ option.label }}
            </button>
          </nav>

          <div class="ms-auto flex items-center gap-2">
            <label class="nous-glass-capsule flex h-8 w-40 items-center gap-1.5 px-3 sm:w-48">
              <icon-lucide-search class="size-3.5 shrink-0 text-muted" />
              <input
                v-model="query"
                type="search"
                name="file-search"
                autocomplete="off"
                class="min-w-0 flex-1 bg-transparent text-xs text-surface placeholder:text-muted focus:outline-none"
                :placeholder="files.searchFiles"
                :aria-label="files.searchFiles"
              />
            </label>

            <Tip :label="storageTooltip" side="bottom">
              <button
                type="button"
                class="nous-glass-circle cursor-pointer"
                :class="nousStorageInfo.isUsingICloud ? 'text-accent' : 'text-muted'"
                aria-label="Show Designs folder in Finder"
                @click="revealNousDesign()"
              >
                <icon-lucide-cloud v-if="nousStorageInfo.isUsingICloud" class="size-3.5" />
                <icon-lucide-folder-open v-else class="size-3.5" />
              </button>
            </Tip>

            <Tip :label="view === 'grid' ? libraryMessages.listView : libraryMessages.gridView" side="bottom">
              <button
                type="button"
                class="nous-glass-circle cursor-pointer text-muted"
                :aria-label="view === 'grid' ? libraryMessages.listView : libraryMessages.gridView"
                @click="view = view === 'grid' ? 'list' : 'grid'"
              >
                <icon-lucide-list v-if="view === 'grid'" class="size-3.5" />
                <icon-lucide-layout-grid v-else class="size-3.5" />
              </button>
            </Tip>

            <Tip :label="common.refresh" side="bottom">
              <button
                type="button"
                class="nous-glass-circle cursor-pointer text-muted"
                :aria-label="common.refresh"
                @click="storageWorkspace.refresh"
              >
                <icon-lucide-refresh-cw class="size-3.5" :class="{ 'animate-spin': storageLoading }" />
              </button>
            </Tip>

            <Tip :label="settings.title" side="bottom">
              <button
                type="button"
                data-test-id="home-settings-trigger"
                class="nous-glass-circle cursor-pointer text-muted"
                :aria-label="settings.title"
                @click="openSettingsDialog()"
              >
                <icon-lucide-settings class="size-3.5" />
              </button>
            </Tip>
          </div>
        </div>
      </header>

      <!-- Quick create strip in Nous Browser LibraryCard style -->
      <section class="mb-7 grid grid-cols-2 gap-2.5 sm:grid-cols-4">
        <button
          v-for="choice in CREATE_CHOICES"
          :key="choice.kind"
          type="button"
          :data-test-id="`home-new-${choice.kind}`"
          class="nous-card nous-card-interactive flex cursor-pointer items-center gap-3 px-3.5 py-2.5 text-start"
          @click="newDocument(choice.kind)"
        >
          <span
            class="flex size-8 shrink-0 items-center justify-center rounded-[10px]"
            :class="choice.tone"
          >
            <component :is="choice.icon" class="size-4" />
          </span>
          <span class="min-w-0">
            <span class="block truncate text-xs font-semibold text-surface">
              {{ files[choice.label] }}
            </span>
            <span class="block truncate text-[11px] text-muted">
              {{ files.newDesign }}
            </span>
          </span>
        </button>

        <button
          type="button"
          data-test-id="home-open-file"
          class="nous-card nous-card-interactive flex cursor-pointer items-center gap-3 px-3.5 py-2.5 text-start"
          @click="openFileDialog"
        >
          <span class="flex size-8 shrink-0 items-center justify-center rounded-[10px] bg-panel-field text-muted">
            <icon-lucide-folder-open class="size-4" />
          </span>
          <span class="min-w-0">
            <span class="block truncate text-xs font-semibold text-surface">
              {{ menu.open }}
            </span>
            <span class="block truncate text-[11px] text-muted">.fig · .pen · .sketch</span>
          </span>
        </button>
      </section>

      <p v-if="openError" class="mb-4 text-xs text-error" role="alert">{{ openError }}</p>
      <RecoverySection :view="view" :snapshots="filteredRecoverable" />

      <div
        v-if="noSearchMatches"
        class="nous-card px-6 py-10 text-center text-xs text-muted"
      >
        {{ files.noMatchingFiles({ query: query.trim() }) }}
      </div>

      <!-- Recent section -->
      <section v-else-if="places.location.value.kind === 'recent'">
        <div
          v-if="filteredRecentFiles.length && view === 'grid'"
          class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3"
        >
          <DocumentEntry
            v-for="document in filteredRecentFiles"
            :key="document.id"
            v-recent-preview="document.id"
            :name="document.name"
            :kind="recentDocumentKind(document)"
            :metadata="formattedDate(document.updatedAt)"
            :previewURL="recentPreviewURL(document.id)"
            :menu="recentMenu(document)"
            @open="openRecent(document)"
            @delete="forgetRecentDocument(document.id)"
          />
        </div>
        <div v-else-if="filteredRecentFiles.length" class="nous-card overflow-hidden">
          <DocumentEntry
            v-for="document in filteredRecentFiles"
            :key="document.id"
            view="list"
            :name="document.name"
            :kind="recentDocumentKind(document)"
            :metadata="formattedDate(document.updatedAt)"
            :menu="recentMenu(document)"
            @open="openRecent(document)"
            @delete="forgetRecentDocument(document.id)"
          />
        </div>
        <div v-else class="nous-card px-6 py-10 text-center text-xs text-muted">
          <p class="font-medium text-surface">{{ files.noRecentFiles }}</p>
          <p class="mt-1">{{ files.noRecentFilesWorkspaceDescription }}</p>
        </div>
      </section>

      <!-- Designs library section (default) -->
      <section v-else>
        <div
          v-if="storageLoading && storageDocuments.length === 0"
          class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3"
          :aria-label="storage.loadingWorkspace"
        >
          <div
            v-for="index in 3"
            :key="index"
            class="nous-card animate-pulse p-2 motion-reduce:animate-none"
          >
            <div class="aspect-video rounded-[12px] bg-panel-field" />
            <div class="mt-2.5 h-3 w-2/3 rounded bg-panel-field" />
            <div class="mt-1.5 h-2.5 w-1/3 rounded bg-panel-field" />
          </div>
        </div>

        <div
          v-else-if="storageError && storageDocuments.length === 0"
          class="nous-card px-6 py-8 text-center"
          role="alert"
        >
          <p class="text-xs text-error">{{ storageError }}</p>
          <AppButton variant="outline" class="mt-3" @click="storageWorkspace.refresh">
            {{ common.refresh }}
          </AppButton>
        </div>

        <div
          v-else-if="filteredStorageDocuments.length && view === 'grid'"
          class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3"
        >
          <DocumentEntry
            v-for="document in filteredStorageDocuments"
            :key="document.id"
            v-storage-preview="document.id"
            :name="document.name"
            :kind="document.kind ?? 'design'"
            :metadata="formattedDate(document.updatedAt)"
            :previewURL="storagePreviewURL(document.id)"
            :menu="documentMenu(document)"
            @open="openStorageDocument(document)"
            @delete="deletingStorageDocument = document"
          />
        </div>

        <div
          v-else-if="filteredStorageDocuments.length"
          class="nous-card overflow-hidden"
        >
          <DocumentEntry
            v-for="document in filteredStorageDocuments"
            :key="document.id"
            view="list"
            :name="document.name"
            :kind="document.kind ?? 'design'"
            :metadata="formattedDate(document.updatedAt)"
            :menu="documentMenu(document)"
            @open="openStorageDocument(document)"
            @delete="deletingStorageDocument = document"
          />
        </div>

        <div
          v-else-if="!normalizedQuery && storageDocuments.length === 0"
          class="nous-card px-6 py-12 text-center text-xs text-muted"
        >
          <p>{{ storage.emptyStorageWorkspace }}</p>
          <AppButton variant="outline" class="mt-4" @click="revealNousDesign()">
            Show in Finder
          </AppButton>
        </div>

        <div v-else class="nous-card px-6 py-10 text-center text-xs text-muted">
          {{ files.noMatchingFiles({ query: kindFilter }) }}
        </div>

        <DocumentDeleteDialog
          v-model:document="deletingStorageDocument"
          :location="storageLocation"
        />
      </section>
    </div>
  </div>
</template>
""",
        encoding="utf-8",
    )

    # 15g2. Style DocumentEntry cards to match Nous Browser LibraryCard (18px radius, crisp preview frame)
    #       and add lazy async image decoding for smooth grid scrolling performance.
    doc_entry_theme = src / "src/theme/home/document-entry.ts"
    if doc_entry_theme.exists():
        doc_entry_theme.write_text(
            """import { focusStyles } from '@open-pencil/theme'

export default {
  slots: {
    root: 'group relative min-w-0',
    surface: '',
    trigger: ['min-w-0 w-full text-start disabled:opacity-50', focusStyles.ring],
    preview:
      'flex aspect-video items-center justify-center overflow-hidden rounded-[12px] bg-panel-field transition-colors',
    image: 'size-full object-contain transition-transform duration-200 group-hover:scale-[1.015]',
    fallback: 'size-8 text-muted/35',
    icon: 'size-4 shrink-0 text-primary',
    kind: 'size-3.5 shrink-0',
    body: 'min-w-0 flex-1',
    title: 'flex min-w-0 items-center gap-1.5',
    name: 'block min-w-0 truncate text-xs font-medium text-surface',
    status: 'flex shrink-0 items-center gap-1 text-muted',
    metadata: 'mt-0.5 block truncate text-[11px] text-muted',
    trailingMetadata: 'hidden shrink-0 text-[11px] text-muted sm:inline',
    actions: 'flex shrink-0 items-center gap-1',
    menuTrigger:
      'shrink-0 opacity-0 transition-opacity group-hover:opacity-100 focus-visible:opacity-100 data-[state=open]:opacity-100 pointer-coarse:opacity-100'
  },
  variants: {
    kind: {
      design: { kind: 'text-primary' },
      board: { kind: 'text-board', icon: 'text-board' },
      slides: { kind: 'text-slides', icon: 'text-slides' }
    },
    view: {
      grid: {
        surface: 'nous-card nous-card-interactive p-2',
        body: 'mt-2.5 block px-1 pb-0.5',
        trailingMetadata: 'hidden sm:hidden',
        menuTrigger: 'absolute top-3.5 inset-e-3.5 rounded-full bg-panel/90 shadow-sm backdrop-blur-md'
      },
      list: {
        surface: 'flex items-center border-b border-border/70 group-last:border-b-0 transition-colors hover:bg-hover',
        trigger: 'flex min-h-13 items-center gap-3 px-4 py-2.5 sm:min-h-0 sm:px-4 sm:py-3',
        metadata: 'sm:hidden',
        menuTrigger: 'me-2 sm:me-3'
      }
    }
  },
  defaultVariants: { view: 'grid' }
} as const
""",
            encoding="utf-8",
        )

    doc_entry_vue = src / "src/components/home/document/DocumentEntry.vue"
    if doc_entry_vue.exists():
        de_text = doc_entry_vue.read_text(encoding="utf-8")
        de_text = de_text.replace(
            '<img v-if="previewURL" :src="previewURL" alt="" :class="styles.image()" />',
            '<img v-if="previewURL" :src="previewURL" alt="" loading="lazy" decoding="async" :class="styles.image()" />',
        )
        doc_entry_vue.write_text(de_text, encoding="utf-8")

    # 16. Performance optimizations:
    #     16a. Disable PWA Service Worker (which otherwise precaches 355 files / 42.8 MB over loopback)
    #          and proactively unregister any legacy SW/Workbox cache from earlier builds.
    web_updater_ts = src / "src/app/shell/updater/web.ts"
    if web_updater_ts.exists():
        wu_text = web_updater_ts.read_text(encoding="utf-8")
        wu_idx = wu_text.find("export function useWebUpdates(): void {")
        if wu_idx != -1:
            wu_text = (
                wu_text[:wu_idx]
                + """export function useWebUpdates(): void {
  // Nous Browser hosts all Design Studio assets locally on loopback with HTTP/1.1 Keep-Alive +
  // immutable caching, so a Workbox precache service worker only wastes 40+ MB of disk/CPU.
  // Proactively unregister any previously-installed service worker from earlier versions.
  if (typeof navigator !== 'undefined' && 'serviceWorker' in navigator) {
    void navigator.serviceWorker
      .getRegistrations()
      .then((registrations) => Promise.all(registrations.map((r) => r.unregister())))
      .catch(() => undefined)
  }
  if (typeof caches !== 'undefined') {
    void caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((k) => k.includes('workbox') || k.includes('precache'))
            .map((k) => caches.delete(k))
        )
      )
      .catch(() => undefined)
  }
}
"""
            )
            web_updater_ts.write_text(wu_text, encoding="utf-8")

    #     16b. Defer non-critical font enumeration in boot.ts until idle so Home paints immediately
    boot_ts = src / "src/boot.ts"
    if boot_ts.exists():
        bt_text = boot_ts.read_text(encoding="utf-8")
        bt_text = bt_text.replace(
            "  preloadFonts()",
            "  const scheduleFonts = globalThis.requestIdleCallback ?? ((cb: () => void) => setTimeout(cb, 250))\n  scheduleFonts(() => preloadFonts())",
        )
        boot_ts.write_text(bt_text, encoding="utf-8")

    # 15h. Replace StorageSettingsPanel.vue with clean read-only Nous Library Storage panel
    #      (zero S3/R2/bucket configuration forms!)
    storage_settings = src / "src/components/settings/storage/StorageSettingsPanel.vue"
    storage_settings.write_text(
        """<script setup lang="ts">
import { onMounted, ref } from 'vue'

import { useMessages } from '@open-pencil/vue/i18n'

import {
  nousStorageInfo,
  refreshNousStorageInfo,
  revealNousDesign
} from '@/app/integrations/storage/nous/adapter'
import { formatStorageBytes } from '@/app/storage/format-bytes'
import SettingsGroup from '@/components/settings/layout/SettingsGroup.vue'
import SettingsPage from '@/components/settings/layout/SettingsPage.vue'
import SettingsRow from '@/components/settings/layout/SettingsRow.vue'
import SettingsSection from '@/components/settings/layout/SettingsSection.vue'
import AppButton from '@/components/ui/button/AppButton.vue'

const settings = useMessages('settings')
const common = useMessages('common')
const refreshing = ref(false)

async function refresh() {
  refreshing.value = true
  try {
    await refreshNousStorageInfo()
  } catch {
    // Ignore transient loopback fetch errors.
  } finally {
    refreshing.value = false
  }
}

onMounted(() => {
  void refresh()
})
</script>

<template>
  <SettingsPage data-test-id="settings-storage-panel">
    <SettingsSection>
      <template #title>{{ settings.storage }}</template>
      <template #description>
        Design files (.fig, .jam, .deck) are automatically saved and synced in your Nous Browser Library alongside Screenshots and Recordings.
      </template>
      <SettingsGroup>
        <SettingsRow
          label="Location"
          :description="nousStorageInfo.isUsingICloud ? 'Syncing via iCloud Drive (managed in Nous Browser Library)' : 'Stored locally in Nous Browser Library'"
        >
          <span class="text-xs font-medium text-surface">
            {{ nousStorageInfo.isUsingICloud ? 'iCloud Drive' : 'Local Library' }}
          </span>
        </SettingsRow>
        <SettingsRow
          label="Designs Folder"
          :description="nousStorageInfo.folderPath || 'Nous Browser / Designs'"
        >
          <AppButton variant="outline" size="sm" @click="revealNousDesign()">
            Show in Finder
          </AppButton>
        </SettingsRow>
        <SettingsRow
          label="Stored Files"
          :description="`${nousStorageInfo.documentCount} files · ${formatStorageBytes(nousStorageInfo.bytesUsed)}`"
        >
          <AppButton variant="outline" size="sm" :loading="refreshing" @click="refresh">
            {{ common.refresh }}
          </AppButton>
        </SettingsRow>
      </SettingsGroup>
    </SettingsSection>
  </SettingsPage>
</template>
""",
        encoding="utf-8",
    )

    # 15i. Route File -> New / New Board menu actions & WorkspaceView @new-document to Nous Library storage
    tabs_actions = src / "src/app/shell/menu/actions/tabs.ts"
    ta_text = tabs_actions.read_text(encoding="utf-8")
    if "createStoredDocument" not in ta_text:
        ta_text = replace_once(
            ta_text,
            "import { openFileDialog } from '@/app/shell/menu/files'",
            "import { activeStorageProviderID } from '@/app/integrations/storage'\nimport { openFileDialog } from '@/app/shell/menu/files'\nimport { createStoredDocument } from '@/app/storage/workspace/create'",
        )
        ta_text = replace_once(
            ta_text,
            "    new: () => createTab(),\n    'new-board': () => createDocumentTab('board'),",
            "    new: () => void createStoredDocument({ providerId: activeStorageProviderID.value }, 'design'),\n    'new-board': () => void createStoredDocument({ providerId: activeStorageProviderID.value }, 'board'),",
        )
        tabs_actions.write_text(ta_text, encoding="utf-8")

    # 15j. If Cmd+S is triggered on an unbound document (no file/storage target), save straight into Designs/
    source_actions = src / "src/app/document/io/source/actions.ts"
    sa_text = source_actions.read_text(encoding="utf-8")
    if "activeStorageProviderID" not in sa_text:
        sa_text = replace_once(
            sa_text,
            "import { storageLocationOf } from '@/app/integrations/storage/location'",
            "import { activeStorageProviderID } from '@/app/integrations/storage/preferences'\nimport { storageLocationOf } from '@/app/integrations/storage/location'",
        )
        sa_text = replace_once(
            sa_text,
            "    saveFigFile: () => saveAndTrack(saveFigFile),",
            "    saveFigFile: () =>\n      !hasWritableSource() && !getDownloadName()\n        ? saveFigFileToStorage({ providerId: activeStorageProviderID.value })\n        : saveAndTrack(saveFigFile),",
        )
        source_actions.write_text(sa_text, encoding="utf-8")

    # 15k. Polish storage & trash i18n strings (English + Simplified Chinese)
    storage_defaults_ts = src / "packages/vue/src/i18n/messages/storage.ts"
    if storage_defaults_ts.exists():
        st_text = storage_defaults_ts.read_text(encoding="utf-8")
        st_text = st_text.replace("workspace: 'Storage workspace',", "workspace: 'Designs',")
        st_text = st_text.replace(
            "emptyStorageWorkspace: 'No stored documents yet.',",
            "emptyStorageWorkspace: 'No design files yet. Create a new design or place .fig files in your Designs folder.',",
        )
        storage_defaults_ts.write_text(st_text, encoding="utf-8")

    zh_storage_json = src / "packages/vue/src/i18n/locales/zh-cn/storage.json"
    if zh_storage_json.exists():
        zh_s = json.loads(zh_storage_json.read_text(encoding="utf-8"))
        zh_s["workspace"] = "设计稿"
        zh_s["emptyStorageWorkspace"] = "暂无设计稿。新建一个设计，或将 .fig 文件放入 Designs 文件夹。"
        zh_storage_json.write_text(json.dumps(zh_s, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    files_defaults_ts = src / "packages/vue/src/i18n/messages/files.ts"
    if files_defaults_ts.exists():
        ft_text = files_defaults_ts.read_text(encoding="utf-8")
        ft_text = ft_text.replace(
            "deleteDocumentDescription:\n    'This document will be deleted for everyone who can open it. This cannot be undone.',",
            "deleteDocumentDescription: 'This file will be moved to the Trash.',",
        )
        files_defaults_ts.write_text(ft_text, encoding="utf-8")

    zh_files_json = src / "packages/vue/src/i18n/locales/zh-cn/files.json"
    if zh_files_json.exists():
        zh_f = json.loads(zh_files_json.read_text(encoding="utf-8"))
        zh_f["deleteDocumentDescription"] = "该文件将移至废纸篓。"
        zh_files_json.write_text(json.dumps(zh_f, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    # Hide MobileHud presence/collab trigger if present
    mobile_hud = src / "src/components/MobileHud/MobileHud.vue"
    if mobile_hud.exists():
        mh_text = mobile_hud.read_text(encoding="utf-8")
        mh_text = re.sub(r"<MobilePresencePopover\b[^>]*/>", "", mh_text)
        mobile_hud.write_text(mh_text, encoding="utf-8")

    print("Applied Nous Design solo & Liquid Glass customizations cleanly.")


if __name__ == "__main__":
    main()
