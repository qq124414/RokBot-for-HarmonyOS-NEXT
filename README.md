<p align="center">
  <img src="AppScope/resources/base/media/app_icon.png" width="108" alt="RokBot for HarmonyOS NEXT" />
</p>

<h1 align="center">RokBot for HarmonyOS NEXT</h1>

<p align="center">
  部署在你自己服务器上的私有 AI 助手 —— 100% 纯鸿蒙原生全场景客户端（ArkTS + ArkUI V2）
</p>

<p align="center">
  <a href="https://github.com/qq124414/RokBot-for-HarmonyOS-NEXT/releases"><img src="https://img.shields.io/badge/Release-v1.31.0-2563eb?style=flat-square" alt="Release: v1.31.0" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Noncommercial%201.0-f59e0b?style=flat-square" alt="License: RokBot Noncommercial License 1.0" /></a>
  <img src="https://img.shields.io/badge/HarmonyOS%20NEXT-API%2026%20%7C%20Stage-0a59f7?style=flat-square" alt="HarmonyOS NEXT API 26" />
  <img src="https://img.shields.io/badge/Form%20Factors-Phone%20%7C%20Foldable%20%7C%20Tri--Fold%20%7C%20Tablet%20%7C%202in1-111827?style=flat-square" alt="Form Factors" />
  <a href=".github/workflows/build-hap.yml"><img src="https://img.shields.io/badge/CI-Tests%20%26%20Build%20HAP-10b981?style=flat-square" alt="GitHub Actions HAP Build" /></a>
  <a href="https://github.com/hongfaqiu/rokbot"><img src="https://img.shields.io/badge/Upstream-hongfaqiu%2Frokbot-1f2937?style=flat-square&logo=github" alt="Upstream: hongfaqiu/rokbot" /></a>
  <a href="https://linux.do"><img src="https://img.shields.io/badge/LINUX%20DO-%E5%B7%B2%E9%93%BE%E6%8E%A5%E8%AE%A4%E5%8F%AF-000000?style=flat-square&logo=discourse&logoColor=white" alt="LINUX DO 社区已链接认可" /></a>
</p>

<p align="center">
  <strong>简体中文</strong> ·
  <a href="README.en.md">English</a> ·
  <a href="#功能全景">功能全景</a> ·
  <a href="#鸿蒙原生全场景特性">鸿蒙全场景特性</a> ·
  <a href="#完整部署指南服务端--客户端">完整部署指南</a> ·
  <a href="#首次配对与模型配置">首次配对与配置</a> ·
  <a href="#工程架构与目录结构">工程架构</a> ·
  <a href="#当前尚未补完与待完善的功能">待完善功能</a> ·
  <a href="#自动化测试与-github-actions-自动打包">CI 自动打包</a> ·
  <a href="#常见问题与排障">常见问题</a> ·
  <a href="#致谢与社区">致谢</a>
</p>

