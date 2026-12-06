#!/usr/bin/env bash
# Package harmony-next/host-patch into a standalone distributable tarball.
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
OUT_FILE="${1:-$SCRIPT_DIR/rokbot-harmony-host-patch.tar.gz}"

TMP_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/harmony-patch-pack.XXXXXX")"
trap 'rm -rf -- "$TMP_STAGE"' EXIT

mkdir -p "$TMP_STAGE/rokbot-harmony-host-patch"
cp "$SCRIPT_DIR/install.sh" "$SCRIPT_DIR/patch-host.mjs" "$SCRIPT_DIR/README.md" "$TMP_STAGE/rokbot-harmony-host-patch/"
cp -R "$SCRIPT_DIR/overlay" "$TMP_STAGE/rokbot-harmony-host-patch/overlay"
chmod +x "$TMP_STAGE/rokbot-harmony-host-patch/install.sh" "$TMP_STAGE/rokbot-harmony-host-patch/patch-host.mjs"

COPYFILE_DISABLE=1 tar -C "$TMP_STAGE" -czf "$OUT_FILE" rokbot-harmony-host-patch
echo "Packed standalone archive: $OUT_FILE ($(wc -c < "$OUT_FILE" | tr -d ' ') bytes)"
