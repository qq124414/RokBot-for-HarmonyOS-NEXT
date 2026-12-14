#!/usr/bin/env bash
# RokBot HarmonyOS NEXT Host Patch Installer
#
# Supports two zero-side-effect installation modes on any RokBot Host machine:
#   1) Live Container Mode (default): patches the running rokbot-host image in ~5s,
#      keeps rokbot-box running without interruption, preserves deploy.py lineage/volumes,
#      and saves an instant rollback tag.
#   2) Source Mode (--source <dir>): idempotently patches an upstream rokbot checkout
#      before `python3 host/deploy.py up` or `update` (and reverts cleanly before `git pull`).

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

ACTION="install"
MODE=""
TARGET_CONTAINER=""
PROJECT_NAME=""
HOME_DIR=""
ENV_FILE=""
SOURCE_DIR=""

usage() {
  cat <<'EOF'
Usage:
  bash install.sh [OPTIONS]

Actions:
  (default)              Apply HarmonyOS NEXT Host patch
  --status               Check whether container or source tree is patched
  --uninstall            Cleanly revert container or source tree to original upstream state
  -h, --help             Show this help message

Target Selection:
  --container <name>     Patch a live running Host container (auto-detected if omitted, e.g. rokbot-host-1)
  --project <name>       Docker Compose project name (default: auto-detected from container, or "rokbot")
  --home <dir>           deploy.py instance directory containing .env (default: ~/rokbot if present)
  --env-file <file>      Explicit path to .env file for Docker Compose
  --source <dir>         Patch an upstream rokbot (or rokbot/host) source directory on disk instead of container

Examples:
  # 1. Patch a running original RokBot Host container in-place (recommended, ~5s, zero box downtime):
  sudo bash install.sh

  # 2. Check patch status:
  sudo bash install.sh --status

  # 3. Roll back container to exact unpatched upstream image:
  sudo bash install.sh --uninstall

  # 4. Patch source checkout before `python3 host/deploy.py update`:
  bash install.sh --source /root/rokbot/src
  bash install.sh --uninstall --source /root/rokbot/src
EOF
}

fail() {
  echo "[harmony-patch] ERROR: $*" >&2
  exit 1
}

info() {
  echo "[harmony-patch] $*"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --status) ACTION="status"; shift ;;
    --uninstall|--revert) ACTION="uninstall"; shift ;;
    --container) TARGET_CONTAINER="${2:-}"; MODE="container"; shift 2 ;;
    --project) PROJECT_NAME="${2:-}"; shift 2 ;;
    --home) HOME_DIR="${2:-}"; shift 2 ;;
    --env-file) ENV_FILE="${2:-}"; shift 2 ;;
    --source) SOURCE_DIR="${2:-}"; MODE="source"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Unknown option: $1 (use --help)" ;;
  esac
done

if [[ -z "$MODE" ]]; then
  if [[ -n "$SOURCE_DIR" ]]; then
    MODE="source"
  else
    MODE="container"
  fi
fi

# Run patch-host.mjs on a local directory using host Node >=20 or fallback Docker Node 22.
run_node_patch_on_dir() {
  local flag="$1"
  local target_dir="$2"
  local abs_target
  abs_target="$(cd -- "$target_dir" && pwd)"

  if command -v node >/dev/null 2>&1; then
    local major
    major="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
    if [[ "$major" -ge 20 ]]; then
      node "$SCRIPT_DIR/patch-host.mjs" "$flag" "$abs_target"
      return $?
    fi
  fi

  command -v docker >/dev/null 2>&1 || fail "Neither Node.js >=20 nor Docker was found on this machine."
  local helper_img=""
  for candidate in "rokbot-host:local" "rokbot-box-input:f998b54" "rokbot-box-input:7891cb0" "node:22-bookworm-slim"; do
    if docker image inspect "$candidate" >/dev/null 2>&1; then
      helper_img="$candidate"
      break
    fi
  done
  [[ -n "$helper_img" ]] || helper_img="node:22-bookworm-slim"
  local node_bin="node"
  if [[ "$helper_img" == rokbot-* ]]; then
    node_bin="/exec-daemon/node"
  fi

  docker run --rm \
    --user "$(id -u):$(id -g)" \
    --entrypoint "$node_bin" \
    -v "$SCRIPT_DIR:/patch:ro" \
    -v "$abs_target:/target" \
    "$helper_img" \
    /patch/patch-host.mjs "$flag" /target
}

