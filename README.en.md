<p align="center">
  <img src="AppScope/resources/base/media/app_icon.png" width="108" alt="RokBot for HarmonyOS NEXT" />
</p>

<h1 align="center">RokBot for HarmonyOS NEXT</h1>

<p align="center">
  A private, self-hosted AI assistant on your own server — 100% pure native HarmonyOS NEXT multi-device client (ArkTS + ArkUI V2).
</p>

<p align="center">
  <a href="https://github.com/qq124414/RokBot-for-HarmonyOS-NEXT/releases"><img src="https://img.shields.io/badge/Release-v1.31.0-2563eb?style=flat-square" alt="Release: v1.31.0" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Noncommercial%201.0-f59e0b?style=flat-square" alt="License: RokBot Noncommercial License 1.0" /></a>
  <img src="https://img.shields.io/badge/HarmonyOS%20NEXT-API%2026%20%7C%20Stage-0a59f7?style=flat-square" alt="HarmonyOS NEXT API 26" />
  <img src="https://img.shields.io/badge/Form%20Factors-Phone%20%7C%20Foldable%20%7C%20Tri--Fold%20%7C%20Tablet%20%7C%202in1-111827?style=flat-square" alt="Form Factors" />
  <a href=".github/workflows/build-hap.yml"><img src="https://img.shields.io/badge/CI-Tests%20%26%20Build%20HAP-10b981?style=flat-square" alt="GitHub Actions HAP Build" /></a>
  <a href="https://github.com/hongfaqiu/rokbot"><img src="https://img.shields.io/badge/Upstream-hongfaqiu%2Frokbot-1f2937?style=flat-square&logo=github" alt="Upstream: hongfaqiu/rokbot" /></a>
  <a href="https://linux.do"><img src="https://img.shields.io/badge/Community-LINUX%20DO-000000?style=flat-square&logo=discourse&logoColor=white" alt="LINUX DO Community" /></a>
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <strong>English</strong> ·
  <a href="#feature-overview">Features</a> ·
  <a href="#harmonyos-next-multi-device-capabilities">HarmonyOS Capabilities</a> ·
  <a href="#end-to-end-deployment-guide-host--client">Deployment Guide</a> ·
  <a href="#first-time-pairing--model-setup">Pairing & Setup</a> ·
  <a href="#architecture--project-structure">Architecture</a> ·
  <a href="#known-limitations--unfinished-features">Limitations</a> ·
  <a href="#automated-tests--github-actions-hap-packaging">CI Packaging</a> ·
  <a href="#troubleshooting--faq">FAQ</a> ·
  <a href="#acknowledgements--community">Acknowledgements</a>
</p>

