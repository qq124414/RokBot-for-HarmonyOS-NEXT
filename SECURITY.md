# 安全说明 / Security Policy

## 报告安全漏洞 / Reporting a Vulnerability

请**不要**在公开的 GitHub Issue 或 Pull Request 中披露安全漏洞。请使用本仓库的 **Security → Report a vulnerability**（GitHub 私密安全通告）或主项目安全通道（https://github.com/hongfaqiu/rokbot/security/advisories/new）提交，并附上影响范围与复现步骤。

Please **do not** report security vulnerabilities in public GitHub issues or pull requests. Use **Security → Report a vulnerability** on this repository (or https://github.com/hongfaqiu/rokbot/security/advisories/new) with impact details and reproduction steps.

## 客户端安全与构建守则 / Client & Build Security Practices

- **严禁提交签名证书与 AGC 私密配置**：切勿将 `.cer`、`.p7b`、`.p12`、`.keystore`、`.sign/`、`*private.json` 或 `agconnect-services.json` 提交至 Git 仓库。真机调试请在本地 DevEco Studio 中使用自动签名。
- **凭据硬件隔离存储**：配对凭据与会话令牌统一经由 `@kit.AssetStoreKit` / `@kit.UniversalKeystoreKit`（HUKS）硬件级加密保存，切勿改为明文日志或普通未加密文件输出。
- **扩展进程与应用锁边界**：`ShareExtensionAbility` 与小艺意图后台入口共享生物识别应用锁（`@kit.UserAuthenticationKit`）保护，修改扩展生命周期时请保持退后台自动重锁语义。
- **受限 Web 容器隔离**：`@kit.ArkWeb` 仅允许在离线画布沙盒（拦截全部外网请求、零 JS 桥接）与云电脑 noVNC 隔离页中挂载，禁止在主对话流或常规界面引入外网可执行 WebView。