if [[ "$MODE" == "source" ]]; then
  [[ -n "$SOURCE_DIR" ]] || fail "--source requires a directory path"
  [[ -d "$SOURCE_DIR" ]] || fail "Directory does not exist: $SOURCE_DIR"
  case "$ACTION" in
    status)
      run_node_patch_on_dir --status "$SOURCE_DIR"
      ;;
    uninstall)
      info "Reverting HarmonyOS NEXT patch from source tree: $SOURCE_DIR"
      run_node_patch_on_dir --revert "$SOURCE_DIR"
      info "Source tree restored cleanly."
      ;;
    install)
      info "Applying HarmonyOS NEXT patch to source tree: $SOURCE_DIR"
      run_node_patch_on_dir --apply "$SOURCE_DIR"
      info "Done. You can now build/upgrade via: python3 host/deploy.py update ..."
      ;;
  esac
  exit 0
fi

# ==========================
# Live Container Mode
# ==========================
command -v docker >/dev/null 2>&1 || fail "Docker CLI not found."

detect_host_container() {
  if [[ -n "$TARGET_CONTAINER" ]]; then
    docker container inspect "$TARGET_CONTAINER" >/dev/null 2>&1 || fail "Container not found: $TARGET_CONTAINER"
    echo "$TARGET_CONTAINER"
    return
  fi
  local filter_args=(--filter "label=com.docker.compose.service=host")
  if [[ -n "$PROJECT_NAME" ]]; then
    filter_args+=(--filter "label=com.docker.compose.project=$PROJECT_NAME")
  fi
  local found
  found="$(docker ps -a "${filter_args[@]}" --format '{{.Names}}' | head -n 1)"
  if [[ -z "$found" ]]; then
    if docker container inspect "rokbot-host-1" >/dev/null 2>&1; then
      found="rokbot-host-1"
    fi
  fi
  [[ -n "$found" ]] || fail "Could not auto-detect RokBot host container. Pass --container <name> or --source <dir>."
  echo "$found"
}

CONTAINER="$(detect_host_container)"
PROJECT="$(docker inspect -f '{{ index .Config.Labels "com.docker.compose.project" }}' "$CONTAINER")"
COMPOSE_FILES_RAW="$(docker inspect -f '{{ index .Config.Labels "com.docker.compose.project.config_files" }}' "$CONTAINER")"
COMPOSE_WORKDIR="$(docker inspect -f '{{ index .Config.Labels "com.docker.compose.project.working_dir" }}' "$CONTAINER")"
CURRENT_IMAGE_ID="$(docker inspect -f '{{ .Image }}' "$CONTAINER")"
PATCHED_LABEL="$(docker image inspect -f '{{ index .Config.Labels "dev.rokbot.harmony-patched" }}' "$CURRENT_IMAGE_ID" 2>/dev/null || true)"
PATCHED_VERSION="$(docker image inspect -f '{{ index .Config.Labels "dev.rokbot.harmony-patch-version" }}' "$CURRENT_IMAGE_ID" 2>/dev/null || true)"
BASE_LABEL_IMAGE="$(docker image inspect -f '{{ index .Config.Labels "dev.rokbot.harmony-base-image" }}' "$CURRENT_IMAGE_ID" 2>/dev/null || true)"

[[ -n "$PROJECT" ]] || PROJECT="${PROJECT_NAME:-rokbot}"
BACKUP_TAG="rokbot-harmony-orig:${PROJECT}"

resolve_env_file() {
  if [[ -n "$ENV_FILE" ]]; then
    [[ -f "$ENV_FILE" ]] || fail "Specified --env-file not found: $ENV_FILE"
    echo "$ENV_FILE"
    return
  fi
  local candidates=()
  [[ -n "$HOME_DIR" ]] && candidates+=("$HOME_DIR/.env")
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" && -r /etc/passwd ]]; then
    local sudo_home
    sudo_home="$(awk -F: -v u="$SUDO_USER" '$1 == u { print $6; exit }' /etc/passwd)"
    [[ -n "$sudo_home" ]] && candidates+=("$sudo_home/rokbot/.env")
  fi
  candidates+=("$HOME/rokbot/.env" "/root/rokbot/.env")
  [[ -n "$COMPOSE_WORKDIR" ]] && candidates+=("$COMPOSE_WORKDIR/.env")
  for c in "${candidates[@]}"; do
    if [[ -f "$c" ]]; then
      echo "$c"
      return
    fi
  done
  echo ""
}