> [!IMPORTANT]
> - **Noncommercial License Only**: Published under the [RokBot Noncommercial License 1.0](LICENSE). Personal use, self-hosting, noncommercial research, and free noncommercial redistribution are permitted; **commercial use of any kind is strictly prohibited** (see [LICENSE](LICENSE) and [NOTICE](NOTICE)).
> - **Client & Companion Host**: This repository contains the **100% pure native HarmonyOS NEXT client** (zero proprietary binary or web-bundle injection). It connects to your self-hosted **RokBot Host** server from [hongfaqiu/rokbot](https://github.com/hongfaqiu/rokbot). If you run an **unmodified upstream RokBot Host**, install the bundled [`host-patch/`](host-patch/README.md) package on your Host machine (~5s live container patch, cleanly reversible) to unlock **100% of HarmonyOS NEXT server capabilities** without affecting Web, macOS, Windows, Linux, iOS, or Android clients.

---

## Feature Overview

The HarmonyOS NEXT client delivers **1:1 feature and protocol parity** with the RokBot iOS and desktop clients while keeping all conversations, files, memories, and API keys on your own server with zero telemetry.

### 1. Private Self-Hosted Connectivity & Encrypted Networking

- **No Cloud Account Required + Multi-Account Hardware Vault**: Pair via a **6-digit one-time pairing code** or sign in directly with **username + admin/member password**, with automatic `clientDeviceId` deduplication. Store up to **16 multi-Host / multi-tenant account credentials** inside `@kit.AssetStoreKit` / `HUKS` for instant one-tap account switching and swipe-to-delete management.
- **Seamless Discovery, Tailcat Auto-Fallback & Speedtest**:
  - **LAN Auto-Discovery**: Built-in `_rokbot._tcp` mDNS scanner lists nearby RokBot Host instances automatically on the pairing screen;
  - **QR Scan & Deep Links**: Scan pairing QR codes via `@kit.ScanKit`, or open `rokbot-local://`, `rblocal://`, and verified `https://app.rokbot.dev` App Links;
  - **Built-In `tailcat://` Tunnel with Automatic Public Fallback**: Automatically captures `tailcatLink` on pairing, attempts Tailcat P2P/DERP first, seamlessly falls back to the public HTTPS URL after **3.5s** if unreachable, and includes an in-app Ping/Jitter & Download/Upload speedtest card.

### 2. Multi-Protocol Model Routing & Automatic Failover

Configure providers and model routes directly inside the app (protected by in-memory admin password elevation):

- **Three Native API Formats**: `OpenAI Chat Completions` (`openai`), `OpenAI Responses` (`openai-responses`), and `Anthropic Messages` (`anthropic`).
- **Remote Catalog & Live Verification**: Fetch available models from your provider endpoint, configure reasoning effort, and run up to 125-second live streaming connectivity tests.
- **7 Scenario Routes, Per-Bot Fallbacks & Hot Reload**:
  - Assign dedicated models to **Suggestions, Summarization, Memory Extraction, Auto Review, Subagent, Automation, and Proactive Interactions (`proactive`)**;
  - Configure **per-Bot model routes** with up to **8 ordered fallback profiles** for automatic failover before output begins;
  - Inspect pending active-run reload status with admin **Force Immediate Reload** (`/local/model/reload/force`), plus `scope: "member"` personal model overrides and in-chat model switching for tenant members granted `allowModelSwitch`.

### 3. Rich Native Chat, Context Monitor & Multi-Bot Groups

- **Pure ArkUI Rich Transcript & Context Monitor**:
  - Streaming Markdown rendering (headings, checklists, tables, blockquotes, `TextDataDetector`), Cangjie-powered syntax highlighting (`@cangjie-tpc/prism_hybrid`), and streaming block/inline LaTeX math (`@cangjie-tpc/formula_hybrid`);
  - **Composer-Side Context Ring Pill & Full Inspector**: Persistent frosted ring gauge (`○ xx.x%`) beside 1-on-1 composers with in-place spring popover (4-category token breakdown, cache hit rate, effective threshold, one-tap **Compact Context**) plus a full Context Inspector sheet;
  - **Compact Message Action Popover, Free Text Selection & Multi-Select Delete**: Long-press any message for a lightweight 6-emoji + 4×2 action popover (including a dedicated cross-paragraph **Select Text** sheet and quick reply suggestions), single-message delete, and inline native `Checkbox` multi-select batch deletion;
  - **Full-Screen Composer & Long-Text-to-Document**: Expand multi-line prompts into a full-screen editor or convert long text into a document attachment in one tap;
  - Interactive tool-call trails, command approval cards, secret request cards (`Vault`), native `Button`/`Chip` interactive forms, **one-tap Automation Suggestion cards**, **Coding Workbench link cards**, corner-stacked **message reaction badges**, and **AI Settings Catalog deep-links** (`rokbot-local://settings/<id>` jumping straight to 14+ native settings sheets);
  - **Runs & Plans Task Center + Live View Step Sync**: Floating native `ProgressType.Capsule` header pill and system **Live View** tracking real plan step counts, expanding into a 2-tab (`To-do` / `History`) task drawer with completed checkmarks, run archives, and next-routine shortcut;
  - **Persona-Adaptive Proactive Interactions**: Configure global and per-Bot proactive check-in cadence, daily cap, native dual-`TimePicker` quiet hours, backoff rules, and execution history.
- **Input Suggestions v2**: Context-aware suggestion chips on composer focus (isolated per Bot), synced **Custom Phrases** management, local habit scoring, and offline draft completion.
- **Desktop-Parity Multi-Bot Groups**: Single-sheet `"To:"` member picker supporting up to **6 Bots per group**, inline new-Bot creation during selection, automatic group naming, and atomic rollback on failure.
- **Media & Hybrid Local + Server Full-Text Search**: Two-tier native image cache, `@kit.PreviewKit` swipeable gallery preview, permissionless `SaveButton` batch save to system gallery, inline native `Video` playback, and millisecond local search (`@kit.NaturalLanguageKit` + **SQLite FTS5**) fused with **server-side full-history search**.

### 4. Offline Canvas Stage, Plugin Workbench, Bot Workspace, Live VNC & Analytics

| Module | Capabilities |
| :--- | :--- |
| **Canvas Stage** | Renders interactive HTML/charts/mini-apps created by Bots inside a strict offline `@kit.ArkWeb` sandbox (external network blocked, zero JS bridges) with explicit loading-state public access buttons, link regeneration, and **custom share slugs** |
| **Plugin Marketplace & Coding Workbench *(Experimental)*** | Inspect/toggle/uninstall desktop-host plugins, browse the open **Plugin Marketplace**, manage **third-party HTTPS registries**, and launch the inline floating/split-pane **Coding Workbench (Orca)** via one-time `ui-ticket` auth |
| **Bot's Computer (Live VNC & Multi-Box Routing)** | Real-time viewing and interactive takeover of the Bot's Linux desktop container via noVNC with a native modifier key bar, **per-Bot Execution Box binding switcher** (`Follow Default`, local/remote Box, `Instabox`, `No-Box`), **Instabox cooldown status banner**, and inline connection speedtest |
| **Library, Published Apps, Connectors & Skills** | Manage long-term Bot memories, preview reference documents natively (including built-in offline sandboxed `.docx` / `.xlsx` / `.pptx` rendering via `@kit.BasicServicesKit` `zlib`), review **Published Apps & Publish Proposals**, grant MCP & connector permissions, and author/edit/rollback **Bot Skills with revision history** |
| **Automations, Vault & Audit Log** | Inspect and edit scheduled recurring routines (honoring granular tenant permissions); manage write-only tool secrets, global auto-approve rules, and the **Auto-Approve Audit Log** in a segmented native view |
| **Usage Dashboard** | Custom ArkUI `Canvas` charts showing token/request trends, model/Bot breakdowns, **admin `My Usage / All Users` scope toggle with per-user breakdown**, **average/P50 TTFT & decode-only output `tok/s`**, and per-call latency logs |
| **Tenant RBAC, Synced Sidebar & About** | Enforces granular member permissions (`createBots`, `maxBots`, voice, computer, automations), syncs collapsible `sidebarSections` across devices, and provides a standalone About RokBot & Noncommercial Disclaimer page |
| **Migration Wizard** | Preview and idempotently import Bots, memories, skills, and routines from legacy setups |

### 5. Real-Time Voice, Quad-Channel Push & Hardware Security

- **24kHz Real-Time Voice Calls 2.0 & TextReader**: Full-duplex voice calls with hardware acoustic echo cancellation (AEC), 550ms turn detection, and 960ms jitter pre-buffering; supports **per-Bot voice selection, `0.5x–2.0x` speech rate slider/presets, live sample preview, persistent voice-call receipt cards, and per-turn audio replay**, alongside `@kit.SpeechKit` `TextReader` floating playback controls.
- **Flexible Push Channels**: Supports **Huawei Push Kit** system push as well as self-hosted **Bark**, **ntfy**, and **custom Webhooks**.
- **Hardware Keystore & Biometric App Lock**: Credentials are encrypted in `@kit.AssetStoreKit` / `HUKS`; `@kit.UserAuthenticationKit` Face/Fingerprint app lock protects the main app, Share Extension, and Celia Intents (auto-relocking on background).

---

## HarmonyOS NEXT Multi-Device Capabilities

| Form Factor | Target Devices | Adaptive Workspace Layout |
| :--- | :--- | :--- |
| **Bar Phone / Cover Screen** | Mate 70 / Pura 80 | **1-Pane Stack Navigation** with gesture back and automatic keyboard/avoid-area insets |
| **Bi-Fold / Wide Foldable** | Mate X6 / Pura X | **2-Pane Split View** with persistent grouped conversation list + live transcript stage |
| **Tri-Fold / Tablet / 2-in-1 PC** | Mate XT / MatePad Pro / MateBook Fold | **3-Pane Productivity Studio**: conversation sidebar + chat stage + side-by-side Canvas / Library / Live VNC pane |

- **Live View & Status-Bar Capsule (`@kit.LiveViewKit`)** for active voice calls and long-running background tasks.
- **Super Hub & Unified Drag-and-Drop (`@kit.ArkData` UDMF)** to drag images/files straight into the composer or drag code blocks/generated images out to other apps.
- **Tap-to-Share & Air Gestures (`@kit.ShareKit` `harmonyShare`)** for proximity sharing across HarmonyOS devices.
- **Cross-Device Camera & Smart Document Scanner (`@kit.ServiceCollaborationKit` + `@kit.VisionKit`)** to capture photos/scans from a nearby HarmonyOS phone directly into tablet/PC chats.
- **2×2 & 2×4 Home Screen Widgets (`@kit.FormKit`)**, **System Share Extension (`ShareExtensionAbility`)**, **Celia Intents (`@kit.IntentsKit`)**, and **Weak-Network Handover Prediction (`@kit.NetworkBoostKit`)**.

---

## End-to-End Deployment Guide (Host + Client)

### Part 1: Deploy the Companion RokBot Host Server

Prepare a Linux (`amd64` recommended; see note below for `arm64`) or macOS machine with **Docker Engine 26.0+**, **Docker Compose v2.26+**, and **Python 3.9+**:

```bash
# 1. Clone the main RokBot repository
git clone https://github.com/hongfaqiu/rokbot.git rokbot-src
cd rokbot-src/host

# 2. Check Docker, Compose, architecture, and desktop environment
python3 deploy.py doctor

# 3. Initialize ~/rokbot/.env
# Option A: Localhost binding (default 127.0.0.1:18080 — best when using Tailcat or an HTTPS reverse proxy)
python3 deploy.py init

# Option B: Direct LAN Wi-Fi access from your HarmonyOS device (replace 192.168.1.100 with your server's LAN IP)
# python3 deploy.py init --listen 0.0.0.0:18080 --public-url http://192.168.1.100:18080

# 4. Build and start the Host and sandboxed Linux desktop (box) containers
python3 deploy.py up

# 5. Print the one-time setup key
python3 deploy.py setup-key
```

> [!NOTE]
> - **ARM64 / Apple Silicon Servers**: The `host` container runs natively on `arm64`, whereas the `box` desktop container is `amd64`. Enable QEMU/binfmt on Linux (`sudo apt install -y qemu-user-static binfmt-support && sudo update-binfmts --enable qemu-x86_64`) or Rosetta on macOS, or run `--host-only` on ARM and place the desktop node on an `amd64` machine (see `host/README.md` in the main repo).
> - **Public Network Security**: Docker port mappings bypass host firewalls such as `ufw`. Never expose plain HTTP `:18080` directly to the public internet—use built-in **Tailcat** or an **HTTPS reverse proxy**.

Open `http://<server-ip>:18080/admin`, enter the `setup-key` to set your **admin password (12–128 chars)**, and optionally generate a **6-digit pairing code** under **Devices & Notifications**.

#### Install the HarmonyOS NEXT Host Patch Package ([`host-patch/`](host-patch/README.md) `v2.0.1`, Recommended)

Unmodified upstream `hongfaqiu/rokbot` does not yet ship HarmonyOS-specific routes and allowlists. The minimal 7-overlay, zero-dependency, idempotent [`host-patch/`](host-patch/README.md) bundle patches either a **running `rokbot-host` container** or an **upstream source checkout** (compatible with both `ab488ba` and latest upstream `f998b54+`, with `node --check` validation and automatic rollback) while leaving Web, macOS, Windows, Linux, iOS, Android, and `python3 deploy.py update` 100% unaffected:

- `harmonyos` device identity, installation deduplication, and `/admin` pairing QR generation (`?qr=1`);
- Remote `box` (`RemoteBox` & multi-box `RoutedSandBox`) `/workspace` streaming range reads and attachment preview fallback;
- `harmonyos` inline VNC `Origin: null` WebSocket allowlist;
- Background subagent & shell recovery status merge (preserving upstream `vncUrl` window metadata);
- **Runs & Plans Ledger (`run-ledger`)**: Per-run plan/task tracking and run history (`GET /local/tasks/:agentId?history=1`) driving header capsules, the task drawer, and HarmonyOS Live View step progress;
- `/local/vault`, `/local/auto-approve-rules`, `/local/auto-approve-audit`, `/local/boxes`, & `/local/bots/:botId/box` endpoints (with multi-tenant admin RBAC);
- **Huawei Push Kit** (AGC service-account PS256 JWT + Push REST v3) with foreground SSE stream suppression & 20s deduplication;
- `/local/updates/harmony.json` ECDSA P-256 signed `.hap` / `.app` hosting with HTTP Range resume.

> [!WARNING]
> **What features are missing if you skip `host-patch` on an unmodified upstream RokBot Host?**
> Core functionality (6-digit code / password pairing, streaming chat, multi-protocol model routing, Input Suggestions v2, multi-Bot groups, Canvas Stage, Library/Memories/Skills/Automations, real-time voice calls & TextReader, usage analytics, migration wizard, and Bark / ntfy / Webhook push) **still works out of the box**, but **7 HarmonyOS-specific capabilities will be missing or degraded**:
>
> | Feature Area | Behavior on Unpatched Vanilla Host | With `host-patch` Installed |
> | :--- | :--- | :--- |
> | **Vault, Audit Log & Per-Bot Box Routing** | `/local/vault`, `/local/auto-approve-rules`, `/local/auto-approve-audit`, and `/local/boxes` are absent and return `404` (centralized secret/rule/audit management and in-app per-Bot Execution Box switching are unavailable) | Fully supported (catalog read + multi-tenant admin RBAC on writes/audit) |
> | **Huawei Push Kit** | Vanilla Host rejects `huaweiToken` (`400`) and lacks AGC config UI (client falls back to disabling Huawei Push; must use Bark / ntfy / Webhook instead) | Native Huawei Push REST v3 + foreground SSE suppression + 20s deduplication |
> | **In-App `.hap` Self-Hosted Updates** | Vanilla `/admin` cannot upload `.hap` / `.app` packages and `/local/updates/harmony.json` returns `404` | Signed manifest + HTTP Range resumable `.hap` delivery |
> | **"Bot's Computer" Inline VNC** | Vanilla `NATIVE_APP_VNC_PLATFORMS` only allows `Origin: null` upgrades for `ios` and `android`; HarmonyOS ArkWeb VNC connections can fail with `403` | `harmonyos` explicitly allowlisted for inline VNC |
> | **Remote Box `/workspace` Previews** | Unmanaged sandbox files (`sourcePath` under `/workspace`) and local HTML cards lack `readWorkspaceRange` fallback and fail with `404` | Direct chunked range reads from local & remote `box` workspaces |
> | **Admin Pairing QR & Device Kind** | `/admin` omits `pairUri` QR codes on pairing keys; `harmonyos` platform is unrecognized so fallback pairing lists the phone as a generic `desktop` device | Pairing QR codes in `/admin` + native `harmonyos` device badge |
> | **Background Recovery Indicators** | `getSubagents` / `listAgents` omit `rokbotBackgroundRecovery` running tasks in sidebar indicators | Merges upstream subagent windows with background shell recovery state |

**Option 1: Patch a Running Upstream Container In-Place (~5s, zero `box` downtime, no host Node.js required)**

```bash
# Pack locally and copy to your RokBot Host server
bash host-patch/pack.sh
scp host-patch/rokbot-harmony-host-patch.tar.gz root@<your-server>:/tmp/

# Apply on the server (auto-detects rokbot-host container & .env, backs up original image)
ssh root@<your-server>
cd /tmp && tar -xzf rokbot-harmony-host-patch.tar.gz && cd rokbot-harmony-host-patch
sudo bash install.sh

# Check status or cleanly revert to the original unpatched image anytime
sudo bash install.sh --status
# sudo bash install.sh --uninstall
```

**Option 2: Patch an Upstream Source Checkout (for `deploy.py up / update`)**

```bash
bash /tmp/rokbot-harmony-host-patch/install.sh --source /path/to/rokbot-src
cd /path/to/rokbot-src/host && python3 deploy.py up

# Restore a clean git working tree (zero diff) before running git pull:
# bash /tmp/rokbot-harmony-host-patch/install.sh --uninstall --source /path/to/rokbot-src
```

---

### Part 2: Build, Sign & Install the HarmonyOS NEXT Client

> **Why can't unsigned `.hap` files be sideloaded directly?**
> Retail HarmonyOS NEXT devices enforce code signing and require personal debug builds to include your device UDID inside a signed `.p7b` profile. **Method 1 (DevEco Studio Automatic Signing)** handles everything in a few clicks.

#### Method 1: One-Click Install via DevEco Studio (Recommended for Personal Use)

1. Install **DevEco Studio** with **HarmonyOS SDK `26.0.0` / `26.0.1`**.
2. Clone `https://github.com/qq124414/RokBot-for-HarmonyOS-NEXT.git` and open the repository root in DevEco Studio.
3. Enable **USB Debugging / Wireless Debugging** on your HarmonyOS NEXT device and connect it.
4. Go to **File → Project Structure → Project → Signing Configs**, sign in with your Huawei ID, and check **Automatically generate signature** (generated certificates are ignored by `.gitignore`).
   - *Tip: If `bundleName` (`"dev.rokbot.local"` in `AppScope/app.json5`) conflicts on Huawei's portal, change it to a unique identifier under your account (e.g. `"dev.rokbot.personal"`).*
5. Click **Run (`entry`)** in the toolbar to install and launch on your device.

#### Method 2: Headless CLI Build + `hdc install`

**1) *(Optional)* Build `libRokTailcat.so` for `tailcat://` Encrypted Tunneling**

