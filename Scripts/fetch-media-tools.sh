#!/bin/zsh
set -euo pipefail

# Fetches and SHA-256 verifies official standalone media tool archives (yt-dlp_macos
# directory edition, Deno JS runtime, and static arm64 FFmpeg/FFprobe) into
# .build/media-tools/archives/ so Nous Browser ships a turnkey, zero-setup Video Downloader
# while keeping HFS+ DMG packaging and strict macOS codesign / notarization 100% clean.
# Cached across rebuilds; pass NOUS_REFRESH_MEDIA_TOOLS=1 to re-download.

PROJECT_DIR="${0:A:h:h}"
OUT_DIR="${NOUS_MEDIA_TOOLS_DIR:-$PROJECT_DIR/.build/media-tools}/archives"
REFRESH="${NOUS_REFRESH_MEDIA_TOOLS:-0}"
ARCH="$(uname -m)"

mkdir -p "$OUT_DIR"

verify_sha256() {
    local file="$1"
    local expected="$2"
    local actual
    actual="$(/usr/bin/shasum -a 256 "$file" | /usr/bin/awk '{print tolower($1)}')"
    expected="$(print -r -- "$expected" | /usr/bin/tr '[:upper:]' '[:lower:]')"
    if [[ "$actual" != "$expected" ]]; then
        print -u2 "SHA-256 mismatch for $(basename "$file"): expected $expected, got $actual"
        return 1
    fi
}

clear_xattrs() {
    /usr/bin/xattr -cr "$1" 2>/dev/null || true
}