> [!IMPORTANT]
> - **非商业许可声明（Noncommercial Only）**：本项目基于 [RokBot Noncommercial License 1.0](LICENSE) 公开源码，允许个人学习、自托管与免费非商业修改分发，**严禁任何商业用途**（详见 [LICENSE](LICENSE) 与 [NOTICE](NOTICE)）。
> - **客户端与服务端关系**：本仓库为 **100% 纯鸿蒙原生客户端**（零第三方闭源安装包注入依赖），需连接你自托管的 **RokBot Host** 服务端（主仓库 [hongfaqiu/rokbot](https://github.com/hongfaqiu/rokbot)）使用。若你的服务器运行的是**未修改的官方原版 RokBot Host**，只需在宿主机一键安装本仓库附带的 [`host-patch/`](host-patch/README.md) 服务端补丁包（约 5 秒生效、支持随时无损卸载），即可在不影响 Web / macOS / Windows / Linux / iOS / Android 任一客户端的前提下开启 **100% 鸿蒙 NEXT 原生服务端能力**。

---

## 功能全景

RokBot HarmonyOS NEXT 客户端在功能与协议上 **1:1 对齐 iOS / 桌面端全量能力**，所有对话、文件、记忆与 API Key 均保存在你自己的 Host 服务器上，全端关闭遥测。

### 1. 私有连接、自动发现与异地组网

- **零云端账号依赖与多账号硬件保险库**：支持 **6 位一次性配对码** 快速绑定，或使用 **账号 + 管理员/成员密码** 直接登录；自动维护 `clientDeviceId` 避免同机重复注册。基于 `@kit.AssetStoreKit` / HUKS 硬件加密保存最多 **16 组多服务器 / 多租户账号凭据**，支持在个人页与配对页一键秒级切换或侧滑移除。
- **多方式一键接入与自动回退**：
  - **局域网自动发现**：内置 `_rokbot._tcp` mDNS 广播扫描，打开配对页自动列出同一局域网内的 Host 实例；
  - **原生智感扫码与链接唤醒**：支持 `@kit.ScanKit` 扫描配对二维码、`rokbot-local://` / `rblocal://` Scheme 唤醒及 `https://app.rokbot.dev` App Linking 直达；
  - **内置 `tailcat://` 加密隧道与公网自动回退**：配对时自动同步下发 `tailcatLink`，无需公网 IP 或端口映射即可优先尝试端到端加密直连，超时 **3.5 秒自动无缝回退公网 HTTPS URL**，并内置 Ping/抖动与上下行吞吐双向测速卡片。

### 2. 多协议模型管理与 7 大场景路由

无需打开电脑网页后台，在鸿蒙客户端内即可完成全套模型配置（操作敏感配置时通过内存态管理员密码临时提权，不在本地落盘明文密码）：

- **三大主流接口协议原生支持**：`OpenAI Chat Completions`（`openai`）、`OpenAI Responses`（`openai-responses`）、`Anthropic Messages`（`anthropic`）。
- **目录拉取与真实连通性测试**：支持一键拉取服务商远端模型列表、配置思考强度（Reasoning Effort），并发起最长 125 秒的真实流式连通测试。
- **精细化场景路由、热重载与多租户授权切换**：
  - 支持为 **输入建议、上下文压缩、记忆提取、自动审核、子 Agent、定时例程、主动互动（`proactive`）** 7 大后台场景分别指定独立模型；
  - 支持 **单 Bot 专属模型路由** 与最多 **8 级备用模型链（Fallback）**，主模型超时或报错时自动无感切至备用模型；
  - 实时感知活跃运行态下的 **模型配置待重载状态**，支持管理员一键确认 **强制立即热重载**（`/local/model/reload/force`）；多租户成员获授 `allowModelSwitch` 权限后支持以 `scope: "member"` 配置个人默认模型与单 Bot 覆盖，并在对话顶栏直接切换模型。

### 3. 沉浸式对话、上下文窗口监控与多 Bot 群聊

- **高性能原生富文本与上下文监控**：
  - 流式 Markdown 解析（多级标题、任务列表、表格、引用块、链接探测器 `TextDataDetector`）；
  - 仓颉混合引擎驱动的代码块语法高亮（`@cangjie-tpc/prism_hybrid` + 一键复制/拖拽导出）与流式行内/块级 LaTeX 数学公式渲染（`@cangjie-tpc/formula_hybrid`）；
  - **聊天框侧边上下文环形进度胶囊与明细页**：单聊输入框侧边常驻磨砂圆环胶囊（`○ xx.x%` + 数字翻滚），轻点原地弹出 Rosen 弹簧浮窗查看 4 色分类 Token 分布、缓存命中、生效压缩阈值并一键「立即压缩上下文」，支持进入「完整明细」查看自动压缩策略与展开条目；
  - **消息长按紧凑操作浮窗、自由选词与多选批量删除**：长按普通消息弹出轻量悬浮操作栏（6 枚一键表情回应 + 4×2 原生网格操作，支持跨段落「选词」自由拖选与快捷回复建议），支持单条删除与行内原生 `Checkbox` 多选批量删除；
  - **输入框全屏编辑与长文本转附件**：支持多行文本全屏展开编辑与超长文本一键转文档附件发送；
  - 工具调用轨迹卡片、敏感命令审批卡、凭据授权请求卡、原生按钮/`Chip` 交互表单、**自动化建议一键采纳卡**、**编码工作台链接卡**、气泡底角叠放 **表情回应徽章（Reactions）** 与 **AI 设置目录深链直达**（`rokbot-local://settings/<id>` 一键拉起 14+ 项客户端配置面板）；
  - **任务进度「运行 · 计划」与实况窗联动**：对话顶栏悬浮原生 `ProgressType.Capsule` 进度胶囊，系统**灵动实况窗**跟随真实计划步数推进；点击展开「待办 / 记录」双段任务中心（完成项保留勾选直至收尾自动收起、留存任务运行历史、支持跳转下次定时任务）；
  - **人设自适应主动关怀（Proactive Interactions）**：支持按全局与单 Bot 配置主动问候频率档位、每日上限、原生双 `TimePicker` 免打扰时段、频率退避策略与执行历史。
- **输入建议 v2 与习惯学习**：
  - 输入框聚焦即刻渐显上下文建议条（按 Bot 严格隔离不串台）；
  - 支持多端同步的 **常用语（Custom Phrases）** 增删改排序、本地输入习惯评分学习与草稿离线补全，支持单独开关 AI 建议。
- **桌面级多 Bot 群聊**：
  - 单页「`To:`」选人建群流程，一个群最多拉入 **6 个 Bot** 协同讨论；
  - 支持选人时 **当场内联新建 Bot** 并自动入群、72 字符智能群名生成，建群异常时自动原子回滚清理临时状态。
- **高清媒体与端云融合全文检索**：
  - 二级内存图片缓存、`@kit.PreviewKit` 多图连滑画廊预览、安全控件 `SaveButton` 免相册权限一键单张/批量存图、气泡内嵌原生 `Video` 播放；
  - 基于 `@kit.NaturalLanguageKit` 中文分词 + **SQLite FTS5** 构建离线全文索引，并融合 **服务端全历史检索**，跨会话历史秒级定位。

### 4. 离线画布舞台、插件工作台、Bot 自管理、云电脑（VNC）与用量报表

| 模块 | 核心能力说明 |
| :--- | :--- |
| **画布舞台（Canvas Stage）** | Bot 生成的可交互网页、数据可视化图表与小工具在应用内离线沙盒直接运行（拦截全部外网请求、零 JS 桥接）；支持带实时加载态的公开访问开关按键、重新生成链接与 **自定义短链地址（Custom Slug）** |
| **插件市场与编码工作台（实验性）** | 查看配对桌面宿主机已安装插件并启停/卸载，浏览开放 **插件市场** 与管理自定义 **第三方 HTTPS 插件源**；内置基于一次性 `ui-ticket` 票据与同源保护的页内浮动/分栏 **编码工作台（Orca Workbench）** |
| **Bot 的电脑（Live VNC & 多 Box 路由）** | 应用内实时查看并触控接管 Bot 所在的 Linux 容器桌面（noVNC），配备鸿蒙原生修饰键快捷栏；支持 **单 Bot 执行容器（Execution Box）独立绑定切换**（跟随默认 / 本地或远程 Box / Instabox / 无电脑模式）、**Instabox 冷却倒计时状态提示** 与内嵌双向网速自检 |
| **Bot 资料库、已发布应用与技能中心** | 查看与管理 Bot 长期记忆、参考资料文档（内置 `.docx` / `.xlsx` / `.pptx` 离线沙箱排版预览，并支持调用系统原生预览器打开 PDF/代码）、**已发布应用与待确认发布提案**、MCP 工具与连接器权限（`Connectors`），以及 **技能在线新建/编辑与修订历史一键回滚（`Skills Revisions`）** |
| **定时例程（Automations）** | 可视化管理 Bot 的定时/周期自动化任务、触发计划与历史执行日志（自动遵循多租户细粒度功能权限） |
| **凭据保险箱与审批审计（Vault & Audit）** | 集中管理提供给 Bot 工具调用的受控密钥（只写不回显明文）、全局自动审批规则与 **自动审批决策审计日志（Audit Log）** 双栏视图 |
| **自绘用量统计仪表盘** | 基于 ArkUI `Canvas` 原生绘制 Token 与请求趋势图、模型/Bot 占比分布、**管理员「我的用量 / 全部用户」切换与按用户分布**、**平均/P50 首字延迟（TTFT）与纯解码输出速率（`tok/s`）** 及逐条调用耗时明细 |
| **多租户权限、分组同步与关于页** | 实时执行成员 `createBots` / `maxBots` / 语音 / 云电脑 / 定时例程细粒度权限配额，多端同步侧边栏分组折叠态（`sidebarSections`），并提供独立「关于 RokBot」与非商业许可声明页 |
| **一键数据迁移向导** | 内置 `MigrateWizardSheet`，支持预览并幂等导入旧版客户端的记忆、技能、例程与配置 |

### 5. 实时语音通话、四通道推送与硬件级隐私保护

- **24kHz 实时双向语音通话 2.0 与听书播控**：硬件级回声消除（AEC）实时语音对话浮层（550ms 灵敏停顿检测 + 960ms 抗抖动预缓冲，支持灵动实况窗驻留）；支持 **单 Bot 专属音色选择、`0.5x–2.0x` 精细语速调节与在线样音试听**，通话结束后生成 **通话回执卡片并支持逐轮对话语音重放**；单条长回复支持调用 `@kit.SpeechKit` `TextReader` 呼出系统级悬浮听书面板朗读。
- **全渠道消息推送**：原生集成 **Huawei Push Kit** 离线系统推送，同时内置 **Bark**、**ntfy** 与 **自定义 Webhook** 推送配置，无华为推送证书的个人自签包也能稳定收通知。
- **硬件加密与生物识别应用锁**：
  - 配对凭据与会话密钥存储于 `@kit.AssetStoreKit` + `@kit.UniversalKeystoreKit`（HUKS）硬件安全区域；
  - 支持开启 `@kit.UserAuthenticationKit` **3D 人脸 / 指纹生物识别应用锁**，主应用、系统分享扩展与小艺意图后台入口共享锁态，退后台自动重锁。

---

## 鸿蒙原生全场景特性

针对 HarmonyOS NEXT 一多开发范式与全系硬件形态进行了深度原生适配：

### 多设备自适应布局（1 / 2 / 3 栏动态工作台）

| 设备形态 | 代表机型 | 工作台布局表现 |
| :--- | :--- | :--- |
| **直板手机 / 外屏** | Mate 70 / Pura 80 系列 | **单栏沉浸式导航栈**：手势侧滑返回，底部面板自适应避让软键盘与系统导航条 |
| **双折叠 / 阔折叠内屏** | Mate X6 / Pura X | **双栏分屏工作台**：左侧常驻分组会话列表（进行中 / 已读），右侧实时对话主舞台 |
| **三折叠 / 平板 / 鸿蒙电脑** | Mate XT / MatePad Pro / MateBook Fold | **三栏生产力全开**：会话栏 + 对话主舞台 + 画布/资料库/云电脑并排副舞台同屏联动，支持键鼠快捷键 |

### 深度集成的鸿蒙系统级 Kit

1. **灵动实况窗与状态栏胶囊（`@kit.LiveViewKit`）**：语音通话时长、Bot 后台长任务执行进度实时上岛展示，点击胶囊一键回到对应会话。
2. **超级中转站与全局统一拖拽（`@kit.ArkData` UDMF）**：直接从系统图库、文件管理器或鸿蒙超级中转站拖入多张图片/文档发送；长按对话代码块或生成图即可拖入中转站跨应用流转。
3. **碰一碰与隔空近场分享（`@kit.ShareKit` `harmonyShare`）**：两台鸿蒙设备碰一碰或隔空抓放即可快速分享会话摘要、画布链接与导出文件。
4. **跨设备互通相机与智能文档扫描（`@kit.ServiceCollaborationKit` + `@kit.VisionKit`）**：平板/电脑端可直接调用附近鸿蒙手机的相机拍照、扫描图库原图直传，或使用 `DocumentScanner` 自动寻边矫形扫描纸质文档发给 Bot。
5. **万能桌面服务卡片（`@kit.FormKit`）**：提供 **2×2** 与 **2×4** 桌面卡片，通过跨进程 `FormSnapshotBridge` 展示最近活跃 Bot 状态并一键直达对话或发起提问。
6. **系统全局分享接入（`ShareExtensionAbility`）**：在任意浏览器、相册或文档应用中点击「分享 → RokBot」，即可把链接、文本或最多 6 个文件直接投递给指定 Bot。
7. **小艺智慧意图（`@kit.IntentsKit`）**：接入鸿蒙系统意图框架，支持快捷唤起与后台轻量化隧道通信。
8. **弱网感知与跨线程零拷贝（`@kit.NetworkBoostKit` + `ArkTSUtils.ASON`）**：实时监听 Wi-Fi/蜂窝切换（`netHandover`）与网络质量预警自动重连 SSE 流，大消息列表通过 `TaskPool` + `ASON` 跨线程解析不掉帧。

---

## 完整部署指南（服务端 + 客户端）

完整运行需要两步：**先在你的服务器上启动 RokBot Host 服务端**，**再将本鸿蒙客户端安装到手机/平板并配对连接**。

### 第一部分：部署配套服务端（RokBot Host）

准备一台装有 Docker 的 Linux（推荐 `amd64`；`arm64` 说明见下）或 macOS 主机（要求 **Docker Engine 26.0+**、**Docker Compose v2.26+**、**Python 3.9+**）：

#### 方式 A：源码模式一键部署（推荐，无需预构建镜像仓库）

```bash
# 1. 克隆 RokBot 主仓库
git clone https://github.com/hongfaqiu/rokbot.git rokbot-src
cd rokbot-src/host

# 2. 检查环境依赖、架构与容器网络
python3 deploy.py doctor

# 3. 初始化配置（写入 ~/rokbot/.env）
# 场景 1：仅本机反向代理或使用内置 Tailcat 组网（默认只监听 127.0.0.1:18080，最安全）
python3 deploy.py init

# 场景 2：鸿蒙手机与服务器在同一局域网 Wi-Fi 直连（将 192.168.1.100 换成服务器局域网 IP）
# python3 deploy.py init --listen 0.0.0.0:18080 --public-url http://192.168.1.100:18080

# 4. 构建并启动 Host 与 Bot 执行桌面（box）两个容器
python3 deploy.py up

# 5. 获取首次初始化密钥
python3 deploy.py setup-key
```

#### 方式 B：使用 `rokbot` 命令行向导部署（需 Node.js 20+）

```bash
npx rokbot doctor
npx rokbot init --mode source
npx rokbot up
npx rokbot admin
```

> [!NOTE]
> - **ARM64 服务器 / Apple Silicon 说明**：`host` 容器原生支持 `arm64`，但 Bot 的执行桌面容器 `box` 为 `amd64`。同机运行需先开启 QEMU/binfmt（Linux 执行 `sudo apt install -y qemu-user-static binfmt-support && sudo update-binfmts --enable qemu-x86_64`；macOS 启用 Rosetta）使 `deploy.py doctor` 显示 `emulated-amd64`；生产环境更推荐在 ARM 机加 `--host-only` 只跑 Host，将执行桌面部署在另一台 `amd64` 机器上（详见主仓库 `host/README.md`）。
> - **公网安全提醒**：Docker 映射端口会绕过 `ufw` 等主机防火墙，**切勿将未加认证或纯 HTTP 的管理端直接暴露在公网 IP**。外网远程连接请使用内置 **Tailcat 加密组网** 或套在 **HTTPS 反向代理（Nginx / Caddy / Cloudflare Tunnel）** 之后。

#### 完成服务端初始化

1. 浏览器访问 `http://<服务器地址>:18080/admin`，粘贴 `setup-key` 输出的一次性密钥，设置 **管理员密码（12–128 位）**。
2. 若使用配对码绑定手机：进入管理页 **「设备与通知」**，点击生成 **6 位一次性配对码**（安装下方补丁包后同时支持生成扫码配对二维码）。

#### 安装鸿蒙 NEXT 宿主机服务端补丁包（[`host-patch/`](host-patch/README.md) `v2.0.1`，强烈推荐）

官方原版上游 `hongfaqiu/rokbot` 尚未内置鸿蒙专属扩展路由。本仓库在 [`host-patch/`](host-patch/README.md) 提供了**极简 7 覆盖层、零第三方依赖、幂等可逆、带 `node --check` 语法自检与失败自动回滚**的宿主机补丁包（全面兼容上游 `ab488ba` 与 `f998b54+`），安装后开启以下全部 **8 项能力**，且**对 Web、macOS、Windows、Linux、iOS、Android 客户端及后续 `python3 deploy.py update` 零副作用**：

- `harmonyos` 原生设备身份识别、安装去重与 `/admin` 扫码配对二维码（`?qr=1`）；
- 远程电脑（`RemoteBox` / 多节点 `RoutedSandBox`）`/workspace` 工作区文件流式分段直读与 HTML 预览回退；
- `harmonyos` 内联 VNC 远程桌面 `Origin: null` 握手白名单；
- 后台子 Agent 与后台恢复任务状态合并（完整保留原版 `vncUrl` 窗口信息）；
- **运行 · 计划进度账本（`run-ledger`）**：按运行周期追踪计划/跟踪任务并留存运行历史（`GET /local/tasks/:agentId?history=1`），供顶栏胶囊、任务中心与系统实况窗联动；
- 凭据保险箱 `/local/vault`、全局自动审批规则 `/local/auto-approve-rules`、审批审计日志 `/local/auto-approve-audit` 以及单 Bot 执行容器目录与绑定路由 `/local/boxes`、`/local/bots/:botId/box`（含多租户管理员权限隔离）；
- **Huawei Push Kit**（AGC 服务账号 PS256 JWT + Push REST v3）离线系统推送、前台 SSE 流抑制与 20 秒窗口防重；
- `/local/updates/harmony.json` 鸿蒙 `.hap` / `.app` ECDSA P-256 签名更新源与断点续传分发。

> [!WARNING]
> **如果不安装 `host-patch`（直接连接未修改的官方原版 RokBot Host）会缺失哪些功能？**
> 基础核心能力（6 位码/密码配对登录、流式对话、多协议模型路由配置、输入建议 v2、多 Bot 群聊、Canvas 画布、资料库/记忆/技能/定时例程、实时语音通话与听书、用量统计、数据迁移，以及 Bark / ntfy / Webhook 推送）**在原版 Host 上仍可正常使用**，但以下 **7 项鸿蒙专属或增强能力将缺失/降级**：
>
> | 受影响模块 | 未打补丁（原版 Host）的具体表现 | 安装 `host-patch` 后 |
> | :--- | :--- | :--- |
> | **密码保险箱、审批审计与单 Bot 容器切换** | 原版无 `/local/vault`、`/local/auto-approve-rules`、`/local/auto-approve-audit` 及 `/local/boxes` 设备路由，保险箱与审计日志页报 `404`，客户端内无法切换单 Bot 执行容器绑定 | 完整可用（支持目录读取与多租户管理员写权限隔离） |
> | **Huawei Push Kit 系统推送** | 原版不识别 `huaweiToken` 与华为 AGC 凭据，注册报 `400` 并自动降级关闭（只能改用 Bark / ntfy / Webhook），且无鸿蒙前台 SSE 在线防重抑制 | 原生系统级离线推送 + 前台在线抑制 + 20 秒窗口防重 |
> | **应用内 `.hap` 自托管更新** | 原版后台无法上传 `.hap` / `.app`，无 `/local/updates/harmony.json` 接口，客户端检查更新返回 `404` | 完整支持签名清单校验与断点续传下载 |
> | **「Bot 的电脑」内嵌 VNC** | 原版 VNC `Origin: null` 白名单仅含 `ios` / `android`，鸿蒙 ArkWeb 内嵌桌面直连在严格来源校验下会被拒绝（`403 桌面请求来源不匹配`） | 原生放行 `harmonyos` 内联桌面握手 |
> | **远程 Box `/workspace` 文件预览** | Bot 发送沙箱 `/workspace` 下未拷入托管目录的 `sourcePath` 文件或本地 HTML 报告时，原版无 `readWorkspaceRange` 回退，打开报 `404` | 自动分段直读沙箱工作区文件并渲染预览 |
> | **扫码配对二维码与设备识别** | 原版 `/admin` 生成配对码不返回 `pairUri` 二维码（需手填地址和配对码）；不识别 `harmonyos` 平台，回退配对后在后台设备列表中显示为普通桌面端 | `/admin` 直接展示配对二维码，设备精准识别为 `harmonyos` |
> | **后台恢复任务运行角标** | 原版 `getSubagents` / `listAgents` 不合并 `rokbotBackgroundRecovery` 后台恢复任务，会话栏缺少对应运行态提示 | 完整合并子 Agent 窗口与后台 Shell 恢复状态 |

**模式 1：在线容器一键热打补丁（最推荐，约 5 秒生效，`box` 容器不中断，宿主机无需装 Node.js）**

```bash
# 在本地生成补丁压缩包并上传到 RokBot Host 宿主机
bash host-patch/pack.sh
scp host-patch/rokbot-harmony-host-patch.tar.gz root@<你的服务器>:/tmp/

# 登录宿主机解压并一键安装（自动识别 rokbot-host 容器与 .env，自动备份原版镜像）
ssh root@<你的服务器>
cd /tmp && tar -xzf rokbot-harmony-host-patch.tar.gz && cd rokbot-harmony-host-patch
sudo bash install.sh

# 查看补丁状态 / 一键无损卸载切回原版镜像
sudo bash install.sh --status
# sudo bash install.sh --uninstall
```

**模式 2：给宿主机源码目录打补丁（配合 `deploy.py up / update` 编译镜像）**

```bash
# 对原版上游源码目录打补丁（原文件自动备份至 host/.harmony-patch-backup/）
bash /tmp/rokbot-harmony-host-patch/install.sh --source /path/to/rokbot-src
cd /path/to/rokbot-src/host && python3 deploy.py up

# 下次 git pull 拉取上游更新前，可一键还原洁净源码树（git diff 归零）
# bash /tmp/rokbot-harmony-host-patch/install.sh --uninstall --source /path/to/rokbot-src
```

> 更多参数（如自定义容器名 `--container`、自定义配置目录 `--home`）详见 [`host-patch/README.md`](host-patch/README.md)。

---

### 第二部分：部署鸿蒙 NEXT 客户端（3 种方式）

> **为什么不能直接侧载未签名的 `.hap`？**
> HarmonyOS NEXT 零售真机强制要求所有安装的 `.hap` 带有合法签名及包含该设备 UDID 的调试 Profile（或应用市场正式发行签名）。个人自用最推荐**方式 1（DevEco Studio 自动签名）**，3 分钟即可装入真机。

#### 方式 1：DevEco Studio 自动签名一键安装真机（个人自用最推荐）

1. **环境准备**：安装配套 **HarmonyOS SDK `26.0.0` / `26.0.1`** 的 **DevEco Studio**。
2. **克隆本仓库并打开**：
   ```bash
   git clone https://github.com/qq124414/RokBot-for-HarmonyOS-NEXT.git
   ```
   使用 DevEco Studio 打开仓库根目录，等待 OHPM 自动同步依赖。
3. **开启自动签名**：
   - 手机开启「开发者选项 → USB 调试 / 无线调试」并连接电脑；
   - 打开菜单 **File → Project Structure → Project → Signing Configs**；
   - 勾选 **Automatically generate signature**，登录你的个人华为账号，DevEco Studio 会自动申请调试证书、注册当前真机 UDID 并写入本地签名配置（`.gitignore` 已拦截证书，不会被误提交）。
   - *注：若签名提示包名冲突，将 `AppScope/app.json5` 中的 `"bundleName": "dev.rokbot.local"` 改为任意自定义包名（如 `"dev.rokbot.myphone"`）即可。*
4. **一键运行**：点击顶部工具栏绿色三角形 **Run (`entry`)**，应用将直接编译安装并启动在你的鸿蒙手机/平板上。

#### 方式 2：命令行编译 + `hdc` 安装（适合脚本化构建与进阶开发者）

**1)（可选）编译 `libRokTailcat.so` 原生加密隧道库**