DETECTED_ENV_FILE="$(resolve_env_file)"

resolve_host_tag() {
  local env_img=""
  if [[ -n "$DETECTED_ENV_FILE" && -f "$DETECTED_ENV_FILE" ]]; then
    env_img="$(awk -F= '/^[[:space:]]*(ROKBOT_HOST_IMAGE|GROKBOT_HOST_IMAGE)[[:space:]]*=/ {gsub(/^[[:space:]"'\'']+|[[:space:]"'\'']+$/, "", $2); if ($2 != "") print $2}' "$DETECTED_ENV_FILE" | tail -n 1)"
  fi
  if [[ -n "$env_img" && ! "$env_img" =~ ^sha256: ]]; then
    echo "$env_img"
    return
  fi
  echo "rokbot-host:local"
}

HOST_TAG="$(resolve_host_tag)"

build_compose_cmd() {
  COMPOSE_CMD=(docker compose)
  if [[ -n "$DETECTED_ENV_FILE" ]]; then
    COMPOSE_CMD+=(--env-file "$DETECTED_ENV_FILE")
  fi
  COMPOSE_CMD+=(-p "$PROJECT")
  if [[ -n "$COMPOSE_FILES_RAW" ]]; then
    IFS=',' read -r -a files_arr <<< "$COMPOSE_FILES_RAW"
    for f in "${files_arr[@]}"; do
      if [[ -n "$f" ]]; then
        [[ -f "$f" ]] || fail "Compose config file '$f' recorded on container $CONTAINER no longer exists on disk."
        COMPOSE_CMD+=(-f "$f")
      fi
    done
  else
    fail "Container $CONTAINER has no Compose config_files label; use --source mode instead."
  fi
}

recreate_host_service() {
  local target_image_id="$1"
  build_compose_cmd
  info "Recreating service 'host' (box container stays untouched)..."
  ROKBOT_EXISTING_VOLUMES=true \
  ROKBOT_HOST_IMAGE="$target_image_id" \
  "${COMPOSE_CMD[@]}" up -d --pull never --no-deps --wait --wait-timeout 120 host
}

if [[ "$ACTION" == "status" ]]; then
  echo "Container:      $CONTAINER"
  echo "Project:        $PROJECT"
  echo "Env file:       ${DETECTED_ENV_FILE:-<none>}"
  echo "Host tag:       $HOST_TAG"
  echo "Running image:  $CURRENT_IMAGE_ID"
  echo "Harmony label:  ${PATCHED_LABEL:-0}${PATCHED_VERSION:+ (v$PATCHED_VERSION)}"
  if docker image inspect "$BACKUP_TAG" >/dev/null 2>&1; then
    echo "Backup image:   $BACKUP_TAG ($(docker image inspect -f '{{.Id}}' "$BACKUP_TAG"))"
  else
    echo "Backup image:   <none>"
  fi
  docker exec \
    -i "$CONTAINER" \
    /exec-daemon/node -e '
      import("node:fs").then(fs => {
        const overlays = [
          "server/vault.mjs",
          "server/harmony-routes.mjs",
          "server/harmony-push.mjs",
          "server/harmony-updates.mjs",
          "server/public/harmony-admin.js",
          "runtime/workspace-attachments.mjs",
          "runtime/run-ledger.mjs",
        ];
        const present = Object.fromEntries(overlays.map(rel => [rel, fs.existsSync("/opt/rokbot/" + rel)]));
        const allPresent = Object.values(present).every(Boolean);
        console.log(JSON.stringify({ allPresent, overlays: present }));
        process.exit(allPresent ? 0 : 1);
      });
    '
  exit $?
fi