`entry/src/main/cpp/napi_init.cpp` loads `libRokTailcat.so` lazily via `dlopen`. **You can skip this step and build immediately for LAN HTTP / public HTTPS usage.** To enable `tailcat://`:

```bash
python3 /path/to/rokbot-src/host/network/build-tailcat.py --target ohos-arm64 --output ./dist/network
mkdir -p ./entry/libs/arm64-v8a
cp ./dist/network/libRokTailcat.so ./entry/libs/arm64-v8a/libRokTailcat.so
```

**2) Install OHPM Dependencies & Compile `.hap`**

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
export PATH="/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin:/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin:/Applications/DevEco-Studio.app/Contents/tools/node/bin:$PATH"

ohpm install --all
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon
```

**3) Install a Signed Package via `hdc`**

```bash
/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc install -r \
  entry/build/default/outputs/default/entry-default-signed.hap
```

#### Method 3: Cloud Packaging via GitHub Actions & In-App Updates

Configure your signing Secrets on a fork (see below) to produce ready-to-install `*-signed.hap` packages on every push or `v*` tag, or serve signed updates from your Host via the `rokbot-harmony-update/v1` manifest with streaming SHA-256 verification.

---

## First-Time Pairing & Model Setup

1. **Pair with Your Host**: Launch the app and tap your auto-discovered LAN Host card, scan the pairing QR code, or enter your `https://`, `http://` *(toggle **Allow Insecure HTTP** for LAN HTTP)*, or `tailcat://` address along with a **6-digit pairing code** or **admin password**.
2. **Configure Models**: Open **Settings → Model Config** (or `/admin?view=model` on the web), add an `openai`, `openai-responses`, or `anthropic` provider, fetch the model catalog, run a live test, and assign default + 6 scenario routes.
3. **Enable Widgets, Push & App Lock**: Pinch the HarmonyOS home screen or long-press the app icon to add `2×2` / `2×4` service widgets, configure Huawei Push / Bark / ntfy / Webhook notifications, and enable biometric App Lock under **Settings → Privacy & Security**.