C++ NAPI 桥接层（[napi_init.cpp](entry/src/main/cpp/napi_init.cpp)）对 `libRokTailcat.so` 采用运行时 `dlopen` 懒加载。**不放置该 `.so` 也可完整编译并正常使用局域网 HTTP 与公网 HTTPS 直连**；仅在需要使用 `tailcat://` 异地组网协议时，利用主仓库脚本交叉编译（需 Go + Python 3）：

```bash
python3 /path/to/rokbot-src/host/network/build-tailcat.py --target ohos-arm64 --output ./dist/network
mkdir -p ./entry/libs/arm64-v8a
cp ./dist/network/libRokTailcat.so ./entry/libs/arm64-v8a/libRokTailcat.so
```

**2) 安装 OHPM 依赖并编译 `.hap`**

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
export PATH="/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin:/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin:/Applications/DevEco-Studio.app/Contents/tools/node/bin:$PATH"

# 拉取 OHPM 依赖
ohpm install --all

# 编译 Release 包（自动启用 ArkGuard 混淆；未配置本地签名时输出 unsigned.hap，已配置时同时输出 signed.hap）
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon
```

产物路径：
- 未签名包：`entry/build/default/outputs/default/entry-default-unsigned.hap`
- 已签名包（配置签名后）：`entry/build/default/outputs/default/entry-default-signed.hap`

**3) 通过 `hdc` 推送安装已签名包到真机**

```bash
/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc install -r \
  entry/build/default/outputs/default/entry-default-signed.hap