if [[ "$ACTION" == "uninstall" ]]; then
  RESTORE_ID=""
  if [[ -n "$BASE_LABEL_IMAGE" ]] && docker image inspect "$BASE_LABEL_IMAGE" >/dev/null 2>&1; then
    RESTORE_ID="$(docker image inspect -f '{{.Id}}' "$BASE_LABEL_IMAGE")"
  elif docker image inspect "$BACKUP_TAG" >/dev/null 2>&1; then
    RESTORE_ID="$(docker image inspect -f '{{.Id}}' "$BACKUP_TAG")"
  else
    fail "No unpatched backup image found ($BACKUP_TAG). Cannot auto-revert container."
  fi

  info "Restoring $HOST_TAG -> $RESTORE_ID"
  docker image tag "$RESTORE_ID" "$HOST_TAG"
  recreate_host_service "$RESTORE_ID"
  info "Uninstalled cleanly. Container $CONTAINER is back on the unmodified upstream image."
  exit 0
fi

# Install action on live container
BASE_IMAGE_ID="$CURRENT_IMAGE_ID"
if [[ "$PATCHED_LABEL" == "1" ]]; then
  if [[ -n "$BASE_LABEL_IMAGE" ]] && docker image inspect "$BASE_LABEL_IMAGE" >/dev/null 2>&1; then
    BASE_IMAGE_ID="$(docker image inspect -f '{{.Id}}' "$BASE_LABEL_IMAGE")"
    docker image tag "$BASE_IMAGE_ID" "$BACKUP_TAG"
    info "Container is already patched; rebuilding cleanly on top of exact base $BASE_IMAGE_ID..."
  elif docker image inspect "$BACKUP_TAG" >/dev/null 2>&1; then
    BASE_IMAGE_ID="$(docker image inspect -f '{{.Id}}' "$BACKUP_TAG")"
    info "Container is already patched; rebuilding cleanly on top of backup base $BASE_IMAGE_ID..."
  else
    BASE_IMAGE_ID="$CURRENT_IMAGE_ID"
  fi
else
  info "Saving unpatched upstream image backup as $BACKUP_TAG ($BASE_IMAGE_ID)"
  docker image tag "$BASE_IMAGE_ID" "$BACKUP_TAG"
fi

TMP_BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rokbot-harmony-patch.XXXXXX")"
CANDIDATE_TAG="rokbot-harmony-candidate:$$"
BUILD_BASE_TAG="rokbot-harmony-base:$$"
docker image tag "$BASE_IMAGE_ID" "$BUILD_BASE_TAG"
cleanup() {
  rm -rf -- "$TMP_BUILD_DIR"
  docker image rm --no-prune "$CANDIDATE_TAG" "$BUILD_BASE_TAG" >/dev/null 2>&1 || true
}
trap cleanup EXIT

cp -R "$SCRIPT_DIR/patch-host.mjs" "$SCRIPT_DIR/overlay" "$TMP_BUILD_DIR/"

cat > "$TMP_BUILD_DIR/Dockerfile" <<EOF
FROM ${BUILD_BASE_TAG}
COPY patch-host.mjs /tmp/harmony-host-patch/patch-host.mjs
COPY overlay /tmp/harmony-host-patch/overlay
RUN /exec-daemon/node /tmp/harmony-host-patch/patch-host.mjs --apply /opt/rokbot \\
 && rm -rf /tmp/harmony-host-patch /opt/rokbot/.harmony-patch-backup
LABEL dev.rokbot.harmony-patched="1" \\
      dev.rokbot.harmony-patch-version="2.0.1" \\
      dev.rokbot.harmony-base-image="${BASE_IMAGE_ID}"
EOF

info "Building patched Host image layer from $BASE_IMAGE_ID..."
docker build --pull=false -t "$CANDIDATE_TAG" "$TMP_BUILD_DIR"

NEW_IMAGE_ID="$(docker image inspect -f '{{.Id}}' "$CANDIDATE_TAG")"
info "Updating tag $HOST_TAG -> $NEW_IMAGE_ID"
docker image tag "$NEW_IMAGE_ID" "$HOST_TAG"

recreate_host_service "$NEW_IMAGE_ID"
info "HarmonyOS NEXT Host patch installed and healthy on $CONTAINER!"