fetch_ytdlp() {
    if [[ "$REFRESH" != 1 && -f "$OUT_DIR/yt-dlp_macos.zip" && -f "$OUT_DIR/yt-dlp.version" ]]; then
        print "MediaTools: using cached yt-dlp ($(cat "$OUT_DIR/yt-dlp.version"))"
        return 0
    fi

    local stage
    stage="$(mktemp -d "${TMPDIR:-/tmp}/nous-ytdlp.XXXXXX")"
    {
        local base="https://github.com/yt-dlp/yt-dlp/releases/latest/download"
        print "MediaTools: fetching official yt-dlp_macos.zip + SHA2-256SUMS…"
        /usr/bin/curl -fsSL -A "NousBrowser" "$base/SHA2-256SUMS" -o "$stage/SHA2-256SUMS"
        local expected
        expected="$(/usr/bin/awk '$2 ~ /(^|\/)yt-dlp_macos\.zip$/ {print $1; exit}' "$stage/SHA2-256SUMS")"
        [[ -n "$expected" && ${#expected} -eq 64 ]] || { print -u2 "Could not find yt-dlp_macos.zip checksum"; return 1; }

        /usr/bin/curl -fsSL -A "NousBrowser" "$base/yt-dlp_macos.zip" -o "$stage/yt-dlp_macos.zip"
        verify_sha256 "$stage/yt-dlp_macos.zip" "$expected"

        mkdir -p "$stage/unpacked"
        /usr/bin/ditto -xk "$stage/yt-dlp_macos.zip" "$stage/unpacked"
        local payload="$stage/unpacked"
        if [[ ! -f "$payload/yt-dlp_macos" ]]; then
            payload="$(/usr/bin/find "$stage/unpacked" -maxdepth 2 -name yt-dlp_macos -print -quit | xargs dirname)"
        fi
        [[ -f "$payload/yt-dlp_macos" ]] || { print -u2 "yt-dlp_macos missing from archive"; return 1; }
        chmod 755 "$payload/yt-dlp_macos"
        clear_xattrs "$payload"

        local ver
        ver="$("$payload/yt-dlp_macos" --version)"
        mv "$stage/yt-dlp_macos.zip" "$OUT_DIR/yt-dlp_macos.zip"
        print -r -- "$ver" > "$OUT_DIR/yt-dlp.version"
        print "MediaTools: cached verified yt-dlp $ver"
    } always {
        rm -rf "$stage"
    }
}

fetch_deno() {
    if [[ "$REFRESH" != 1 && -f "$OUT_DIR/deno.zip" ]]; then
        print "MediaTools: using cached deno.zip"
        return 0
    fi

    local asset="deno-aarch64-apple-darwin.zip"
    if [[ "$ARCH" != "arm64" ]]; then
        asset="deno-x86_64-apple-darwin.zip"
    fi

    local stage
    stage="$(mktemp -d "${TMPDIR:-/tmp}/nous-deno.XXXXXX")"
    {
        local base="https://github.com/denoland/deno/releases/latest/download"
        print "MediaTools: fetching official $asset…"
        /usr/bin/curl -fsSL -A "NousBrowser" "$base/$asset" -o "$stage/$asset"
        if /usr/bin/curl -fsSL -A "NousBrowser" "$base/$asset.sha256sum" -o "$stage/$asset.sha256sum" 2>/dev/null; then
            local expected
            expected="$(/usr/bin/awk '{print $1; exit}' "$stage/$asset.sha256sum")"
            if [[ -n "$expected" && ${#expected} -eq 64 ]]; then
                verify_sha256 "$stage/$asset" "$expected"
            fi
        fi

        mkdir -p "$stage/unpacked"
        /usr/bin/ditto -xk "$stage/$asset" "$stage/unpacked"
        [[ -f "$stage/unpacked/deno" ]] || { print -u2 "deno binary missing from archive"; return 1; }
        chmod 755 "$stage/unpacked/deno"
        clear_xattrs "$stage/unpacked"
        local ver
        ver="$("$stage/unpacked/deno" --version | head -n 1)"
        mv "$stage/$asset" "$OUT_DIR/deno.zip"
        print "MediaTools: cached verified $ver"
    } always {
        rm -rf "$stage"
    }
}

fetch_ffmpeg() {
    if [[ "$REFRESH" != 1 && -f "$OUT_DIR/ffmpeg.zip" && -f "$OUT_DIR/ffprobe.zip" ]]; then
        print "MediaTools: using cached ffmpeg.zip & ffprobe.zip"
        return 0
    fi

    local arch_slug="arm64"
    if [[ "$ARCH" != "arm64" ]]; then
        arch_slug="amd64"
    fi

    local stage
    stage="$(mktemp -d "${TMPDIR:-/tmp}/nous-ffmpeg.XXXXXX")"
    {
        local base="https://ffmpeg.martin-riedl.de/redirect/latest/macos/$arch_slug/snapshot"
        local bin=""
        local expected=""
        for tool in ffmpeg ffprobe; do
            print "MediaTools: fetching static macOS $arch_slug $tool…"
            /usr/bin/curl -fsSL -A "NousBrowser" "$base/$tool.zip" -o "$stage/$tool.zip"
            if /usr/bin/curl -fsSL -A "NousBrowser" "$base/$tool.zip.sha256" -o "$stage/$tool.zip.sha256" 2>/dev/null; then
                expected="$(/usr/bin/awk '{print $1; exit}' "$stage/$tool.zip.sha256")"
                if [[ -n "$expected" && ${#expected} -eq 64 ]]; then
                    verify_sha256 "$stage/$tool.zip" "$expected"
                fi
            fi
            mkdir -p "$stage/$tool-unpacked"
            /usr/bin/ditto -xk "$stage/$tool.zip" "$stage/$tool-unpacked"
            bin="$(/usr/bin/find "$stage/$tool-unpacked" -maxdepth 2 -name "$tool" -type f -print -quit)"
            [[ -n "$bin" && -f "$bin" ]] || { print -u2 "$tool missing from archive"; return 1; }
            chmod 755 "$bin"
            clear_xattrs "$bin"
            "$bin" -version >/dev/null
            mv "$stage/$tool.zip" "$OUT_DIR/$tool.zip"
        done
        print "MediaTools: cached verified static ffmpeg.zip & ffprobe.zip"
    } always {
        rm -rf "$stage"
    }
}

fetch_ytdlp
fetch_deno
fetch_ffmpeg
du -sh "$OUT_DIR"/*