```

#### 方式 3：GitHub Actions 自动云端打包与自托管更新分发

- Fork 本仓库后，在仓库 **Settings → Secrets and variables → Actions** 中填入你自己的华为签名证书 Secrets（见下方 [CI 自动打包章节](#自动化测试与-github-actions-自动打包)），每次推送代码或打 `v*` 标签，GitHub Actions 都会自动构建并签名产出属于你设备白名单的 `*-signed.hap` 与 `.sha256`。
- 已配对的客户端还支持在 **「设置 → 检查更新」** 中对接 Host 的 `rokbot-harmony-update/v1` 更新清单，应用内流式下载新版本、校验 SHA-256 摘要后一键调起系统分享/安装，或跳转华为应用市场 / 内部测试链接。

---

## 首次配对与模型配置

客户端安装到鸿蒙设备后，按以下 3 步即可开始对话：

### 1. 配对连接到你的 Host

打开应用进入配对页，任选一种方式接入：

- **同局域网自动发现（最快）**：保持手机与 Host 在同一局域网，点击配对页顶部自动发现列表中的 Host 卡片即可自动填入地址。*（若局域网使用 `http://` 明文地址，请打开下方的「允许非加密 HTTP 连接」开关）*。
- **扫码一键配对**：点击右上角扫码按钮，使用原生智感扫码（`@kit.ScanKit`）扫描管理后台生成的配对二维码或邀请链接。
- **手动输入地址**：支持填入 `https://bot.example.com`（公网反代）、`http://192.168.x.x:18080`（内网）或 `tailcat://...`（加密隧道），随后选择 **「6 位配对码」** 或 **「账号密码登录」** 完成绑定。

