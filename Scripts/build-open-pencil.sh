#!/bin/zsh
set -euo pipefail

# Builds the local-first Nous Design Studio web bundle (based on open-source
# OpenPencil v0.18.0, MIT license) with:
#   - Nous Browser's loopback WebSocket automation bridge
#   - Solo mode (collaboration, rooms, voice calls, telemetry, cloud removed)
#   - Nous Design branding & macOS 26 Liquid Glass UI alignment
# Cached across rebuilds; pass NOUS_REFRESH_OPEN_PENCIL=1 to force a rebuild.

PROJECT_DIR="${0:A:h:h}"
OPEN_PENCIL_TAG="${NOUS_OPEN_PENCIL_TAG:-v0.18.0}"
WORK_DIR="${NOUS_OPEN_PENCIL_DIR:-$PROJECT_DIR/.build/open-pencil}"
SRC_DIR="$WORK_DIR/src"
DIST_DIR="$WORK_DIR/dist"
STAMP_FILE="$DIST_DIR/.nous-build-stamp"
BRIDGE_DIR="$PROJECT_DIR/Resources/OpenPencilBridge"
REFRESH="${NOUS_REFRESH_OPEN_PENCIL:-0}"

CUSTOM_HASH="$(/usr/bin/shasum -a 256 "$BRIDGE_DIR/nous-bridge.ts" "$BRIDGE_DIR/nous-storage.ts" "$BRIDGE_DIR/nous-theme.css" "$BRIDGE_DIR/apply-nous-studio.py" | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}')"
EXPECTED_STAMP="${OPEN_PENCIL_TAG}:${CUSTOM_HASH}"

if [[ "$REFRESH" != 1 && -f "$DIST_DIR/index.html" && -f "$STAMP_FILE" ]] && [[ "$(cat "$STAMP_FILE")" == "$EXPECTED_STAMP" ]]; then
    print "Nous Design Studio: using cached build ($OPEN_PENCIL_TAG)"
    exit 0
fi

mkdir -p "$WORK_DIR"

# Locate or install local bun binary inside .build/open-pencil/bun.
BUN_BIN=""
if command -v bun >/dev/null 2>&1; then
    BUN_BIN="$(command -v bun)"
elif [[ -x "$WORK_DIR/bun/bin/bun" ]]; then
    BUN_BIN="$WORK_DIR/bun/bin/bun"
else
    print "Nous Design Studio: installing local bun runtime into $WORK_DIR/bun…"
    BUN_INSTALL="$WORK_DIR/bun" /bin/bash -c 'curl -fsSL https://bun.sh/install | bash' >/dev/null
    BUN_BIN="$WORK_DIR/bun/bin/bun"
fi
export PATH="$(dirname "$BUN_BIN"):$PATH"

if [[ ! -d "$SRC_DIR/.git" ]]; then
    print "Nous Design Studio: cloning upstream engine ($OPEN_PENCIL_TAG)…"
    git clone --depth 1 --branch "$OPEN_PENCIL_TAG" https://github.com/open-pencil/open-pencil.git "$SRC_DIR"
else
    # Reset tracked files to clean upstream tag before re-applying customizations.
    git -C "$SRC_DIR" checkout -- . >/dev/null 2>&1 || true
fi

# Apply Nous Design solo-mode, branding, Liquid Glass theme, and automation bridge.
python3 "$BRIDGE_DIR/apply-nous-studio.py" "$SRC_DIR" "$BRIDGE_DIR"

print "Nous Design Studio: building web bundle ($OPEN_PENCIL_TAG)…"
cd "$SRC_DIR"

# Fetch prebuilt html-engine.wasm from the matching npm release so building
# does not require a Rust / wasm32 toolchain on the machine.
OPEN_PENCIL_VER="${OPEN_PENCIL_TAG#v}"
if [[ ! -f "$SRC_DIR/packages/html-engine/wasm/html-engine.wasm" ]]; then
    print "Nous Design Studio: fetching prebuilt html-engine.wasm ($OPEN_PENCIL_VER)…"
    mkdir -p "$SRC_DIR/packages/html-engine/wasm"
    /usr/bin/curl -fsSL "https://registry.npmjs.org/@open-pencil/html-engine/-/html-engine-${OPEN_PENCIL_VER}.tgz" \
        | /usr/bin/tar -xzf - -C "$SRC_DIR/packages/html-engine" --strip-components=1 package/wasm
fi

"$BUN_BIN" install --frozen-lockfile || "$BUN_BIN" install

# Build workspace packages required by Vite (if not already built in cache).
if [[ ! -f "$SRC_DIR/packages/core/dist/node/vite.js" || ! -f "$SRC_DIR/packages/vue/dist/index.js" ]]; then
    for PKG in canvaskit taffy std drawio mermaid emit kiwi theme scene-graph pen sketch html-engine fig core dom-css design-jsx comark collab embed vue mcp; do
        if [[ -f "$SRC_DIR/packages/$PKG/package.json" ]]; then
            (cd "$SRC_DIR/packages/$PKG" && "$BUN_BIN" run build)
        fi
    done
else
    # Rebuild @open-pencil/vue so patched i18n strings take effect in dist/.
    (cd "$SRC_DIR/packages/vue" && "$BUN_BIN" run build)
fi

NODE_BIN=""
if command -v node >/dev/null 2>&1; then
    NODE_BIN="$(command -v node)"
else
    for candidate in "$HOME"/.nvm/versions/node/v22*/bin/node(N) "$HOME"/.nvm/versions/node/v*/bin/node(N) /opt/homebrew/bin/node /usr/local/bin/node; do
        if [[ -x "$candidate" ]]; then
            NODE_BIN="$candidate"
            break
        fi
    done
fi
[[ -n "$NODE_BIN" ]] || { print -u2 "Nous Design Studio: Node.js is required to run Vite build."; exit 1; }
export PATH="$(dirname "$NODE_BIN"):$PATH"

VITE_OPENPENCIL_CLOUD=off "$NODE_BIN" "$SRC_DIR/node_modules/vite/bin/vite.js" build

rm -rf "$DIST_DIR"
cp -R "$SRC_DIR/dist" "$DIST_DIR"

# Remove upstream OpenPencil logo/favicon files so zero upstream branding ships.
rm -rf "$DIST_DIR/brand" "$DIST_DIR/favicon.ico" "$DIST_DIR/apple-touch-icon.png"

print -r -- "$EXPECTED_STAMP" > "$STAMP_FILE"
print "Nous Design Studio: built bundle at $DIST_DIR ($(du -sh "$DIST_DIR" | awk '{print $1}'))"
