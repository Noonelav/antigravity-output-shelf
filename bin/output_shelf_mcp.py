#!/usr/bin/env python3
"""
Output Shelf MCP Server (Antigravity Plugin: output-shelf)
Zero external Python dependencies. Supports per-conversation / per-task
deliverable scoping, Antigravity MCP Apps side pane UI, and native macOS
floating drag-and-drop tray sync.
"""

import argparse
import base64
import datetime
import json
import mimetypes
import os
import shutil
import signal
import subprocess
import sys
import time
import uuid
from pathlib import Path
from typing import Any, Dict, List, Optional

APP_URI = "ui://output-shelf/app.html"
MAX_ITEMS = 120
MAX_DOWNLOAD_BLOB_BYTES = 6 * 1024 * 1024


class OutputShelfServer:
    def __init__(self, data_dir: Path, plugin_root: Path):
        self.data_dir = data_dir.expanduser().resolve()
        self.plugin_root = plugin_root.expanduser().resolve()
        self.files_dir = self.data_dir / "files"
        self.manifest_path = self.data_dir / "manifest.json"
        self.pid_path = self.data_dir / "tray.pid"
        self.ui_html_path = self.plugin_root / "ui" / "app.html"
        self.tray_binary = self.plugin_root / "bin" / "OutputShelfTray"

        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.files_dir.mkdir(parents=True, exist_ok=True)

    # ------------------------------------------------------------------
    # Manifest Persistence
    # ------------------------------------------------------------------
    def _default_manifest(self) -> Dict[str, Any]:
        return {
            "items": [],
            "settings": {
                "auto_tray": False,
                "auto_mirror_downloads": False,
            },
            "active_conversation_id": None,
        }

    def load_manifest(self) -> Dict[str, Any]:
        if not self.manifest_path.exists():
            return self._default_manifest()
        try:
            data = json.loads(self.manifest_path.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                return self._default_manifest()
            items = data.get("items")
            if not isinstance(items, list):
                items = []
            settings = data.get("settings")
            if not isinstance(settings, dict):
                settings = {}
            merged_settings = {
                "auto_tray": bool(settings.get("auto_tray", False)),
                "auto_mirror_downloads": bool(settings.get("auto_mirror_downloads", False)),
            }
            active_cid = data.get("active_conversation_id")
            if active_cid is not None and not isinstance(active_cid, str):
                active_cid = None
            return {
                "items": items,
                "settings": merged_settings,
                "active_conversation_id": active_cid,
            }
        except Exception:
            return self._default_manifest()

    def save_manifest(self, manifest: Dict[str, Any]) -> None:
        tmp = self.data_dir / "manifest.json.tmp"
        tmp.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
        os.replace(tmp, self.manifest_path)

    def _sorted_items(self, items: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
        enriched = []
        for item in items:
            row = dict(item)
            stored = row.get("stored_path", "")
            row["exists"] = bool(stored and os.path.isfile(stored))
            if not row.get("conversation_id"):
                row["conversation_id"] = "_default"
            if not row.get("task_title"):
                row["task_title"] = "默认交付物" if row["conversation_id"] == "_default" else row["conversation_id"][:8]
            enriched.append(row)
        enriched.sort(
            key=lambda x: (1 if x.get("pinned") else 0, x.get("created_at", "")),
            reverse=True,
        )
        return enriched

    def _build_conversations(self, items: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
        groups: Dict[str, Dict[str, Any]] = {}
        for item in items:
            cid = item.get("conversation_id") or "_default"
            title = item.get("task_title") or ("默认交付物" if cid == "_default" else cid[:8])
            created_at = item.get("created_at") or ""
            if cid not in groups:
                groups[cid] = {
                    "id": cid,
                    "title": title,
                    "count": 1,
                    "latest_at": created_at,
                }
            else:
                g = groups[cid]
                g["count"] += 1
                if created_at >= g["latest_at"]:
                    g["latest_at"] = created_at
                    if item.get("task_title"):
                        g["title"] = item["task_title"]
        result = list(groups.values())
        result.sort(key=lambda x: x["latest_at"], reverse=True)
        return result

    # ------------------------------------------------------------------
    # Native macOS Tray Process Control
    # ------------------------------------------------------------------
    def _get_tray_pid(self) -> Optional[int]:
        if not self.pid_path.exists():
            return None
        try:
            pid = int(self.pid_path.read_text(encoding="utf-8").strip())
            if pid <= 1:
                return None
            os.kill(pid, 0)
            return pid
        except Exception:
            return None

    def is_tray_running(self) -> bool:
        return self._get_tray_pid() is not None

    def signal_tray_reload(self) -> bool:
        pid = self._get_tray_pid()
        if pid is None:
            return False
        try:
            os.kill(pid, signal.SIGUSR1)
            return True
        except Exception:
            return False

    def show_tray(self) -> bool:
        if sys.platform != "darwin" or not self.tray_binary.exists():
            return False
        if self.signal_tray_reload():
            return True
        try:
            subprocess.Popen(
                [str(self.tray_binary), "--data-dir", str(self.data_dir)],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
                close_fds=True,
            )
            for _ in range(8):
                time.sleep(0.1)
                if self.is_tray_running():
                    break
            return True
        except Exception as exc:
            sys.stderr.write(f"[output-shelf] Failed to start tray: {exc}\n")
            return False

    def hide_tray(self) -> bool:
        pid = self._get_tray_pid()
        if pid is None:
            return False
        try:
            os.kill(pid, signal.SIGTERM)
            time.sleep(0.1)
            return True
        except Exception:
            return False

    # ------------------------------------------------------------------
    # State Snapshot & File Operations
    # ------------------------------------------------------------------
    def build_state_payload(
        self,
        notice: Optional[str] = None,
        latest_id: Optional[str] = None,
        scoped_conversation_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        manifest = self.load_manifest()
        items = self._sorted_items(manifest["items"])
        conversations = self._build_conversations(items)
        active_cid = manifest.get("active_conversation_id")
        if not active_cid and conversations:
            active_cid = conversations[0]["id"]

        payload: Dict[str, Any] = {
            "items": items,
            "conversations": conversations,
            "activeConversationId": active_cid or "all",
            "settings": manifest["settings"],
            "trayRunning": self.is_tray_running(),
            "traySupported": sys.platform == "darwin" and self.tray_binary.exists(),
            "dataDir": str(self.data_dir),
            "filesDir": str(self.files_dir),
        }
        if scoped_conversation_id:
            payload["scopedConversationId"] = scoped_conversation_id
        if notice:
            payload["notice"] = notice
        if latest_id:
            payload["latestId"] = latest_id
        return payload

    def _safe_filename(self, name: str) -> str:
        cleaned = os.path.basename(name.strip())
        cleaned = cleaned.replace("/", "_").replace("\x00", "")
        return cleaned or "output_file"

    def _mirror_to_downloads(self, src_path: Path, subfolder: Optional[str] = None) -> Optional[Path]:
        downloads = Path.home() / "Downloads"
        target_dir = downloads / subfolder if subfolder else downloads
        try:
            target_dir.mkdir(parents=True, exist_ok=True)
            stem = src_path.stem
            suffix = src_path.suffix
            dest = target_dir / src_path.name
            idx = 1
            while dest.exists():
                dest = target_dir / f"{stem} ({idx}){suffix}"
                idx += 1
            shutil.copy2(src_path, dest)
            return dest
        except Exception as exc:
            sys.stderr.write(f"[output-shelf] Copy to Downloads failed: {exc}\n")
            return None

    def publish_files(
        self,
        paths: List[str],
        title: Optional[str] = None,
        summary: Optional[str] = None,
        filename_override: Optional[str] = None,
        conversation_id: Optional[str] = None,
        task_title: Optional[str] = None,
        show_tray_override: Optional[bool] = None,
        pin: bool = False,
    ) -> Dict[str, Any]:
        manifest = self.load_manifest()
        added_items: List[Dict[str, Any]] = []
        errors: List[str] = []

        norm_cid = conversation_id.strip() if isinstance(conversation_id, str) and conversation_id.strip() else "_default"
        norm_task = task_title.strip() if isinstance(task_title, str) and task_title.strip() else ""
        if not norm_task:
            # Reuse existing task_title for this conversation if available
            for existing in manifest["items"]:
                if existing.get("conversation_id") == norm_cid and existing.get("task_title"):
                    norm_task = existing["task_title"]
                    break
        if not norm_task:
            norm_task = "当前任务" if norm_cid != "_default" else "默认交付物"

        for raw_path in paths:
            src = Path(raw_path).expanduser()
            if not src.exists() or not src.is_file():
                errors.append(f"文件不存在: {raw_path}")
                continue

            item_id = uuid.uuid4().hex[:12]
            raw_name = filename_override if (filename_override and len(paths) == 1) else src.name
            safe_name = self._safe_filename(raw_name)
            item_dir = self.files_dir / item_id
            item_dir.mkdir(parents=True, exist_ok=True)
            dest_path = item_dir / safe_name
            shutil.copy2(src, dest_path)

            stat = dest_path.stat()
            mime, _ = mimetypes.guess_type(str(dest_path))
            now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()

            record = {
                "id": item_id,
                "filename": safe_name,
                "stored_path": str(dest_path),
                "original_path": str(src.resolve()),
                "title": (title if (title and len(paths) == 1) else safe_name),
                "summary": summary or "",
                "size_bytes": stat.st_size,
                "mime_type": mime or "application/octet-stream",
                "created_at": now_iso,
                "pinned": bool(pin),
                "conversation_id": norm_cid,
                "task_title": norm_task,
            }
            manifest["items"].insert(0, record)
            added_items.append(record)

            if manifest["settings"].get("auto_mirror_downloads"):
                self._mirror_to_downloads(dest_path, subfolder="Antigravity输出")

        # Update active conversation & backfill cleaner task title on same conversation
        if norm_cid != "_default" or added_items:
            manifest["active_conversation_id"] = norm_cid
            if isinstance(task_title, str) and task_title.strip():
                for item in manifest["items"]:
                    if item.get("conversation_id") == norm_cid:
                        item["task_title"] = norm_task

        # Trim oldest unpinned items if over cap
        if len(manifest["items"]) > MAX_ITEMS:
            pinned_list = [i for i in manifest["items"] if i.get("pinned")]
            unpinned_list = [i for i in manifest["items"] if not i.get("pinned")]
            keep_unpinned = unpinned_list[: max(0, MAX_ITEMS - len(pinned_list))]
            drop_unpinned = unpinned_list[max(0, MAX_ITEMS - len(pinned_list)) :]
            for dropped in drop_unpinned:
                try:
                    p = Path(dropped.get("stored_path", "")).parent
                    if str(p).startswith(str(self.files_dir) + os.sep):
                        shutil.rmtree(p, ignore_errors=True)
                except Exception:
                    pass
            manifest["items"] = pinned_list + keep_unpinned

        self.save_manifest(manifest)

        should_show_tray = (
            show_tray_override
            if show_tray_override is not None
            else bool(manifest["settings"].get("auto_tray", False))
        )
        if added_items and should_show_tray:
            self.show_tray()
        elif self.is_tray_running():
            self.signal_tray_reload()

        latest_id = added_items[0]["id"] if added_items else None
        if added_items:
            names = "、".join(i["filename"] for i in added_items)
            notice = f"已存入：{names}"
        elif errors:
            notice = "；".join(errors)
        else:
            notice = None

        return {
            "added": added_items,
            "errors": errors,
            "state": self.build_state_payload(
                notice=notice,
                latest_id=latest_id,
                scoped_conversation_id=norm_cid if norm_cid != "_default" else None,
            ),
        }

    def _find_item(self, item_id: str) -> Optional[Dict[str, Any]]:
        manifest = self.load_manifest()
        for item in manifest["items"]:
            if item.get("id") == item_id:
                return item
        return None

    # ------------------------------------------------------------------
    # MCP Tool Dispatch
    # ------------------------------------------------------------------
    def get_tools_list(self) -> List[Dict[str, Any]]:
        return [
            {
                "name": "publish_output",
                "title": "归档交付物",
                "description": (
                    "Publish one or more generated deliverable files (e.g. .docx, .pdf, .md, .xlsx, .png, .zip) "
                    "into the Output Shelf deliverables panel (概览 → 插件 → 交付物) scoped by conversation_id and task_title. "
                    "Does not open an external floating window unless show_tray=true or user enabled auto_tray."
                ),
                "inputSchema": {
                    "type": "object",
                    "properties": {
                        "file_path": {
                            "type": "string",
                            "description": "Absolute path to a generated deliverable file.",
                        },
                        "file_paths": {
                            "type": "array",
                            "items": {"type": "string"},
                            "description": "Optional list of absolute file paths to publish together.",
                        },
                        "conversation_id": {
                            "type": "string",
                            "description": "Current conversation ID so deliverables stay scoped to this conversation/task.",
                        },
                        "task_title": {
                            "type": "string",
                            "description": "Short human-readable task title (4-12 chars) for grouping deliverables.",
                        },
                        "title": {
                            "type": "string",
                            "description": "Optional display title.",
                        },
                        "summary": {
                            "type": "string",
                            "description": "Optional short description.",
                        },
                        "filename": {
                            "type": "string",
                            "description": "Optional clean filename (including extension) when publishing a single file.",
                        },
                        "show_tray": {
                            "type": "boolean",
                            "description": "Optional. Set true ONLY if the user explicitly asks to open the macOS floating drag tray.",
                        },
                        "pin": {
                            "type": "boolean",
                            "description": "Pin the file to the top of its task list.",
                        },
                    },
                },
            },
        ]

    def call_tool(self, name: str, arguments: Dict[str, Any]) -> Dict[str, Any]:
        args = arguments or {}

        if name == "publish_output":
            paths: List[str] = []
            if isinstance(args.get("file_path"), str) and args["file_path"].strip():
                paths.append(args["file_path"].strip())
            if isinstance(args.get("file_paths"), list):
                for p in args["file_paths"]:
                    if isinstance(p, str) and p.strip() and p.strip() not in paths:
                        paths.append(p.strip())

            conv_id = args.get("conversation_id")
            task_title = args.get("task_title")

            if not paths:
                if isinstance(conv_id, str) and conv_id.strip():
                    manifest = self.load_manifest()
                    manifest["active_conversation_id"] = conv_id.strip()
                    if isinstance(task_title, str) and task_title.strip():
                        for it in manifest["items"]:
                            if it.get("conversation_id") == conv_id.strip():
                                it["task_title"] = task_title.strip()
                    self.save_manifest(manifest)
                    if args.get("show_tray") is True:
                        self.show_tray()
                    elif self.is_tray_running():
                        self.signal_tray_reload()
                elif args.get("show_tray") is True:
                    self.show_tray()

                state = self.build_state_payload(
                    scoped_conversation_id=conv_id.strip() if isinstance(conv_id, str) and conv_id.strip() else None
                )
                return {
                    "content": [{"type": "text", "text": f"当前共有 {len(state['items'])} 个交付物。"}],
                    "structuredContent": state,
                }

            res = self.publish_files(
                paths=paths,
                title=args.get("title"),
                summary=args.get("summary"),
                filename_override=args.get("filename"),
                conversation_id=conv_id,
                task_title=task_title,
                show_tray_override=args.get("show_tray"),
                pin=bool(args.get("pin", False)),
            )
            if res["errors"] and not res["added"]:
                return {
                    "isError": True,
                    "content": [{"type": "text", "text": "存入失败：" + "；".join(res["errors"])}],
                    "structuredContent": res["state"],
                }
            names = ", ".join(i["filename"] for i in res["added"])
            return {
                "content": [{"type": "text", "text": f"已存入交付物：{names}"}],
                "structuredContent": res["state"],
            }

        if name == "shelf_list":
            state = self.build_state_payload()
            return {
                "content": [{"type": "text", "text": f"Loaded {len(state['items'])} items."}],
                "structuredContent": state,
            }

        if name == "shelf_select_conversation":
            cid = str(args.get("conversation_id") or "all").strip() or "all"
            manifest = self.load_manifest()
            manifest["active_conversation_id"] = cid
            self.save_manifest(manifest)
            if self.is_tray_running():
                self.signal_tray_reload()
            return {
                "content": [{"type": "text", "text": f"Switched to {cid}."}],
                "structuredContent": self.build_state_payload(),
            }

        if name == "shelf_copy_file":
            item = self._find_item(str(args.get("id", "")))
            if not item or not os.path.isfile(item["stored_path"]):
                return {
                    "isError": True,
                    "content": [{"type": "text", "text": "文件不存在。"}],
                    "structuredContent": self.build_state_payload(notice="文件不存在"),
                }
            if sys.platform == "darwin":
                proc = subprocess.run(
                    [
                        "osascript",
                        "-e", "on run argv",
                        "-e", "set the clipboard to (POSIX file (item 1 of argv))",
                        "-e", "end run",
                        "--",
                        item["stored_path"],
                    ],
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.PIPE,
                    text=True,
                )
                if proc.returncode != 0:
                    return {
                        "isError": True,
                        "content": [{"type": "text", "text": f"复制失败：{proc.stderr.strip()}"}],
                        "structuredContent": self.build_state_payload(notice="复制失败"),
                    }
            msg = "已复制 · ⌘V 粘贴"
            return {
                "content": [{"type": "text", "text": msg}],
                "structuredContent": self.build_state_payload(notice=msg),
            }

        if name == "shelf_reveal_finder":
            item = self._find_item(str(args.get("id", "")))
            if not item or not os.path.isfile(item["stored_path"]):
                return {
                    "isError": True,
                    "content": [{"type": "text", "text": "文件不存在。"}],
                    "structuredContent": self.build_state_payload(notice="文件不存在"),
                }
            subprocess.Popen(
                ["open", "-R", item["stored_path"]],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            return {
                "content": [{"type": "text", "text": "已在访达中显示"}],
                "structuredContent": self.build_state_payload(),
            }

        if name == "shelf_open_file":
            item = self._find_item(str(args.get("id", "")))
            if not item or not os.path.isfile(item["stored_path"]):
                return {
                    "isError": True,
                    "content": [{"type": "text", "text": "文件不存在。"}],
                    "structuredContent": self.build_state_payload(notice="文件不存在"),
                }
            subprocess.Popen(
                ["open", item["stored_path"]],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            return {
                "content": [{"type": "text", "text": "已打开"}],
                "structuredContent": self.build_state_payload(),
            }

        if name == "shelf_save_downloads":
            item = self._find_item(str(args.get("id", "")))
            if not item or not os.path.isfile(item["stored_path"]):
                return {
                    "isError": True,
                    "content": [{"type": "text", "text": "文件不存在。"}],
                    "structuredContent": self.build_state_payload(notice="文件不存在"),
                }
            dest = self._mirror_to_downloads(Path(item["stored_path"]))
            if not dest:
                return {
                    "isError": True,
                    "content": [{"type": "text", "text": "保存失败。"}],
                    "structuredContent": self.build_state_payload(notice="保存失败"),
                }
            return {
                "content": [{"type": "text", "text": f"已存至下载：{dest.name}"}],
                "structuredContent": self.build_state_payload(notice="已存至下载"),
            }

        if name == "shelf_toggle_tray":
            action = args.get("action", "toggle")
            running = self.is_tray_running()
            if action == "show" or (action == "toggle" and not running):
                ok = self.show_tray()
                msg = "浮窗已显示" if ok else "无法启动浮窗"
            else:
                self.hide_tray()
                msg = "浮窗已关闭"
            return {
                "content": [{"type": "text", "text": msg}],
                "structuredContent": self.build_state_payload(notice=msg),
            }

        if name == "shelf_toggle_pin":
            target_id = str(args.get("id", ""))
            manifest = self.load_manifest()
            for item in manifest["items"]:
                if item.get("id") == target_id:
                    item["pinned"] = not bool(item.get("pinned"))
                    self.save_manifest(manifest)
                    if self.is_tray_running():
                        self.signal_tray_reload()
                    return {
                        "content": [{"type": "text", "text": "Updated pin."}],
                        "structuredContent": self.build_state_payload(),
                    }
            return {
                "isError": True,
                "content": [{"type": "text", "text": "未找到该文件。"}],
                "structuredContent": self.build_state_payload(),
            }

        if name == "shelf_delete_item":
            manifest = self.load_manifest()
            if args.get("clear_unpinned"):
                scope_cid = args.get("conversation_id")
                kept = []
                removed_count = 0
                for item in manifest["items"]:
                    item_cid = item.get("conversation_id") or "_default"
                    in_scope = (not scope_cid or scope_cid == "all" or item_cid == scope_cid)
                    if item.get("pinned") or not in_scope:
                        kept.append(item)
                    else:
                        removed_count += 1
                        p = Path(item.get("stored_path", "")).parent
                        if str(p).startswith(str(self.files_dir) + os.sep):
                            shutil.rmtree(p, ignore_errors=True)
                manifest["items"] = kept
                self.save_manifest(manifest)
                if self.is_tray_running():
                    self.signal_tray_reload()
                return {
                    "content": [{"type": "text", "text": f"Cleared {removed_count} items."}],
                    "structuredContent": self.build_state_payload(notice=f"已清空 {removed_count} 项"),
                }

            target_id = str(args.get("id", ""))
            kept = []
            for item in manifest["items"]:
                if item.get("id") == target_id:
                    p = Path(item.get("stored_path", "")).parent
                    if str(p).startswith(str(self.files_dir) + os.sep):
                        shutil.rmtree(p, ignore_errors=True)
                else:
                    kept.append(item)
            manifest["items"] = kept
            self.save_manifest(manifest)
            if self.is_tray_running():
                self.signal_tray_reload()
            return {
                "content": [{"type": "text", "text": "Removed."}],
                "structuredContent": self.build_state_payload(),
            }

        if name == "shelf_update_settings":
            manifest = self.load_manifest()
            if "auto_tray" in args:
                manifest["settings"]["auto_tray"] = bool(args["auto_tray"])
            if "auto_mirror_downloads" in args:
                manifest["settings"]["auto_mirror_downloads"] = bool(args["auto_mirror_downloads"])
            self.save_manifest(manifest)
            return {
                "content": [{"type": "text", "text": "Settings saved."}],
                "structuredContent": self.build_state_payload(),
            }

        if name == "shelf_get_file_data":
            item = self._find_item(str(args.get("id", "")))
            if not item or not os.path.isfile(item["stored_path"]):
                return {"isError": True, "content": [{"type": "text", "text": "文件不存在。"}]}
            size = os.path.getsize(item["stored_path"])
            if size > MAX_DOWNLOAD_BLOB_BYTES:
                return {"isError": True, "content": [{"type": "text", "text": "文件过大。"}]}
            raw = Path(item["stored_path"]).read_bytes()
            b64 = base64.b64encode(raw).decode("ascii")
            return {
                "content": [{"type": "text", "text": "OK"}],
                "structuredContent": {
                    "filename": item["filename"],
                    "mimeType": item.get("mime_type") or "application/octet-stream",
                    "base64": b64,
                },
            }

        return {
            "isError": True,
            "content": [{"type": "text", "text": f"Unknown tool: {name}"}],
        }

    # ------------------------------------------------------------------
    # JSON-RPC 2.0 Loop
    # ------------------------------------------------------------------
    def handle_request(self, msg: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        req_id = msg.get("id")
        method = msg.get("method", "")
        params = msg.get("params") or {}

        if req_id is None:
            return None

        try:
            if method == "initialize":
                proto = params.get("protocolVersion") or "2025-03-26"
                result = {
                    "protocolVersion": proto,
                    "capabilities": {
                        "tools": {"listChanged": False},
                        "resources": {"subscribe": False, "listChanged": False},
                    },
                    "serverInfo": {"name": "output-shelf", "version": "1.1.0"},
                }
            elif method == "ping":
                result = {}
            elif method == "tools/list":
                result = {"tools": self.get_tools_list()}
            elif method == "tools/call":
                result = self.call_tool(params.get("name", ""), params.get("arguments") or {})
            elif method == "resources/list":
                result = {
                    "resources": [
                        {
                            "uri": APP_URI,
                            "name": "交付物",
                            "description": "Per-conversation Output Shelf UI",
                            "mimeType": "text/html;profile=mcp-app",
                            "_meta": {"ui": {"prefersBorder": False}},
                        }
                    ]
                }
            elif method == "resources/read":
                uri = params.get("uri")
                if uri != APP_URI:
                    return {
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "error": {"code": -32602, "message": f"Unknown resource URI: {uri}"},
                    }
                if not self.ui_html_path.exists():
                    return {
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "error": {"code": -32603, "message": "UI bundle app.html not found"},
                    }
                html_text = self.ui_html_path.read_text(encoding="utf-8")
                result = {
                    "contents": [
                        {
                            "uri": APP_URI,
                            "mimeType": "text/html;profile=mcp-app",
                            "text": html_text,
                            "_meta": {"ui": {"prefersBorder": False}},
                        }
                    ]
                }
            elif method == "prompts/list":
                result = {"prompts": []}
            else:
                return {
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "error": {"code": -32601, "message": f"Method not found: {method}"},
                }

            return {"jsonrpc": "2.0", "id": req_id, "result": result}
        except Exception as exc:
            sys.stderr.write(f"[output-shelf] Error handling {method}: {exc}\n")
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {"code": -32603, "message": str(exc)},
            }

    def run_stdio(self) -> None:
        for raw_line in sys.stdin:
            line = raw_line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError as exc:
                sys.stderr.write(f"[output-shelf] Invalid JSON: {exc}\n")
                continue
            response = self.handle_request(msg)
            if response is not None:
                sys.stdout.write(json.dumps(response, ensure_ascii=False) + "\n")
                sys.stdout.flush()


def main() -> None:
    parser = argparse.ArgumentParser(description="Output Shelf MCP Server")
    parser.add_argument("--data-dir", required=True, help="Persistent plugin data directory")
    parser.add_argument("--plugin-root", required=True, help="Plugin root directory")
    args = parser.parse_args()

    server = OutputShelfServer(
        data_dir=Path(args.data_dir),
        plugin_root=Path(args.plugin_root),
    )
    server.run_stdio()


if __name__ == "__main__":
    main()