### 2. 在应用内配置对话模型

配对成功后，打开 **「设置 → 对话模型（Model Config）」**（或事先在 Host 网页管理端 `/admin?view=model` 配置）：

1. **添加服务商（Provider）**：选择接口协议（`openai` / `openai-responses` / `anthropic`），填入 `Base URL` 与 `API Key`。
2. **创建模型档案并测试**：点击拉取远端模型目录，选择目标模型，点击「测试连接」验证流式响应正常。
3. **设置默认与场景路由**：将该档案设为默认对话模型；按需为输入建议、上下文压缩、记忆提取等 **6 个独立场景** 指定轻量高性价比模型（如 Flash 级模型），并配置备用模型链。

### 3. 开启鸿蒙全场景增强体验（可选）

- **添加桌面万能卡片**：在鸿蒙桌面双指捏合或长按 RokBot 应用图标 → **服务卡片**，添加 `2×2` 或 `2×4` 卡片到桌面。
- **配置消息推送**：进入 **「设置 → 通知与推送」**，按需启用 Huawei Push Kit（需你的签名包匹配自己的华为 AGC `client_id`）或直接填入自建 **Bark / ntfy / Webhook** 地址。
- **开启生物识别锁**：进入 **「设置 → 隐私与安全」**，开启指纹/面容应用锁，切后台后再次打开或调用系统分享时自动要求生物认证。

