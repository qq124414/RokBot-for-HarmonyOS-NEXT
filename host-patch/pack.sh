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

TAR_ARGS=(-C "$TMP_STAGE")
TAR_VER="$(tar --version 2>&1 || true)"
if [[ "$TAR_VER" == *"bsdtar"* ]]; then
  TAR_ARGS+=(--format ustar --no-xattrs --no-mac-metadata --uid 0 --gid 0 --uname root --gname root)
elif [[ "$TAR_VER" == *"GNU tar"* ]]; then
  TAR_ARGS+=(--format=ustar --no-xattrs --owner=0 --group=0)
fi

COPYFILE_DISABLE=1 COPY_EXTENDED_ATTRIBUTES_DISABLE=1 \
  tar "${TAR_ARGS[@]}" -czf "$OUT_FILE" rokbot-harmony-host-patch
echo "Packed standalone archive: $OUT_FILE ($(wc -c < "$OUT_FILE" | tr -d ' ') bytes)"
