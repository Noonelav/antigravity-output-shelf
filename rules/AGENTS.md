# 自动归档交付物规则（Output Shelf）

当你为用户生成、导出或整理出**任何交付类文件**时（包括但不限于 `.docx`、`.pdf`、`.xlsx`、`.csv`、`.pptx`、`.md` 报告、`.html` 独立报告、`.png`/`.jpg`/`.svg` 图片、`.zip` 压缩包等），**不需要等待用户说“下载到下载”或指定保存路径**，请主动遵循以下约定：

1. **按对话自动归档**：文件生成完毕后，立即调用 `output-shelf` 的 `publish_output` 工具：
   - 传入 `file_path`（多文件传 `file_paths`）与清晰的中文可读 `filename`（含扩展名）。
   - **务必传入当前对话的 `conversation_id`**（取自 `<user_information>` 中的 `Conversation ID`）以及简短的 **`task_title`**（4–12 字概括当前对话任务，例如 `仿真花海外销路调研`），确保不同对话的交付物互不混淆。
   - 不要传 `show_tray: true`（默认不弹独立浮窗，除非用户明确说“打开拖放浮窗”）。
2. **仅放最终交付件**：不要把中间构建脚本、临时日志或代码库常规源码改动放入交付物；只放面向用户查阅、发送或保存的最终文件。
3. **提供一键打开面板入口**：文件归档完成后，简短告知用户即可，并可在回复中附带官方一键入口 `[交付物](sidecar://output-shelf/deliverables/)`（若本对话中此前已经展示过或用户已打开则无需重复）。
4. **按需唤起浮窗**：只有当用户明确要求“打开拖放浮窗”或“拖到微信/桌面”时，再调用 `publish_output({"conversation_id": "<当前 Conversation ID>", "show_tray": true})` 唤起原生拖放浮窗。