---

## 工程架构与目录结构

工程严格遵循鸿蒙官方推荐的 **三层架构（Three-Layer Architecture）** 与 **Stage 多进程安全隔离规范**，所有架构约束均由 `tests/frontend-parity.test.mjs` 静态门禁强制校验：

```mermaid
flowchart LR
  subgraph Entry["entry 模块（UI 与系统扩展层）"]
    Shell["WorkspaceShell (1/2/3 栏自适应 + route_map.json 23 页动态路由)"]
    Components["components/* (纯 UI 组件，DIP 桥接零 Store 耦合)"]
    Store["state/* (领域化 AppStore / 实况窗 / 卡片桥接)"]
    Ext["FormExtension / ShareExtension / InsightIntents"]
    Napi["librokbot_native.so (C++17 NAPI 桥接 & VNC 回环代理)"]
  end

  subgraph Core["commons/core 模块（@rokbot/core 独立 HAR）"]
    Api["api/* (会话协议 / 模型路由 / 附件分块流 / 工作区契约)"]
    Net["network/* (HostHttp / SseStreamClient / mDNS / NetworkBoost)"]
    Storage["store/* (SQLite FTS5 全文检索 / HUKS & AssetStore 硬件加密)"]
    Media["media/* (24kHz AEC 语音通话 / TextReader / 流式校验更新)"]
  end

  Tailcat["libRokTailcat.so (可选 Go 加密隧道，dlopen 懒加载)"]
  Host["自托管 RokBot Host 服务端 (Docker: host + box)"]

  Shell --> Components
  Shell --> Store
  Ext --> Store
  Store --> Core
  Core --> Napi
  Napi -. "运行时可选加载" .-> Tailcat
  Net <-->|"HTTPS / SSE / mDNS / tailcat://" | Host
```

### 目录说明

```text
.
├── AppScope/                # 全局应用元数据（app.json5 包名/版本号、全局图标与多语言应用名）
├── commons/core/            # @rokbot/core 公共静态共享包 HAR（零 UI 装饰器、零 entry 反向引用）
│   └── src/main/ets/
│       ├── api/             # 会话增量协议、模型路由协议、输入建议 API、分块附件传输
│       ├── concurrent/      # TaskPool + ASON 跨线程零拷贝解析任务池
│       ├── media/           # 实时语音通话、系统听书播控、推送桥接、SHA-256 流式更新校验
│       ├── network/         # HTTP/SSE 客户端、6 位码配对、mDNS 发现、Tailcat 隧道、弱网监测
│       ├── store/           # SQLite FTS5 存储、HUKS/AssetStore 安全存储、跨进程桌面卡片快照桥
│       ├── syntax/          # 语法高亮规则底座
│       └── types/           # 9 大职责隔离后端子契约与强类型模型定义
├── entry/                   # 主应用 HAP 模块
│   └── src/main/
│       ├── cpp/             # C++17 NAPI 桥接层（CMakeLists.txt、napi_init.cpp 与 d.ts 类型包）
│       ├── ets/
│       │   ├── components/  # 通用声明式组件与自研 Markdown 渲染树（纯 DIP 解耦）
│       │   ├── entryability/# 主 UIAbility 生命周期、深色跟随、窗口断点与 App Linking 路由分发
│       │   ├── extensions/  # 桌面服务卡片（Form）、系统分享接收页（Share）、小艺意图（Intents）
│       │   ├── features/    # 23 个按需加载业务特性页（聊天、任务、关怀、画布、VNC 电脑、群聊、模型、用量等）
│       │   ├── state/       # 响应式状态中心与领域化 Helper
│       │   └── theme/       # 系统资源色板映射（RokColor）、双语本地化（RBL）与 HDS 视觉动效
│       └── resources/       # base / dark 深浅色盘、zh_CN / en_US 双语文案、route_map.json 路由表
├── hvigor/                  # Hvigor 构建工具链配置
├── host-patch/              # 原版 RokBot Host 宿主机无损增强补丁包（在线容器/源码双模式一键安装与回滚）
├── tests/                   # 零真机依赖的 Node.js 核心协议单测与架构静态门禁（210 项断言）
├── .github/workflows/       # GitHub Actions 快速测试门禁（ci.yml）与 HAP 自动打包发布流（build-hap.yml）
├── code-linter.json5        # 鸿蒙官方 ArkTS 性能与类型静态检查规则
├── LICENSE                  # RokBot Noncommercial License 1.0
└── NOTICE                   # 上游衍生关系与第三方开源组件声明
```

