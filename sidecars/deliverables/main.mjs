import { execFileSync, spawn } from 'node:child_process';
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  readFileSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { homedir } from 'node:os';
import { basename, dirname, extname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { SidecarApp, Response } from 'sidecar_sdk';

const __dirname = dirname(fileURLToPath(import.meta.url));
const PLUGIN_ROOT = resolve(__dirname, '../..');
const APP_DATA_DIR =
  process.env.ANTIGRAVITY_APP_DATA_DIR ||
  join(homedir(), '.gemini', 'antigravity');
const DATA_DIR =
  process.env.OUTPUT_SHELF_DATA_DIR ||
  join(APP_DATA_DIR, 'plugin_data', 'output-shelf');
const FILES_DIR = join(DATA_DIR, 'files');
const MANIFEST_PATH = join(DATA_DIR, 'manifest.json');
const PID_PATH = join(DATA_DIR, 'tray.pid');
const TRAY_BINARY = join(PLUGIN_ROOT, 'bin', 'OutputShelfTray');

mkdirSync(FILES_DIR, { recursive: true });

function defaultManifest() {
  return {
    items: [],
    settings: {
      auto_tray: false,
      auto_mirror_downloads: false,
    },
    active_conversation_id: null,
  };
}

function loadManifest() {
  if (!existsSync(MANIFEST_PATH)) return defaultManifest();
  try {
    const raw = JSON.parse(readFileSync(MANIFEST_PATH, 'utf8'));
    if (!raw || typeof raw !== 'object') return defaultManifest();
    const items = Array.isArray(raw.items) ? raw.items : [];
    const s = raw.settings && typeof raw.settings === 'object' ? raw.settings : {};
    return {
      items,
      settings: {
        auto_tray: Boolean(s.auto_tray ?? false),
        auto_mirror_downloads: Boolean(s.auto_mirror_downloads ?? false),
      },
      active_conversation_id:
        typeof raw.active_conversation_id === 'string'
          ? raw.active_conversation_id
          : null,
    };
  } catch {
    return defaultManifest();
  }
}

function saveManifest(manifest) {
  mkdirSync(DATA_DIR, { recursive: true });
  const tmp = join(DATA_DIR, 'manifest.json.tmp');
  writeFileSync(tmp, JSON.stringify(manifest, null, 2), 'utf8');
  renameSync(tmp, MANIFEST_PATH);
}

function getTrayPid() {
  if (!existsSync(PID_PATH)) return null;
  try {
    const pid = Number(readFileSync(PID_PATH, 'utf8').trim());
    if (!Number.isInteger(pid) || pid <= 1) return null;
    process.kill(pid, 0);
    return pid;
  } catch {
    return null;
  }
}

function isTrayRunning() {
  return getTrayPid() !== null;
}

function signalTrayReload() {
  const pid = getTrayPid();
  if (!pid) return false;
  try {
    process.kill(pid, 'SIGUSR1');
    return true;
  } catch {
    return false;
  }
}

function showTray() {
  if (process.platform !== 'darwin' || !existsSync(TRAY_BINARY)) return false;
  if (signalTrayReload()) return true;
  try {
    const child = spawn(TRAY_BINARY, ['--data-dir', DATA_DIR], {
      detached: true,
      stdio: 'ignore',
    });
    child.unref();
    return true;
  } catch {
    return false;
  }
}

function hideTray() {
  const pid = getTrayPid();
  if (!pid) return false;
  try {
    process.kill(pid, 'SIGTERM');
    return true;
  } catch {
    return false;
  }
}

function enrichAndSortItems(rawItems) {
  return rawItems
    .map((item) => {
      const stored = typeof item.stored_path === 'string' ? item.stored_path : '';
      let exists = false;
      try {
        exists = Boolean(stored && statSync(stored).isFile());
      } catch {
        exists = false;
      }
      const cid = item.conversation_id || '_default';
      const taskTitle =
        item.task_title || (cid === '_default' ? '默认交付物' : cid.slice(0, 8));
      return {
        ...item,
        conversation_id: cid,
        task_title: taskTitle,
        exists,
      };
    })
    .sort((a, b) => {
      const pa = a.pinned ? 1 : 0;
      const pb = b.pinned ? 1 : 0;
      if (pa !== pb) return pb - pa;
      return String(b.created_at || '').localeCompare(String(a.created_at || ''));
    });
}

function buildConversations(items) {
  const map = new Map();
  for (const item of items) {
    const cid = item.conversation_id || '_default';
    const createdAt = String(item.created_at || '');
    const existing = map.get(cid);
    if (!existing) {
      map.set(cid, {
        id: cid,
        title: item.task_title || cid.slice(0, 8),
        count: 1,
        latest_at: createdAt,
      });
    } else {
      existing.count += 1;
      if (createdAt >= existing.latest_at) {
        existing.latest_at = createdAt;
        if (item.task_title) existing.title = item.task_title;
      }
    }
  }
  return [...map.values()].sort((a, b) => b.latest_at.localeCompare(a.latest_at));
}

function buildSnapshot(currentConversationId) {
  const manifest = loadManifest();
  const items = enrichAndSortItems(manifest.items);
  const conversations = buildConversations(items);
  let mtimeMs = 0;
  try {
    mtimeMs = statSync(MANIFEST_PATH).mtimeMs;
  } catch {}
  return {
    conversationId: currentConversationId || null,
    items,
    conversations,
    activeConversationId: manifest.active_conversation_id,
    settings: manifest.settings,
    trayRunning: isTrayRunning(),
    traySupported: process.platform === 'darwin' && existsSync(TRAY_BINARY),
    filesDir: FILES_DIR,
    rev: `${Math.floor(mtimeMs)}:${items.length}:${isTrayRunning() ? 1 : 0}`,
  };
}

function findItem(manifest, id) {
  return manifest.items.find((it) => it.id === id) || null;
}

function copyFileToDownloads(storedPath) {
  const downloadsDir = join(homedir(), 'Downloads');
  mkdirSync(downloadsDir, { recursive: true });
  const name = basename(storedPath);
  const ext = extname(name);
  const base = ext ? name.slice(0, -ext.length) : name;
  let dest = join(downloadsDir, name);
  let idx = 1;
  while (existsSync(dest)) {
    dest = join(downloadsDir, `${base} (${idx})${ext}`);
    idx += 1;
  }
  copyFileSync(storedPath, dest);
  return dest;
}

function runDetached(cmd, args) {
  const child = spawn(cmd, args, { detached: true, stdio: 'ignore' });
  child.unref();
}

function handleAction(payload = {}) {
  const action = String(payload.action || '');
  const id = typeof payload.id === 'string' ? payload.id : '';
  const convId = typeof payload.conversationId === 'string' ? payload.conversationId : '';
  const manifest = loadManifest();

  if (action === 'copy') {
    const item = findItem(manifest, id);
    if (!item || !existsSync(item.stored_path)) {
      return { ok: false, error: '文件不存在' };
    }
    if (process.platform === 'darwin') {
      execFileSync('osascript', [
        '-e', 'on run argv',
        '-e', 'set the clipboard to (POSIX file (item 1 of argv))',
        '-e', 'end run',
        '--',
        item.stored_path,
      ]);
    }
    return { ok: true, message: '已复制 · ⌘V 粘贴' };
  }

  if (action === 'reveal') {
    const item = findItem(manifest, id);
    if (!item || !existsSync(item.stored_path)) {
      return { ok: false, error: '文件不存在' };
    }
    runDetached('open', ['-R', item.stored_path]);
    return { ok: true };
  }

  if (action === 'open') {
    const item = findItem(manifest, id);
    if (!item || !existsSync(item.stored_path)) {
      return { ok: false, error: '文件不存在' };
    }
    runDetached('open', [item.stored_path]);
    return { ok: true };
  }

  if (action === 'open_folder') {
    mkdirSync(FILES_DIR, { recursive: true });
    runDetached('open', [FILES_DIR]);
    return { ok: true };
  }

  if (action === 'download') {
    const item = findItem(manifest, id);
    if (!item || !existsSync(item.stored_path)) {
      return { ok: false, error: '文件不存在' };
    }
    const dest = copyFileToDownloads(item.stored_path);
    return { ok: true, message: `已存至下载：${basename(dest)}` };
  }

  if (action === 'toggle_tray') {
    if (convId) {
      manifest.active_conversation_id = convId;
      saveManifest(manifest);
    }
    if (isTrayRunning()) {
      hideTray();
      return { ok: true, trayRunning: false, message: '浮窗已关闭' };
    }
    const started = showTray();
    return {
      ok: started,
      trayRunning: started,
      message: started ? '已呼出拖放浮窗' : '无法启动浮窗',
    };
  }

  if (action === 'toggle_pin') {
    const item = findItem(manifest, id);
    if (!item) return { ok: false, error: '未找到文件' };
    item.pinned = !Boolean(item.pinned);
    saveManifest(manifest);
    if (isTrayRunning()) signalTrayReload();
    return { ok: true };
  }

  if (action === 'delete') {
    const kept = [];
    for (const item of manifest.items) {
      if (item.id === id) {
        const parentDir = dirname(String(item.stored_path || ''));
        if (parentDir.startsWith(FILES_DIR + '/')) {
          try {
            rmSync(parentDir, { recursive: true, force: true });
          } catch {}
        }
      } else {
        kept.push(item);
      }
    }
    manifest.items = kept;
    saveManifest(manifest);
    if (isTrayRunning()) signalTrayReload();
    return { ok: true };
  }

  if (action === 'clear_scope') {
    const scope = typeof payload.scope === 'string' ? payload.scope : 'all';
    const kept = [];
    for (const item of manifest.items) {
      const itemCid = item.conversation_id || '_default';
      const inScope = scope === 'all' || itemCid === scope;
      if (item.pinned || !inScope) {
        kept.push(item);
      } else {
        const parentDir = dirname(String(item.stored_path || ''));
        if (parentDir.startsWith(FILES_DIR + '/')) {
          try {
            rmSync(parentDir, { recursive: true, force: true });
          } catch {}
        }
      }
    }
    manifest.items = kept;
    saveManifest(manifest);
    if (isTrayRunning()) signalTrayReload();
    return { ok: true };
  }

  if (action === 'update_settings') {
    if (typeof payload.auto_tray === 'boolean') {
      manifest.settings.auto_tray = payload.auto_tray;
    }
    if (typeof payload.auto_mirror_downloads === 'boolean') {
      manifest.settings.auto_mirror_downloads = payload.auto_mirror_downloads;
    }
    saveManifest(manifest);
    return { ok: true };
  }

  return { ok: false, error: `未知操作: ${action}` };
}

// ---------------------------------------------------------------------------
// Official Antigravity SidecarApp Routes
// ---------------------------------------------------------------------------

const app = new SidecarApp();

app.page('/', () => readFileSync(join(__dirname, 'index.html'), 'utf8'));

app.api(
  '/styles.css',
  () => new Response(readFileSync(join(__dirname, 'styles.css'), 'utf8'), { contentType: 'text/css' }),
  'GET',
);

app.api(
  '/app.js',
  () => new Response(readFileSync(join(__dirname, 'app.js'), 'utf8'), { contentType: 'application/javascript' }),
  'GET',
);

app.api(
  '/api/shelf',
  (data) => {
    const conv = data?.conversationId || app.config?.conversationId || '';
    return buildSnapshot(conv);
  },
  'GET',
);

app.api(
  '/api/action',
  (data) => {
    const conv = data?.conversationId || app.config?.conversationId || '';
    try {
      const res = handleAction(data || {});
      return { ...res, snapshot: buildSnapshot(conv) };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : String(err),
        snapshot: buildSnapshot(conv),
      };
    }
  },
  'POST',
);

app.run();
