# RokBot HarmonyOS NEXT 宿主机服务端补丁包 (`rokbot-harmony-host-patch`)

本补丁包供**使用官方原版上游 RokBot Host** 的用户在宿主机上一键安装，用于为 **HarmonyOS NEXT 原生客户端**开启完整服务端能力，同时**零侵入、不影响** Web 网页端、macOS、Windows、Linux、iOS 与 Android 客户端。

---

## 一、补丁开启的 HarmonyOS NEXT 完整能力

1. **原生设备识别与配对二维码**
   - 支持 `platform: 'harmonyos'` / `clientKind: 'harmonyos'` 设备身份与安装去重，严格隔离桌面 `/local-exec` 权限；
   - 管理后台 `/admin` 创建配对码时自动生成扫码二维码（`POST /admin/api/pairing-keys?qr=1`）。
2. **远程电脑（Box）工作区文件分段直读与 HTML 卡片预览**
   - 新增独立覆盖层 `workspace-attachments.mjs`，直接复用上游原版 `RemoteBox` / `RoutedSandBox` 的 `openDownloadStream`（Connect `ExportFile` 64 KiB 原生流式传输）与 `downloadFile`（**不再修改 `runtime/remote-box.mjs`**）；
   - 支持 `/api/readAttachmentText` 与 `/api/readAttachmentChunk` 的 `sourcePath` 自动回退及多租户归属校验，托管附件优先走原版核心逻辑。
3. **内联 VNC 远程桌面白名单**
   - 将 `harmonyos` 加入 `NATIVE_APP_VNC_PLATFORMS`，允许鸿蒙 ArkWeb 内嵌桌面视图直连。
4. **后台子代理与后台 Shell 实时状态**
   - 合并原版 `getSubagents`（保留全部 `vncUrl` / 窗口信息）与 `rokbotBackgroundRecovery` 运行态任务，并在 `listAgents` 按需附加 `hasRunningBackgroundWork` / `runningSubagentCount`。
5. **密码保险箱、审批审计与单 Bot 执行容器路由**
   - 提供 `/local/vault`、`/local/auto-approve-rules` 与 `/local/auto-approve-audit`（多租户模式下自动限制为管理员角色访问，普通成员返回 `403`）；
   - 提供 `/local/boxes` 与 `/local/bots/:botId/box`（支持已配对设备查询执行容器目录与当前绑定，管理员可直接切换或重置单 Bot 执行容器绑定）。
6. **Huawei Push Kit 系统级离线推送与防重**
   - 管理后台支持上传华为 AGC 服务账号 JSON（PS256 JWT + Push REST v3），支持鸿蒙前台 SSE 流抑制与 20 秒窗口防重复推送。
7. **HarmonyOS `.hap` / `.app` 应用内签名更新源**
   - 管理后台支持上传发布 `.hap` / `.app` 安装包，签发 ECDSA P-256 签名的 `/local/updates/harmony.json` 清单及断点续传下载。
8. **运行 · 计划进度（2.0.0 极简模块化）**
   - 新增 `run-ledger.mjs` 独立覆盖层（封装 `selectRunTasks` / `runTodoFromTasks` / `attachRunLedger` / `wrapRunnerForRuns` / `UpdatePlan`），进度胶囊与历史记录跟随本次运行（包含处理过跟踪任务的运行），**零修改上游 LLM 提示词**（不再修改 `prompt-runtime.mjs`、`local-state-tools.mjs`、`background-recovery.mjs` 与 `tasks-proactive-api.mjs`）；
   - `/local/tasks/:agentId` 快照与 `task-progress` SSE 增加 `run` 与 `runTasks` 字段，`?history=1` 附带 `recentRuns`（最近 20 次），`/local/tasks/overview` 每项增加精简 `run`；旧字段不变，其他客户端完全无感；
   - 已结束运行保存在每个 Bot 目录的 `runs.json`（最近 50 次）。