---

## 当前尚未补完与待完善的功能

为了方便评估与后续共建，以下列出本鸿蒙 NEXT 项目**目前尚未补完、存在前置依赖或受系统限制**的功能项：

1. **`libRokTailcat.so` 原生加密隧道库未预置，且官方上游尚未合入 OHOS 编译目标**：
   - 本仓库遵守纯源码门禁不包含 `.so` 二进制产物，直接克隆编译出的 `.hap` 默认不含 `libRokTailcat.so`：此时 **`tailcat://` 异地组网隧道与本地 Go VNC 回环代理（`RBProxyStart`）不可用**，需使用局域网 HTTP 或公网 HTTPS 反向代理直连（VNC 直连需配合 `host-patch`）。
   - 同时，官方原版 `hongfaqiu/rokbot` 的 `host/network/build-tailcat.py` 尚未合入 `--target ohos-arm64`（`ohos.go` / `ohos_proxy.go`），独立 OHOS Tailcat 源码补丁与 Release 预编译库仍在整理补齐中。
2. **部分桌面端专属管理特性仍需配合网页后台**：
   - **会话列表自定义文件夹创建与拖拽排序**：客户端已支持多端同步分组折叠态（`sidebarSections`），但新建任意自定义命名文件夹与拖拽编排仍需在桌面/网页端操作；
   - **Bot 头像 AI 文生图生成**：当前支持从系统相册选图与切换内置几何矢量头像风格，尚未接入调用 Host 图像模型在线生成头像的 UI 入口；
   - **多租户成员增删管理面板**：客户端已完整适配多账号硬件保险库秒切、细粒度成员权限配额（`createBots` / `maxBots` / `allowModelSwitch` 等）与个人密码修改，但增删多租户成员与分配角色仍需在 Host `/admin` 网页端操作；
   - **实时会议记录助手（Meetings / Local Pitman）**：暂未移植。
3. **本机设备操控与宿主应用工具桥接（受鸿蒙沙盒限制暂不支持）**：
   - 不支持桌面端特有的本机终端命令执行（`/local-exec`）、本机屏幕键鼠接管（Computer Use）、本机浏览器自动登录 Cookie 同步及本机 Obsidian 仓库 / 系统邮件短信工具直连；Bot 的所有代码与桌面操作均运行在服务端 `box` 容器内。
4. **应用内自托管更新需手动确认安装（无静默升级）**：
   - 受零售版 HarmonyOS NEXT 签名与包管理权限限制，「检查更新」下载 `.hap` 并校验 SHA-256 后，仅能通过系统分享面板（`systemShare`）交由用户调起安装器处理，不支持应用内一键静默覆盖重启；且更新包的签名证书与 `.p7b` 设备 UDID 白名单必须与当前已装包一致。
5. **公开应用市场分发与开箱即用华为推送/App Linking 待完善**：
   - 工程内默认 `bundleName` 与 `client_id` 仅面向开发调试；个人修改包名自签安装后，若不在自己的华为 AppGallery Connect 后台重新创建应用并替换 `entry/src/main/module.json5` 中的 `client_id` 与域名校验配置，**Huawei Push Kit** 与 **`https://app.rokbot.dev` App Linking** 将无法直接生效（需改用 Bark / ntfy / Webhook 推送与 `rokbot-local://` Scheme 唤醒）。

---

## 自动化测试与 GitHub Actions 自动打包

### 本地单测

使用 **Node.js >= 22.13**（利用内置 `node:test`、`node:sqlite` 与 TypeScript 类型剥离运行器，无需模拟器即可在 2 秒内跑完 210 项协议与架构门禁）：

```bash
node --test "tests/*.test.mjs"
```

### GitHub Actions 自动打包 `.hap`（[build-hap.yml](.github/workflows/build-hap.yml)）

仓库内置两条 GitHub Actions 工作流：

