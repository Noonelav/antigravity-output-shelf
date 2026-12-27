# Antigravity Output Shelf（交付物）

[中文说明](#中文说明) | [English](#english)

---

## 中文说明

一个专为 **Google Antigravity** 打造的官方架构交付物管理插件。以后每当 AI 生成 Word、PDF、表格、图片、Markdown 报告或压缩包时，**无需再手动告诉 AI “下载到下载文件夹”**，文件会按当前对话自动归档并内嵌展示在 Antigravity 原生侧边栏（**概览 → 插件 → 交付物**）中。

### 核心特性

- **原生官方 Sidecar 面板**：基于 Antigravity 官方 `sidecar_sdk`（`SIDECAR_UI_ENTRYPOINT_AUX_PANE`）构建，直接出现在 **概览 → 插件 → 交付物**，自动复用宿主明暗主题与自定义 CSS 变量，**不修改客户端安装文件，不使用未公开调试端口注入**。
- **按当前对话自动隔离**：通过 `window.sidecar.conversationId` 自动识别你当前查看的对话，不同任务的交付物互不串线；同时支持顶部「当前对话 / 全部」一键切换，在「全部」视图中可直接跳转回对应历史对话。
- **零摩擦传给其他 App**：
  - **一键复制真实文件**：点击行内复制图标将真实 `POSIX file` 写入系统剪贴板，切到 **微信 / 飞书 / 钉钉 / 邮件 / 访达** 直接 `⌘V` 粘贴发送；
  - **按需原生拖放浮窗（macOS）**：默认关闭不打扰界面；需要鼠标直接往外拖时，点击面板右上角「浮窗」图标即可呼出原生 Swift / AppKit 无焦点悬浮卡片（支持系统级 `NSDraggingSource` 复制拖拽到任意 App）。
  - 支持双击系统打开、访达定位、另存到「下载」、Antigravity 侧边栏预览与清理。
- **零第三方运行时依赖**：MCP 服务端使用纯 Python 3 标准库实现，Sidecar 使用 Node.js 内置模块 + Antigravity 自带 `sidecar_sdk`，原生拖放浮窗使用 macOS 自带 `swiftc` 本地编译。

### 架构一览

```text
AI 对话规则 (rules/AGENTS.md 自动携带 conversation_id + task_title)
        │
        ▼
Python Stdio MCP Server (bin/output_shelf_mcp.py)
  ├─ 持久化归档: ~/.gemini/antigravity/plugin_data/output-shelf/files/<id>/<filename>
  └─ 原子索引:   ~/.gemini/antigravity/plugin_data/output-shelf/manifest.json
        │
        ├──▶ Antigravity 官方 Sidecar 面板 (sidecars/deliverables/, 概览 → 插件 → 交付物)
        └──▶ [按需] macOS 原生拖放浮窗 (bin/OutputShelfTray, Swift/AppKit)
```

### 快速安装

```bash
git clone https://github.com/Noonelav/antigravity-output-shelf.git
cd antigravity-output-shelf
./install.sh
```

安装完成后 Antigravity 会自动发现 `~/.gemini/config/plugins/output-shelf`，无需重启即可在 **概览 → 插件 → 交付物** 中打开。

### 卸载

```bash
./uninstall.sh              # 移除插件（默认保留已归档的历史交付文件）
./uninstall.sh --purge-data # 移除插件并清空归档文件目录
```

### 运行范围与隐私说明

- **完全本地运行**：零外部网络请求，不上传任何文件或对话数据。
- **本地读写目录**：
  - 插件安装目录：`~/.gemini/config/plugins/output-shelf/`
  - 交付物归档与配置目录：`~/.gemini/antigravity/plugin_data/output-shelf/`
  - 仅在用户主动点击「另存到下载」或勾选「同步备份到下载」时写入 `~/Downloads/`。
- **系统集成**：通过 `mcp_config.json` 注册本地 Stdio MCP 工具 `publish_output`，通过 `sidecars/deliverables/sidecar.json` 注册官方 Sidecar UI；macOS 复制文件使用 `osascript` 写入剪贴板，打开/定位文件使用 `open`。

---

## English

An official-architecture deliverables manager plugin for **Google Antigravity**. Whenever the agent produces deliverable files (`.docx`, `.pdf`, `.xlsx`, `.csv`, `.pptx`, `.md`, images, archives, etc.), they are automatically archived per conversation and displayed natively inside Antigravity's **Overview → Plugins → Deliverables** sidecar pane—no more repeatedly asking the agent to "save to Downloads".

### Key Features

- **Native Antigravity Sidecar UI**: Built with Antigravity's official `sidecar_sdk` (`SIDECAR_UI_ENTRYPOINT_AUX_PANE`), inheriting live host theme CSS variables seamlessly without touching client binaries or undocumented debug ports.
- **Automatic Per-Conversation Scoping**: Reads `window.sidecar.conversationId` so each conversation shows its own deliverables, with a clean **Current / All** toggle and direct jump-to-conversation links.
- **Instant Handoff to Other Apps**:
  - **One-click Copy File (macOS)**: Writes the real file object (`POSIX file`) to the system clipboard so you can paste (`⌘V`) directly into WeChat, Feishu/Lark, Mail, Slack, or Finder.
  - **On-Demand Native macOS Drag Tray**: Quiet by default (no floating clutter). Click the tray icon in the sidecar header whenever you want a non-activating native Swift/AppKit floating shelf with system-level `NSDraggingSource` drag-and-drop to any app.
- **Zero External Runtime Dependencies**: Pure Python 3 stdlib MCP server, Node.js ESM sidecar using Antigravity's bundled `sidecar_sdk`, and locally compiled Swift/AppKit binary on macOS.

### Install

```bash
git clone https://github.com/Noonelav/antigravity-output-shelf.git
cd antigravity-output-shelf
./install.sh
```

Antigravity discovers `~/.gemini/config/plugins/output-shelf` automatically. Open it via **Overview → Plugins → 交付物 (Deliverables)**.

### Uninstall

```bash
./uninstall.sh              # Remove plugin (keeps archived files)
./uninstall.sh --purge-data # Remove plugin and archived files
```

### Runtime Scope & Security

- **100% Local**: Zero external network calls and zero telemetry.
- **Storage**: Plugin installed at `~/.gemini/config/plugins/output-shelf/`; archived files stored at `~/.gemini/antigravity/plugin_data/output-shelf/`. Writes to `~/Downloads/` only on explicit user action or opt-in mirror setting.

## License

[MIT](./LICENSE)