> **v2.0.0 架构瘦身说明（兼容 `ab488ba` 与最新上游 `f998b54+`）**：
> 所有鸿蒙业务实现已收敛至 7 个独立 `overlay/` 模块（`vault.mjs`、`harmony-routes.mjs`、`harmony-push.mjs`、`harmony-updates.mjs`、`public/harmony-admin.js`、`workspace-attachments.mjs`、`run-ledger.mjs`），彻底取消对 `remote-box.mjs`、`prompt-runtime.mjs`、`local-state-tools.mjs`、`background-recovery.mjs`、`tasks-proactive-api.mjs` 与 `public/locales-en.js` 6 个上游文件的改动，其余 16 个文件仅保留极薄挂载点，大幅降低与上游同步时的冲突面。

> **如果不安装本补丁包会缺失什么？**
> 未打补丁的原版 Host 仍可完成基础配对、流式对话、模型配置、群聊、语音通话与 Bark/ntfy/Webhook 推送，但会出现：密码保险箱、审批审计日志与单 Bot 容器切换接口报 `404`、Huawei Push Kit 注册报 `400` 被禁用、应用内 `.hap` 检查更新报 `404`、「Bot 的电脑」内嵌 VNC 可能因 `Origin: null` 被拒（`403`）、远程 Box `/workspace` 未托管文件预览报 `404`、管理端无配对二维码且设备显示为普通桌面端、会话列表缺少后台恢复任务运行态提示。

---

## 二、为什么不会影响其他客户端与后续 `deploy.py` 升级？

- **对其他端零副作用**：所有新增字段（如 `pairUri`、`hasHuaweiToken`、`hasRunningBackgroundWork`）均为纯增量字段；非鸿蒙设备的配对、VNC 票据、APNs/FCM/Bark/ntfy/UnifiedPush/Webhook 推送、多租户隔离及 `SendToUser` 视频/图片附件处理保持原版路径不变。
- **兼容 `deploy.py` 严格校验**：在线容器模式直接基于原版镜像叠加轻量层并更新 `rokbot-host:local` tag，**不添加任何额外未托管挂载（bind mount）**，不改动 `rokbot-box` 容器与数据卷标签，后续仍可正常执行官方 `python3 deploy.py update`。
- **语法自检与原子回滚**：打补丁时对所有修改的 `.mjs` / `.js` 文件逐一执行 `node --check`，任一文件锚点不匹配或语法校验失败立即自动回滚，绝不写入半成品。

---

## 三、宿主机安装与回滚方法

先打包（或直接将本目录上传至宿主机）：

```bash
bash pack.sh
scp rokbot-harmony-host-patch.tar.gz root@<你的宿主机>:/tmp/
```

登录宿主机解压：

```bash
cd /tmp && tar -xzf rokbot-harmony-host-patch.tar.gz
cd rokbot-harmony-host-patch
```

### 方式 A：直接给运行中的原版容器打补丁（推荐，约 5 秒生效，无需重编底座）

适用于已经通过 `deploy.py` 或 `install-images.sh` 跑起 `rokbot-host-1` 的宿主机（宿主机无需安装 Node.js）：

```bash
# 1. 自动识别 rokbot-host 容器与 .env，备份原镜像并平滑滚动更新 host（box 容器不中断）
sudo bash install.sh

# 2. 查看补丁状态与备份镜像信息
sudo bash install.sh --status

# 3. 一键无损卸载，切回未修改的原版上游镜像
sudo bash install.sh --uninstall
```

> 说明：如使用自定义容器名或非默认 `.env` 路径，可通过 `--container <name> --home /path/to/rokbot` 指定。后续若运行了官方 `python3 deploy.py update` 升级到新镜像，升级完成后重新执行一次 `sudo bash install.sh` 即可。

### 方式 B：给宿主机源码目录打补丁（配合 `deploy.py up / update` 编译）

适用于希望在 `deploy.py build/update` 阶段直接编入镜像的场景：

```bash
# 1. 对原版上游源码目录打幂等补丁（自动备份原文件到 host/.harmony-patch-backup/）
bash install.sh --source /root/rokbot/src

# 2. 照常执行官方部署或更新
cd /root/rokbot/src/host
python3 deploy.py update --home /root/rokbot ...

# 3. 下次 git pull 拉取上游更新前，一键还原洁净工作区（git diff 归零）
bash /tmp/rokbot-harmony-host-patch/install.sh --uninstall --source /root/rokbot/src
```