---

## Architecture & Project Structure

```mermaid
flowchart LR
  subgraph Entry["entry Module (ArkUI V2 & System Extensions)"]
    Shell["WorkspaceShell (1/2/3-Pane Adaptive + route_map.json 23 Pages)"]
    Components["components/* (Pure UI via DIP Bridge, Zero Store Imports)"]
    Store["state/* (Domain Stores / LiveView / Widget Bridge)"]
    Ext["FormExtension / ShareExtension / InsightIntents"]
    Napi["librokbot_native.so (C++17 NAPI & VNC Loopback Proxy)"]
  end

  subgraph Core["commons/core Module (@rokbot/core Standalone HAR)"]
    Api["api/* (Transcript / Model Routing / Chunked Files / Workspace)"]
    Net["network/* (HostHttp / SseStreamClient / mDNS / NetworkBoost)"]
    Storage["store/* (SQLite FTS5 Search / HUKS & AssetStore Crypto)"]
    Media["media/* (24kHz AEC Voice / TextReader / SHA-256 Updater)"]
  end

  Tailcat["libRokTailcat.so (Optional Go Tunnel via Lazy dlopen)"]
  Host["Self-Hosted RokBot Host (Docker: host + box)"]

  Shell --> Components
  Shell --> Store
  Ext --> Store
  Store --> Core
  Core --> Napi
  Napi -. "Optional runtime dlopen" .-> Tailcat
  Net <-->|"HTTPS / SSE / mDNS / tailcat://" | Host
```

