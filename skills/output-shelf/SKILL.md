---
name: output-shelf
description: >-
  Archive generated documents, reports, spreadsheets, images, and deliverables
  scoped by conversation into the native Antigravity Deliverables sidecar pane
  (概览 → 插件 → 交付物), with one-click file copy (Cmd+V) and on-demand macOS
  drag-and-drop tray.
---

# Output Shelf（交付物）工作流

当你需要向用户交付实体文件时，按以下步骤操作：

1. **生成清晰可读的交付件**：在工作区或当前对话 `scratch/` 生成最终文件，使用干净的中文或语义化文件名（含正确扩展名）。
2. **按对话自动归档**：调用 `output-shelf` MCP 服务的 `publish_output` 工具，务必传入：
   - `file_path` 或 `file_paths`
   - `conversation_id`（来自 `<user_information>` 的 `Conversation ID`）
   - `task_title`（4–12 字概括当前任务）
   - `filename`（可选，覆盖归档展示名）
3. **默认静默内嵌**：不传 `show_tray: true`，让交付物直接出现在 Antigravity 原生右侧面板（**概览 → 插件 → 交付物**），并按需在回复中给出 `[交付物](sidecar://output-shelf/deliverables/)` 一键打开入口。用户平时可直接点「复制文件」再 `⌘V` 发微信/飞书，需要鼠标拖拽时可在面板右上角按需呼出原生浮窗。
