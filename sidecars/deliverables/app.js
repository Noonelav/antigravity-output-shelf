(() => {
  const rawSearch =
    (typeof window.__ANTIGRAVITY_SIDECAR_SEARCH__ === 'string' &&
      window.__ANTIGRAVITY_SIDECAR_SEARCH__) ||
    location.search;
  const urlParams = new URLSearchParams(rawSearch);

  const currentConvId = () =>
    window.sidecar?.conversationId || urlParams.get('conversationId') || '';

  // Sync light/dark data-theme from host-injected --background token
  function syncScheme() {
    const probe = document.createElement('span');
    probe.style.cssText =
      'position:absolute;visibility:hidden;color:var(--background,#141416)';
    document.documentElement.appendChild(probe);
    const c = getComputedStyle(probe).color;
    probe.remove();
    const nums = (c.match(/[\d.]+/g) || []).map(Number);
    if (nums.length < 3) return;
    const scale = c.startsWith('color(') ? 1 : 255;
    const [r, g, b] = nums.slice(0, 3).map((v) => v / scale);
    const lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    const theme = lum < 0.5 ? 'dark' : 'light';
    if (document.documentElement.dataset.theme !== theme) {
      document.documentElement.dataset.theme = theme;
    }
  }
  syncScheme();
  new MutationObserver(() => syncScheme()).observe(document.documentElement, {
    attributes: true,
    attributeFilter: ['style'],
  });

  // Monochrome icons matching Antigravity's Overview icon language
  const ICONS = {
    doc: `<svg class="svg-icon" width="15" height="15" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"><path d="M4 2.2h5.2L12.5 5.5v8.3a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V3.2a1 1 0 0 1 1-1Z"/><path d="M9 2.2V5.6h3.5"/><path d="M5.4 8.4h5.2M5.4 11h3.6"/></svg>`,
    img: `<svg class="svg-icon" width="15" height="15" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"><rect x="2.2" y="2.8" width="11.6" height="10.4" rx="1.6"/><circle cx="5.6" cy="6.2" r="1.1"/><path d="M3 11.8l3.1-3 2.3 2.1 2-2 2.8 2.9"/></svg>`,
    copy: `<svg class="svg-icon" width="13.5" height="13.5" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"><rect x="5.5" y="5.5" width="8" height="8" rx="1.4"/><path d="M10.5 5.5V3.8A1.3 1.3 0 0 0 9.2 2.5H3.8A1.3 1.3 0 0 0 2.5 3.8v5.4a1.3 1.3 0 0 0 1.3 1.3h1.7"/></svg>`,
    folder: `<svg class="svg-icon" width="13.5" height="13.5" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"><path d="M2 4.4A1.3 1.3 0 0 1 3.3 3.1h2.8l1.3 1.4h5.3A1.3 1.3 0 0 1 14 5.8v5.8a1.3 1.3 0 0 1-1.3 1.3H3.3A1.3 1.3 0 0 1 2 11.6V4.4Z"/></svg>`,
    eye: `<svg class="svg-icon" width="13.5" height="13.5" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"><path d="M1.8 8s2.3-4 6.2-4 6.2 4 6.2 4-2.3 4-6.2 4-6.2-4-6.2-4Z"/><circle cx="8" cy="8" r="1.6"/></svg>`,
    download: `<svg class="svg-icon" width="13.5" height="13.5" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"><path d="M8 2.5v7.6m0 0-2.7-2.7M8 10.1l2.7-2.7M3 13h10"/></svg>`,
    close: `<svg class="svg-icon" width="12.5" height="12.5" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"><path d="M4.2 4.2l7.6 7.6M11.8 4.2l-7.6 7.6"/></svg>`,
    floatTray: `<svg class="svg-icon" width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="2.5" width="12" height="11" rx="2"/><rect x="7.5" y="4.8" width="4.5" height="3.5" rx="0.8"/></svg>`,
    sliders: `<svg class="svg-icon" width="13.5" height="13.5" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round"><path d="M2.5 4.5h11M2.5 8h11M2.5 11.5h11"/><circle cx="5.5" cy="4.5" r="1.3" fill="var(--os-bg)"/><circle cx="10.5" cy="8" r="1.3" fill="var(--os-bg)"/><circle cx="7" cy="11.5" r="1.3" fill="var(--os-bg)"/></svg>`,
  };

  let snap = {
    conversationId: currentConvId() || null,
    items: [],
    conversations: [],
    settings: { auto_tray: false, auto_mirror_downloads: false },
    trayRunning: false,
    traySupported: true,
    rev: '',
  };
  let activeTab = 'current'; // 'current' | 'all'
  let showSettings = false;
  let confirmClear = false;
  let copiedItemId = null;
  let copiedTimer = null;
  let toastText = '';
  let toastError = false;
  let toastTimer = null;

  const esc = (s) =>
    String(s ?? '').replace(/[&<>"']/g, (c) => ({
      '&': '&amp;',
      '<': '&lt;',
      '>': '&gt;',
      '"': '&quot;',
      "'": '&#39;',
    }[c]));

  function formatBytes(bytes) {
    if (!Number.isFinite(bytes) || bytes < 0) return '0 B';
    if (bytes < 1024) return `${bytes} B`;
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  function formatTime(iso) {
    const ts = Date.parse(iso);
    if (Number.isNaN(ts)) return '';
    const diff = Math.floor((Date.now() - ts) / 1000);
    if (diff < 45) return '刚刚';
    if (diff < 3600) return `${Math.max(1, Math.floor(diff / 60))}分钟前`;
    if (diff < 86400) return `${Math.floor(diff / 3600)}小时前`;
    const d = new Date(ts);
    const pad = (v) => String(v).padStart(2, '0');
    return `${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
  }

  function extInfo(filename) {
    const dot = filename.lastIndexOf('.');
    const ext = dot >= 0 ? filename.slice(dot + 1).toLowerCase() : '';
    const isImage = ['png', 'jpg', 'jpeg', 'webp', 'gif', 'svg'].includes(ext);
    const previewable =
      isImage ||
      ['md', 'markdown', 'txt', 'json', 'csv', 'html', 'py', 'ts', 'js', 'css', 'yaml', 'yml', 'sql'].includes(ext);
    return {
      label: (ext || 'FILE').toUpperCase().slice(0, 6),
      isImage,
      previewable,
    };
  }

  function showToast(msg, isError = false) {
    toastText = msg;
    toastError = isError;
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      toastText = '';
      render();
    }, 2200);
    render();
  }

  async function sidecarFetch(path, init) {
    const f = window.sidecar?.fetch
      ? window.sidecar.fetch.bind(window.sidecar)
      : fetch;
    return f(path, init);
  }

  async function pollShelf(background = false) {
    const conv = currentConvId();
    const qs = conv ? `?conversationId=${encodeURIComponent(conv)}` : '';
    const headers = background ? { 'X-Sidecar-Background-Poll': '1' } : {};
    try {
      const res = await sidecarFetch(`/api/shelf${qs}`, { method: 'GET', headers });
      if (!res.ok) return;
      const next = await res.json();
      const changed =
        next.rev !== snap.rev ||
        next.conversationId !== snap.conversationId ||
        next.trayRunning !== snap.trayRunning;
      snap = next;
      if (changed || !document.getElementById('root')?.hasChildNodes()) {
        render();
      }
    } catch {}
  }

  async function callAction(payload) {
    const conv = currentConvId();
    try {
      const res = await sidecarFetch('/api/action', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ ...payload, conversationId: conv }),
      });
      const data = await res.json();
      if (data.snapshot) snap = data.snapshot;
      if (!data.ok && data.error) {
        showToast(data.error, true);
        return data;
      }
      if (payload.action === 'copy' && payload.id) {
        copiedItemId = payload.id;
        if (copiedTimer) clearTimeout(copiedTimer);
        copiedTimer = setTimeout(() => {
          copiedItemId = null;
          render();
        }, 1800);
      } else if (data.message) {
        showToast(data.message, false);
      }
      render();
      return data;
    } catch (err) {
      showToast(err instanceof Error ? err.message : String(err), true);
      return { ok: false };
    }
  }

  function openPreview(filePath) {
    if (window.sidecar?.ui?.toggleAuxPane) {
      const uri = 'file://' + encodeURI(filePath).replace(/#/g, '%23');
      window.sidecar.ui.toggleAuxPane({ tabType: 'fileView', uri });
    }
  }

  function currentItems() {
    const conv = currentConvId() || snap.conversationId;
    if (!conv) return snap.items;
    return snap.items.filter((i) => (i.conversation_id || '_default') === conv);
  }

  function renderRow(item) {
    const info = extInfo(item.filename);
    const missing = item.exists === false;
    const isCopied = copiedItemId === item.id;
    let metaCls = 'row-meta';
    let metaTxt = [info.label, formatBytes(item.size_bytes), formatTime(item.created_at)]
      .filter(Boolean)
      .join(' · ');
    if (missing) {
      metaCls = 'row-meta is-missing-txt';
      metaTxt = '文件已缺失';
    } else if (isCopied) {
      metaCls = 'row-meta is-copied';
      metaTxt = '已复制 · 去微信 / 飞书按 ⌘V 粘贴';
    }

    const previewBtn =
      info.previewable && !missing && window.sidecar?.ui?.toggleAuxPane
        ? `<button class="act-btn" data-act="preview" data-path="${esc(item.stored_path)}" title="预览">${ICONS.eye}</button>`
        : '';

    return `<div class="row ${missing ? 'is-missing' : ''}" data-open-id="${esc(item.id)}" title="${esc(item.filename)}">
      <span class="doc-icon">${info.isImage ? ICONS.img : ICONS.doc}</span>
      <div class="row-body">
        <div class="row-name">${esc(item.filename)}</div>
        <div class="${metaCls}">${esc(metaTxt)}</div>
      </div>
      <div class="row-actions">
        <button class="act-btn" data-act="copy" data-id="${esc(item.id)}" ${missing ? 'disabled' : ''} title="复制文件 (⌘V 粘贴)">${ICONS.copy}</button>
        <button class="act-btn" data-act="reveal" data-id="${esc(item.id)}" ${missing ? 'disabled' : ''} title="在访达中显示">${ICONS.folder}</button>
        <button class="act-btn" data-act="download" data-id="${esc(item.id)}" ${missing ? 'disabled' : ''} title="另存到下载">${ICONS.download}</button>
        ${previewBtn}
        <button class="act-btn danger" data-act="delete" data-id="${esc(item.id)}" title="移除">${ICONS.close}</button>
      </div>
    </div>`;
  }

  function render() {
    const root = document.getElementById('root');
    if (!root) return;

    const conv = currentConvId() || snap.conversationId;
    const curItems = currentItems();
    const allItems = snap.items;
    const effectiveTab = !conv ? 'all' : activeTab;

    let listHtml = '';
    if (effectiveTab === 'current') {
      listHtml =
        curItems.length === 0
          ? `<div class="empty">当前对话暂无交付物</div>`
          : curItems.map(renderRow).join('');
    } else if (allItems.length === 0) {
      listHtml = `<div class="empty">暂无交付物</div>`;
    } else {
      const canJump = Boolean(window.sidecar?.ui?.toggleConversation);
      const grouped = new Map();
      for (const item of allItems) {
        const cid = item.conversation_id || '_default';
        if (!grouped.has(cid)) {
          grouped.set(cid, { title: item.task_title || cid.slice(0, 8), items: [] });
        }
        grouped.get(cid).items.push(item);
      }
      listHtml = [...grouped.entries()]
        .map(([cid, g]) => {
          const jumpBtn =
            canJump && cid !== '_default' && cid !== conv
              ? `<button class="group-jump" data-jump="${esc(cid)}">切换对话</button>`
              : '';
          return `<div class="group-header">
            <span class="group-left">
              <span class="group-title">${esc(g.title)}</span>
              <span class="count-badge">${g.items.length}</span>
            </span>
            ${jumpBtn}
          </div>${g.items.map(renderRow).join('')}`;
        })
        .join('');
    }

    const scopeItems = effectiveTab === 'current' ? curItems : allItems;

    root.innerHTML = `
      <header class="header">
        <div class="tabs">
          ${
            conv
              ? `<button class="tab-btn ${effectiveTab === 'current' ? 'is-active' : ''}" data-tab="current">
                  <span>当前对话</span>
                  <span class="count-badge">${curItems.length}</span>
                </button>`
              : ''
          }
          <button class="tab-btn ${effectiveTab === 'all' ? 'is-active' : ''}" data-tab="all">
            <span>全部</span>
            <span class="count-badge">${allItems.length}</span>
          </button>
        </div>
        <div class="header-actions">
          ${
            snap.traySupported
              ? `<button class="icon-btn ${snap.trayRunning ? 'is-on' : ''}" id="btn-tray" title="${snap.trayRunning ? '关闭原生拖放浮窗' : '呼出原生拖放浮窗（鼠标直接拖到其他 App）'}">
                  ${ICONS.floatTray}
                  ${snap.trayRunning ? '<span class="dot"></span>' : ''}
                </button>`
              : ''
          }
          <button class="icon-btn" id="btn-folder" title="打开交付物目录">${ICONS.folder}</button>
          <button class="icon-btn ${showSettings ? 'is-on' : ''}" id="btn-settings" title="偏好设置">${ICONS.sliders}</button>
        </div>
      </header>

      ${
        showSettings
          ? `<div class="settings-box">
              <label class="setting-item">
                <input type="checkbox" id="chk-auto-tray" ${snap.settings.auto_tray ? 'checked' : ''} />
                <span>新交付物自动弹出拖放浮窗</span>
              </label>
              <label class="setting-item">
                <input type="checkbox" id="chk-auto-dl" ${snap.settings.auto_mirror_downloads ? 'checked' : ''} />
                <span>同时备份到「下载/Antigravity输出」</span>
              </label>
              ${
                scopeItems.some((i) => !i.pinned)
                  ? `<div class="setting-footer">
                      <button class="text-btn ${confirmClear ? 'is-danger' : ''}" id="btn-clear">
                        ${confirmClear ? '再次点击确认清空' : '清空当前列表'}
                      </button>
                    </div>`
                  : ''
              }
            </div>`
          : ''
      }

      ${toastText ? `<div class="toast ${toastError ? 'is-error' : ''}">${esc(toastText)}</div>` : ''}

      <main class="list">${listHtml}</main>
    `;

    bindEvents(effectiveTab, conv);
  }

  function bindEvents(effectiveTab, conv) {
    document.querySelectorAll('[data-tab]').forEach((btn) => {
      btn.addEventListener('click', () => {
        activeTab = btn.dataset.tab;
        confirmClear = false;
        render();
      });
    });

    document.getElementById('btn-tray')?.addEventListener('click', () => {
      callAction({ action: 'toggle_tray', conversationId: effectiveTab === 'current' ? conv : 'all' });
    });

    document.getElementById('btn-folder')?.addEventListener('click', () => {
      callAction({ action: 'open_folder' });
    });

    document.getElementById('btn-settings')?.addEventListener('click', () => {
      showSettings = !showSettings;
      confirmClear = false;
      render();
    });

    document.getElementById('chk-auto-tray')?.addEventListener('change', (e) => {
      callAction({ action: 'update_settings', auto_tray: e.target.checked });
    });

    document.getElementById('chk-auto-dl')?.addEventListener('change', (e) => {
      callAction({ action: 'update_settings', auto_mirror_downloads: e.target.checked });
    });

    document.getElementById('btn-clear')?.addEventListener('click', () => {
      if (!confirmClear) {
        confirmClear = true;
        render();
        setTimeout(() => {
          if (confirmClear) {
            confirmClear = false;
            render();
          }
        }, 2800);
        return;
      }
      confirmClear = false;
      callAction({
        action: 'clear_scope',
        scope: effectiveTab === 'current' && conv ? conv : 'all',
      });
    });

    document.querySelectorAll('[data-jump]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const target = btn.dataset.jump;
        if (target && window.sidecar?.ui?.toggleConversation) {
          window.sidecar.ui.toggleConversation(target);
        }
      });
    });

    document.querySelectorAll('.row[data-open-id]').forEach((row) => {
      row.addEventListener('dblclick', (e) => {
        if (e.target.closest('button')) return;
        const id = row.dataset.openId;
        if (id) callAction({ action: 'open', id });
      });
    });

    document.querySelectorAll('[data-act]').forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        const act = btn.dataset.act;
        const id = btn.dataset.id;
        const path = btn.dataset.path;
        if (act === 'preview' && path) {
          openPreview(path);
        } else if (act && id) {
          callAction({ action: act, id });
        }
      });
    });
  }

  pollShelf(false);
  setInterval(() => {
    if (!document.hidden) pollShelf(true);
  }, 1500);
})();