```text
.
├── AppScope/                # App metadata (app.json5, app icon, global string resources)
├── commons/core/            # @rokbot/core HAR (UI-free protocol, SQLite FTS5, HUKS crypto, media, TaskPool)
├── entry/                   # Main HAP module (ArkUI V2 features, widgets, share/intent extensions, C++ NAPI)
├── hvigor/                  # Hvigor build configuration
├── host-patch/              # Zero-side-effect Host server patch bundle (live container & source modes + rollback)
├── tests/                   # Device-free Node.js unit & architecture parity test suite (210 assertions)
├── .github/workflows/       # Fast test gate (ci.yml) & automated HAP build/release pipeline (build-hap.yml)
├── code-linter.json5        # Official HarmonyOS ArkTS static analysis configuration
├── LICENSE                  # RokBot Noncommercial License 1.0
└── NOTICE                   # Upstream attribution & third-party open-source component notices
```

---

## Known Limitations & Unfinished Features

The following capabilities are **currently incomplete, require external build artifacts, or are constrained by HarmonyOS NEXT platform boundaries**:

1. **`libRokTailcat.so` Native Tunnel Binary Not Bundled & OHOS Target Not Yet Merged Upstream**:
   - Because binary `.so` artifacts are excluded from source control, a fresh build without `libRokTailcat.so` **cannot use `tailcat://` encrypted tunnels or the local Go VNC loopback proxy (`RBProxyStart`)** (use LAN HTTP or public HTTPS instead, with `host-patch` enabled for direct VNC).
   - Upstream `hongfaqiu/rokbot`'s `host/network/build-tailcat.py` has not yet merged `--target ohos-arm64` (`ohos.go` / `ohos_proxy.go`); packaging a standalone OHOS Tailcat build patch / prebuilt release artifact is still in progress.
