# 贡献指南 / Contributing Guide

感谢对 RokBot HarmonyOS NEXT 原生客户端的关注与贡献！提交 Pull Request 前请确认以下工程规范与许可约定。

Thank you for contributing to the RokBot HarmonyOS NEXT native client. Please review the architecture rules and licensing terms below before opening a pull request.

## 1. 许可约定 / License Terms

本仓库采用 **[RokBot Noncommercial License 1.0](LICENSE)**（及上游 [ProkBot Noncommercial License 1.0](LICENSES/ProkBot-Noncommercial-1.0.txt)）发布，**仅限个人自用、学习研究与非商业分发，禁止任何形式的商业用途**。提交贡献即表示你同意将所提交的代码与文档按相同的非商业许可证条款授权。

Contributions are accepted under the [RokBot Noncommercial License 1.0](LICENSE) for noncommercial use only.

## 2. 架构与代码门禁 / Architecture & Code Rules

所有规则均由 `tests/frontend-parity.test.mjs` 与 `code-linter.json5` 自动守护：

1. **三层模块化边界**：
   - `commons/core`（`@rokbot/core` HAR）严禁反向引用 `entry/`，严禁使用 `@ComponentV2`、`@ObservedV2` 或 `$r(...)` 等 UI 层装饰器与资源宏。
   - `entry/src/main/ets/components/` 纯组件层通过依赖倒置桥接器交互，严禁直接导入 `RokAppStore`。
2. **官方系统资源与零 Emoji 规范**：
   - 颜色走 `resources/base|dark/element/color.json`（`RokColor.*`），文案走 `resources/base|en_US/element/string.json`（中英双语必须成对补齐），禁止在组件间手动透传 `isDark`。
   - 图标统一使用系统 `SymbolGlyph`（`RokIcon`），源码与资源字符串中禁止出现系统 Emoji 字符或旧品牌词。
3. **动态路由表**：
   - 新增工作台页面须注册在 `entry/src/main/resources/base/profile/route_map.json` 并导出 `@Builder` 入口函数，不在 `WorkspaceShell` 中硬编码 `.navDestination()`。
4. **零私钥与零二进制污染**：
   - 严禁提交 `.cer` / `.p7b` / `.p12` 签名文件、`agconnect-services.json`、`entry/libs/*.so` 或 `.hap` 编译产物。

## 3. 提交前本地自检 / Pre-PR Verification

需要 **Node.js >= 22.13**（使用内置 `node:test`、`node:sqlite` 与 TypeScript 类型剥离运行器）：

```bash
node --test "tests/*.test.mjs"
```

在 DevEco Studio 中打开仓库根目录后，请运行 **Code Linter**（读取根目录 `code-linter.json5`）并确认 `hvigorw assembleHap --no-daemon` 构建通过。