1. **快速门禁（[ci.yml](.github/workflows/ci.yml)）**：每次 Push / PR 自动拦截误提交的证书、私钥或二进制产物，并在 Ubuntu 环境运行全部 210 项单测。
2. **HAP 自动构建、签名与 Release 发布（[build-hap.yml](.github/workflows/build-hap.yml)）**：
   - **默认零配置开箱即用**：每次推送 `main`、发起 PR 或手动点击 **Run workflow** 时，自动安装缓存 HarmonyOS NEXT Command Line Tools、拉取 OHPM 依赖、执行 `hvigorw assembleHap` 编译 Release 混淆包，并上传 `*-unsigned.hap` 及 `.sha256` 到 **Actions Artifacts**。
   - **打标签自动发版**：推送 `v*` 标签（如 `git tag v1.31.0 && git push origin v1.31.0`）时，自动创建或更新 **GitHub Release**，并上传 `.hap`、`rokbot-harmony-host-patch.tar.gz` 与 `.sha256`。
   - **可选：配置 Secrets 开启自动签名**（在仓库 **Settings → Secrets and variables → Actions** 中添加后额外产出经 `verify-app` 校验的 `*-signed.hap`）：

     | 类型 | 名称 | 说明 |
     | :--- | :--- | :--- |
     | Secret | `OHOS_SIGN_P12_BASE64` | `.p12` 密钥库 Base64（`base64 -i keystore.p12 \| tr -d '\n'`） |
     | Secret | `OHOS_SIGN_CERT_BASE64` | `.cer` 签名证书 Base64（`base64 -i app.cer \| tr -d '\n'`） |
     | Secret | `OHOS_SIGN_PROFILE_BASE64` | `.p7b` Provision Profile Base64（`base64 -i profile.p7b \| tr -d '\n'`） |
     | Secret | `OHOS_SIGN_STORE_PASSPHRASE` | 密钥库密码 |
     | Secret | `OHOS_SIGN_KEY_ALIAS` | 密钥别名（Key Alias） |
     | Secret | `OHOS_SIGN_KEY_PASSPHRASE` | 私钥密码 |
     | Variable | `TAILCAT_SO_URL` | *（可选）* 预编译 `libRokTailcat.so` 的下载直链 |
     | Variable | `TAILCAT_SO_SHA256` | *（可选）* `libRokTailcat.so` 的 SHA-256 摘要，下载后强制校验 |

---

## 常见问题与排障

<details>
<summary><strong>1. 手机与服务器在同一个 Wi-Fi，为什么扫描不到或连接不上 Host？</strong></summary>

- `python3 deploy.py init` 在不带参数时默认只监听服务器回环地址 `127.0.0.1:18080`，局域网其他设备无法访问。请确认 `~/rokbot/.env` 中的监听地址已设为服务器局域网 IP（或 `0.0.0.0:18080`）并放行云服务器安全组/主机防火墙对应端口。
- 若使用纯 `http://192.168.x.x:18080` 局域网地址连接，请在客户端配对页勾选 **「允许非加密 HTTP 连接」**。
</details>

<details>
<summary><strong>2. 为什么下载 GitHub Actions / Releases 里的 <code>unsigned.hap</code> 发到手机上提示无法安装？</strong></summary>

- HarmonyOS NEXT 零售真机不允许直接安装无签名包，个人调试签名包也仅对写入 `.p7b` Profile 白名单的 UDID 设备生效。请用 **DevEco Studio** 打开本仓库勾选 **Automatically generate signature** 直接安装，或在 Fork 仓库中配置你自己的签名 Secrets 生成专属 `signed.hap`。
</details>

<details>
<summary><strong>3. 打开「Bot 的电脑」画面一直显示空白桌面怎么办？</strong></summary>

- 检查服务端 `~/rokbot/.env` 或 `compose.yaml` 中的 `ROKBOT_VNC_URL`：必须指向动态会话端口 `http://box:6081`（不能是固定空桌面的 `http://box:6080`）。修改后在服务端执行 `python3 deploy.py update` 重建 Host 容器即可恢复。
</details>

<details>
<summary><strong>4. 自定义包名重签名后，Huawei Push Kit 报错或收不到离线推送怎么办？</strong></summary>

- `entry/src/main/module.json5` 中的默认 `client_id` 与 `app.rokbot.dev` 绑定在原工程包名下。个人重签名自用时，可直接进入应用 **「设置 → 通知与推送」** 改用零证书门槛的 **Bark / ntfy / Webhook** 推送；如需使用华为系统级推送，请在华为 AppGallery Connect 后台为你的包名创建应用并替换 `module.json5` 中的 `client_id`。
</details>

<details>
<summary><strong>5. 连接未修改的官方原版 Host 时，保险箱（Vault）/ 应用内更新报 404、无配对二维码、Box 工作区文件无法预览或华为推送报 400 怎么办？</strong></summary>

- 官方原版上游 `hongfaqiu/rokbot` 默认未包含鸿蒙端专属路由与 `harmonyos` 平台白名单。请在 Host 宿主机执行本仓库 [`host-patch/install.sh`](host-patch/README.md)（`sudo bash install.sh`），约 5 秒即可在线为 `rokbot-host` 容器补齐全部鸿蒙服务端能力，不影响任何其他平台客户端，且随时可通过 `sudo bash install.sh --uninstall` 无损回退。
</details>

---

## 贡献与安全

- 架构红线、代码规范与提交流程见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 安全漏洞请通过仓库 **Security → Report a vulnerability** 私密报告，切勿在公开 Issue 披露，详见 [SECURITY.md](SECURITY.md)。

## 致谢与社区

- **原项目致谢**：本项目基于并配套自托管 AI 助手主仓库 **[hongfaqiu/rokbot](https://github.com/hongfaqiu/rokbot)** 的服务端协议与多端生态构建，同时向其上游开源基础 **[ProkBot](https://gitee.com/ahaduoduoduo/ProkBot)**、**[ferretgeek/prokbot-plus](https://github.com/ferretgeek/prokbot-plus)** 以及 `rakazo` 在自托管部署方向的工作致以诚挚感谢。
- **社区链接认可**：本项目感谢并已链接认可 **[LINUX DO](https://linux.do)** 社区 —— *真诚、友善、团结、专业，共建你我引以为荣之社区*。

## 许可证与免责声明

- 本仓库采用 **[RokBot Noncommercial License 1.0](LICENSE)** 发布（源自上游的部分同时遵守 [ProkBot Noncommercial License 1.0](LICENSES/ProkBot-Noncommercial-1.0.txt)）：**允许个人自用、自托管、学习研究与免费非商业分发，严禁任何直接或间接的商业用途**。
- 第三方 OHPM 开源依赖（`@cangjie-tpc/prism_hybrid`、`@cangjie-tpc/formula_hybrid`、`@ohos/hypium`、`@ohos/hamock`）及可选原生库许可声明见 [NOTICE](NOTICE)。
- RokBot 是独立的社区自托管项目，与华为（Huawei）、xAI、官方 Grok Bot 及 Cursor / Anysphere 无任何关联或官方背书；相关产品与商标归各自权利人所有。