2. **Desktop-Only Admin & Authoring Workflows**:
   - **Custom Named Sidebar Folder Creation & Drag Reordering**: Collapsible sidebar group states (`sidebarSections`) sync across devices, while creating/reordering arbitrary custom desktop folders remains desktop/web-only;
   - **AI Avatar Image Generation**: Supports photo picker uploads and built-in geometric avatar styles, but lacks the UI entry to generate Bot avatars via the Host image model;
   - **In-App Multi-Tenant User Creation/Deletion**: Multi-account hardware vault switching, granular member permissions (`createBots`, `maxBots`, `allowModelSwitch`, etc.), and password changes work in-app, while creating/removing tenant users still requires the Host `/admin` web console;
   - **Meeting Transcription Assistant (Meetings / Local Pitman)**: Not ported.
3. **No On-Device Shell / Computer-Use / Local Desktop App Bridges**:
   - Due to HarmonyOS NEXT sandboxing, desktop-only local execution (`/local-exec`), local screen/input takeover, browser cookie sync, and local Obsidian/Mail/Messages bridges are not supported—all Bot code and desktop actions execute inside the server's `box` container.
4. **No Silent Self-Upgrade Installation**:
   - On retail HarmonyOS NEXT devices, after downloading and SHA-256 verifying a `.hap` update from the Host, the app hands the file to the system share sheet (`systemShare`) rather than silently replacing itself, and the new `.hap` must match the installed signing certificate and device UDID `.p7b` profile.
5. **Huawei Push Kit & App Linking Require Personal AGC Re-Registration When Re-Signing**:
   - Changing `bundleName` for personal signing invalidates the default `client_id` and `https://app.rokbot.dev` App Linking association unless you register your own app in Huawei AppGallery Connect and update `entry/src/main/module.json5` (otherwise use Bark / ntfy / Webhook push and `rokbot-local://` deep links).

---

## Automated Tests & GitHub Actions HAP Packaging

### Local Test Suite

Requires **Node.js >= 22.13** (`node:test`, `node:sqlite`, and native TypeScript type-stripping):

```bash
node --test "tests/*.test.mjs"
```

### GitHub Actions CI & HAP Packaging ([build-hap.yml](.github/workflows/build-hap.yml))

- **[ci.yml](.github/workflows/ci.yml)**: Blocks accidental commits of signing keys/binaries and runs all 210 protocol and architecture tests on every push and PR.
- **[build-hap.yml](.github/workflows/build-hap.yml)**:
  - **Zero-config default**: Installs HarmonyOS NEXT Command Line Tools, caches `~/.ohpm`, compiles Release ArkGuard-obfuscated `*-unsigned.hap` + `.sha256`, and uploads them to **Actions Artifacts**.
  - **Tag-triggered Releases**: Pushing a `v*` tag (e.g. `git tag v1.31.0 && git push origin v1.31.0`) automatically publishes `.hap`, `rokbot-harmony-host-patch.tar.gz`, and `.sha256` assets to **GitHub Releases**.
  - **Optional Signing & Tailcat Secrets/Variables** (`Settings → Secrets and variables → Actions`):
    - **Secrets**: `OHOS_SIGN_P12_BASE64`, `OHOS_SIGN_CERT_BASE64`, `OHOS_SIGN_PROFILE_BASE64`, `OHOS_SIGN_STORE_PASSPHRASE`, `OHOS_SIGN_KEY_ALIAS`, `OHOS_SIGN_KEY_PASSPHRASE` (produces verified `*-signed.hap` via `hap-sign-tool.jar`).
    - **Variables**: `TAILCAT_SO_URL` and `TAILCAT_SO_SHA256` (fetches and verifies `libRokTailcat.so` before packaging).

---

## Troubleshooting & FAQ

- **Cannot discover or reach LAN Host from phone**: `python3 deploy.py init` defaults to `127.0.0.1:18080`. Re-initialize or edit `~/rokbot/.env` to bind your LAN IP / `0.0.0.0:18080`, allow the port in your LAN firewall, and enable **Allow Insecure HTTP** on the pairing screen when using plain `http://`.
- **Cannot install `unsigned.hap` directly on a retail phone**: Retail HarmonyOS NEXT devices require signed packages containing your device UDID in the `.p7b` profile. Sign automatically in DevEco Studio or configure your own signing Secrets in GitHub Actions.
- **Blank desktop inside "Bot's Computer"**: Ensure `ROKBOT_VNC_URL` in your Host `.env` points to `http://box:6081` (not `6080`), then run `python3 deploy.py update`.
- **Push notifications with custom `bundleName`**: Switch to built-in **Bark / ntfy / Webhook** under **Settings → Notifications**, or replace `client_id` in `entry/src/main/module.json5` with your own Huawei AppGallery Connect app ID.
- **404 on Vault / in-app `.hap` updates, missing pairing QR code, remote Box `/workspace` preview failure, or Huawei Push 400 on vanilla Host**: Unmodified upstream `hongfaqiu/rokbot` omits HarmonyOS-only endpoints and `harmonyos` platform allowlists. Run `sudo bash install.sh` from [`host-patch/`](host-patch/README.md) on your Host server to enable all of them in ~5 seconds without affecting other clients (`sudo bash install.sh --uninstall` reverts cleanly).

---

## Acknowledgements & Community

- **Upstream Project**: Built for and powered by the self-hosted **[hongfaqiu/rokbot](https://github.com/hongfaqiu/rokbot)** Host server and protocol ecosystem, with gratitude to its upstream foundations **[ProkBot](https://gitee.com/ahaduoduoduo/ProkBot)**, **[ferretgeek/prokbot-plus](https://github.com/ferretgeek/prokbot-plus)**, and `rakazo`'s self-hosting work.
- **Community Recognition**: Proudly linked with and grateful to the **[LINUX DO](https://linux.do)** community.

## Contributing, Security & License

- Contribution rules: [CONTRIBUTING.md](CONTRIBUTING.md) · Private vulnerability reporting: [SECURITY.md](SECURITY.md).
- Licensed under the **[RokBot Noncommercial License 1.0](LICENSE)** (upstream derived portions remain under the [ProkBot Noncommercial License 1.0](LICENSES/ProkBot-Noncommercial-1.0.txt)). **Commercial use is prohibited.** Third-party notices are listed in [NOTICE](NOTICE).
- RokBot is an independent self-hosted community project and is not affiliated with or endorsed by Huawei, xAI, Grok Bot, or Cursor / Anysphere.
