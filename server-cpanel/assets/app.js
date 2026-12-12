(() => {
  const API = 'api.php?route=';
  const TOKEN_KEY = 'khs_save_token';
  const USER_KEY = 'khs_save_user';
  const THEME_KEY = 'khs_save_theme';

  let state = {
    token: localStorage.getItem(TOKEN_KEY) || '',
    username: localStorage.getItem(USER_KEY) || '',
    isAdmin: false,
    showAdmin: false,
    authMode: 'login',
    selectedColSyncId: 'ALL',
    viewMode: 'grid',
    newestFirst: true,
    search: '',
    newColColor: 'mint',
    collections: [],
    items: [],
    lastSyncAt: 0,
  };

  const $ = (id) => document.getElementById(id);

  function showToast(msg) {
    const el = $('toast');
    el.textContent = msg;
    el.classList.remove('hidden');
    clearTimeout(showToast._t);
    showToast._t = setTimeout(() => el.classList.add('hidden'), 2600);
  }

  function uuid() {
    if (crypto.randomUUID) return crypto.randomUUID();
    return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
      const r = (Math.random() * 16) | 0;
      return (c === 'x' ? r : (r & 0x3) | 0x8).toString(16);
    });
  }

  async function api(route, method = 'GET', body = null) {
    const headers = { 'Content-Type': 'application/json' };
    if (state.token) {
      headers['Authorization'] = 'Bearer ' + state.token;
      headers['X-Auth-Token'] = state.token;
    }
    const res = await fetch(API + route, {
      method,
      headers,
      body: body ? JSON.stringify(body) : null,
    });
    const data = await res.json().catch(() => ({ ok: false, error: 'پاسخ نامعتبر از سرور' }));
    if (res.status === 401 && route !== 'login') {
      logoutLocal();
      throw new Error(data.error || 'نشست منقضی شد');
    }
    if (!res.ok || !data.ok) {
      throw new Error(data.error || 'خطای ارتباط با سرور');
    }
    return data;
  }

  function applyTheme(theme) {
    if (theme === 'dark') {
      document.documentElement.setAttribute('data-theme', 'dark');
    } else {
      document.documentElement.removeAttribute('data-theme');
    }
    localStorage.setItem(THEME_KEY, theme);
  }

  function parseShareLink(raw) {
    const trimmed = raw.trim();
    try {
      const u = new URL(trimmed);
      const host = u.hostname.toLowerCase();
      if (host.includes('youtu.be')) {
        const id = u.pathname.replace(/^\/+/, '').split('/')[0];
        return { canonicalUrl: `https://www.youtube.com/watch?v=${id}`, shortcode: id, postType: 'YOUTUBE', isVideo: true };
      }
      if (host.includes('youtube.com')) {
        if (u.pathname.startsWith('/shorts/')) {
          const id = u.pathname.split('/')[2] || null;
          return { canonicalUrl: `https://www.youtube.com/shorts/${id}`, shortcode: id, postType: 'YOUTUBE_SHORT', isVideo: true };
        }
        const id = u.searchParams.get('v');
        if (id) return { canonicalUrl: `https://www.youtube.com/watch?v=${id}`, shortcode: id, postType: 'YOUTUBE', isVideo: true };
        return { canonicalUrl: trimmed, shortcode: null, postType: 'YOUTUBE', isVideo: true };
      }
      if (host.includes('x.com') || host.includes('twitter.com') || host.includes('vxtwitter.com') || host.includes('fxtwitter.com') || host.includes('fixupx.com')) {
        const xm = u.pathname.match(/^\/(?:([^/]+)\/)?(?:web\/)?status(?:es)?\/(\d{5,22})/i);
        if (xm) {
          const userPart = xm[1] && xm[1].toLowerCase() !== 'i' ? xm[1] : 'i';
          const id = xm[2];
          return { canonicalUrl: `https://x.com/${userPart}/status/${id}`, shortcode: id, postType: 'X_POST', isVideo: true };
        }
        return { canonicalUrl: trimmed.split('?')[0], shortcode: null, postType: 'X_POST', isVideo: true };
      }
      if (host.includes('instagram.com') || host.includes('instagr.am')) {
        const m = u.pathname.match(/\/(reel|reels|p|tv|stories)\/([A-Za-z0-9_-]+)/i);
        if (m) {
          const kind = m[1].toLowerCase();
          const code = m[2];
          const type = kind.startsWith('reel') ? 'REEL' : kind === 'p' ? 'POST' : kind === 'tv' ? 'TV' : 'STORY';
          const norm = kind.startsWith('reel') ? 'reel' : kind;
          return { canonicalUrl: `https://www.instagram.com/${norm}/${code}/`, shortcode: code, postType: type, isVideo: type !== 'POST' };
        }
      }
    } catch (_) {}
    return { canonicalUrl: trimmed, shortcode: null, postType: 'LINK', isVideo: false };
  }

  function logoutLocal() {
    state.token = '';
    state.username = '';
    state.isAdmin = false;
    state.showAdmin = false;
    state.collections = [];
    state.items = [];
    localStorage.removeItem(TOKEN_KEY);
    localStorage.removeItem(USER_KEY);
    $('btn-admin-stats').classList.add('hidden');
    $('admin-panel').classList.add('hidden');
    $('vault-workspace').classList.remove('hidden');
    $('app-view').classList.add('hidden');
    $('auth-view').classList.remove('hidden');
  }

  function showApp() {
    $('auth-view').classList.add('hidden');
    $('app-view').classList.remove('hidden');
    $('user-pill').textContent = '@' + state.username;
    checkAdminStatus();
  }

  async function checkAdminStatus() {
    try {
      const me = await api('me', 'GET');
      state.isAdmin = !!(me.user && me.user.isAdmin);
      $('btn-admin-stats').classList.toggle('hidden', !state.isAdmin);
    } catch (_) {
      state.isAdmin = false;
      $('btn-admin-stats').classList.add('hidden');
    }
  }

  async function loadAdminStats() {
    if (!state.isAdmin) return;
    $('btn-refresh-admin').disabled = true;
    try {
      const data = await api('admin_stats', 'GET');
      renderAdminStats(data);
    } catch (e) {
      showToast(e.message);
    } finally {
      $('btn-refresh-admin').disabled = false;
    }
  }

  function summarizeUa(ua) {
    if (!ua) return 'نامشخص';
    const parts = [];
    if (/Android/i.test(ua)) parts.push('Android');
    else if (/iPhone|iPad|iOS/i.test(ua)) parts.push('iOS');
    else if (/Windows NT/i.test(ua)) parts.push('Windows');
    else if (/Mac OS X/i.test(ua)) parts.push('macOS');
    else if (/Linux/i.test(ua)) parts.push('Linux');

    if (/Edg\//i.test(ua)) parts.push('Edge');
    else if (/Chrome\//i.test(ua)) parts.push('Chrome');
    else if (/Firefox\//i.test(ua)) parts.push('Firefox');
    else if (/Safari\//i.test(ua)) parts.push('Safari');

    return parts.length ? parts.join(' • ') : ua.slice(0, 40);
  }

  function renderAdminStats(data) {
    const v = data.visits || {};
    const d = data.downloads || {};
    const a = data.accounts || {};

    $('admin-summary-grid').innerHTML = `
      <div class="khs-card admin-stat-card col-dark">
        <span class="admin-stat-lbl">بازدید کل سایت</span>
        <div class="admin-stat-num">${v.total ?? 0}</div>
        <div class="admin-stat-sub">یکتا: ${v.uniqueVisitors ?? 0} • ۲۴ ساعت اخیر: ${v.last24h ?? 0}</div>
      </div>
      <div class="khs-card admin-stat-card col-mint">
        <span class="admin-stat-lbl">مجموع دانلود اپ‌ها</span>
        <div class="admin-stat-num">${d.total ?? 0}</div>
        <div class="admin-stat-sub">یکتا: ${d.uniqueDownloaders ?? 0} • ۲۴ ساعت اخیر: ${d.last24h ?? 0}</div>
      </div>
      <div class="khs-card admin-stat-card col-butter">
        <span class="admin-stat-lbl">کاربران ثبت‌نام‌شده</span>
        <div class="admin-stat-num">${a.totalUsers ?? 0}</div>
        <div class="admin-stat-sub">${a.totalCollections ?? 0} کالکشن • ${a.totalItems ?? 0} لینک سینک‌شده</div>
      </div>
    `;

    const colorCycle = ['col-mint', 'col-sky', 'col-lilac', 'col-butter'];
    const pGrid = $('admin-platforms-grid');
    pGrid.innerHTML = '';
    (d.byPlatform || []).forEach((p, idx) => {
      const cls = colorCycle[idx % colorCycle.length];
      const verTags = (p.versions || []).map((vr) => `<span class="khs-badge">v${escapeHtml(vr.version || '?')}: ${vr.count}</span>`).join(' ');
      const lastTxt = p.lastDownloadAt ? new Date(p.lastDownloadAt).toLocaleString('fa-IR') : 'هنوز دانلود نشده';
      const card = document.createElement('div');
      card.className = `khs-card admin-plat-card ${cls}`;
      card.innerHTML = `
        <div class="item-top">
          <strong>${escapeHtml(p.label)}</strong>
          <span class="khs-badge">${p.available ? ('v' + escapeHtml(p.currentVersion || '1.0')) : 'به‌زودی'}</span>
        </div>
        <div class="admin-plat-num">${p.total}</div>
        <div class="admin-stat-sub">کاربران یکتا: ${p.uniqueCount}</div>
        <div class="admin-stat-sub" style="margin-top:4px">آخرین دانلود: ${escapeHtml(lastTxt)}</div>
        ${verTags ? `<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px">${verTags}</div>` : ''}
      `;
      pGrid.appendChild(card);
    });

    const tbody = $('admin-recent-body');
    const recent = d.recent || [];
    if (recent.length === 0) {
      tbody.innerHTML = '<tr><td colspan="4" style="text-align:center;color:var(--khs-muted);padding:20px">هنوز دانلودی ثبت نشده است.</td></tr>';
      return;
    }
    tbody.innerHTML = recent.map((r) => `
      <tr>
        <td><span class="khs-badge khs-badge--lime">${escapeHtml(r.platform.toUpperCase())}</span></td>
        <td class="ltr-input">v${escapeHtml(r.version || '-')}</td>
        <td>${escapeHtml(new Date(r.createdAt).toLocaleString('fa-IR'))}</td>
        <td class="ltr-input">${escapeHtml(summarizeUa(r.userAgent))}</td>
      </tr>
    `).join('');
  }

  async function syncNow(pushCols = [], pushItems = []) {
    $('btn-sync').disabled = true;
    $('sync-status-text').textContent = 'در حال همگام‌سازی...';
    try {
      const data = await api('sync', 'POST', {
        lastSyncAt: 0,
        collections: pushCols,
        items: pushItems,
      });
      state.collections = (data.collections || []).filter((c) => !c.deletedAt);
      state.items = (data.items || []).filter((i) => !i.deletedAt);
      state.lastSyncAt = data.serverTime || Date.now();
      const timeStr = new Date().toLocaleTimeString('fa-IR', { hour: '2-digit', minute: '2-digit' });
      $('sync-status-text').textContent = `آخرین همگام‌سازی: ${timeStr}`;
      render();
    } catch (e) {
      $('sync-status-text').textContent = e.message;
      showToast(e.message);
    } finally {
      $('btn-sync').disabled = false;
    }
  }

  async function togglePinItem(item) {
    const now = Date.now();
    const isPinned = item.pinnedAt !== null && item.pinnedAt !== undefined && item.pinnedAt > 0;
    if (!isPinned) {
      const pinnedCount = state.items.filter((i) => i.pinnedAt && i.pinnedAt > 0).length;
      if (pinnedCount >= 3) {
        showToast('حداکثر ۳ پست می‌تواند همزمان پین شود. ابتدا یکی را بردارید.');
        return;
      }
      await syncNow([], [{ ...item, pinnedAt: now, updatedAt: now }]);
      showToast(`در بالای کالکشن‌ها پین شد (${pinnedCount + 1}/3)`);
    } else {
      await syncNow([], [{ ...item, pinnedAt: null, updatedAt: now }]);
      showToast('از پین‌شده‌ها برداشته شد');
    }
  }

  function formatFaDate(ms) {
    if (!ms) return '';
    try {
      return new Date(ms).toLocaleDateString('fa-IR', {
        year: 'numeric',
        month: 'short',
        day: 'numeric',
        hour: '2-digit',
        minute: '2-digit',
      });
    } catch (_) {
      return '';
    }
  }

  function render() {
    $('stat-items').textContent = state.items.length;
    $('stat-cols').textContent = state.collections.length;

    const colNameBySync = Object.fromEntries(state.collections.map((c) => [c.syncId, c.name]));

    // Render pinned items strip (max 3 above collections)
    const pinnedItems = state.items
      .filter((i) => i.pinnedAt && i.pinnedAt > 0)
      .sort((a, b) => (b.pinnedAt || 0) - (a.pinnedAt || 0))
      .slice(0, 3);
    const pinnedSection = $('pinned-section');
    const pinnedGrid = $('pinned-grid');
    if (pinnedItems.length > 0) {
      pinnedSection.classList.remove('hidden');
      $('pinned-count').textContent = pinnedItems.length;
      pinnedGrid.innerHTML = '';
      pinnedItems.forEach((item) => {
        const pCard = document.createElement('article');
        pCard.className = 'khs-card pinned-card';
        const title = item.title || (item.caption ? item.caption.slice(0, 64) : '') || item.authorUsername || item.canonicalUrl;
        const colName = colNameBySync[item.collectionSyncId] || 'عمومی';
        pCard.innerHTML = `
          <div class="pinned-card-top">
            <span class="khs-badge">${escapeHtml(colName)}</span>
            <button type="button" class="pinned-unpin-btn" title="برداشتن پین" data-unpin>×</button>
          </div>
          <a class="pinned-card-title" href="${escapeAttr(item.canonicalUrl)}" target="_blank" rel="noopener">${escapeHtml(title)}</a>
          <div class="pinned-card-meta">
            <span>${escapeHtml(item.postType || 'LINK')}</span>
            ${item.authorUsername ? `<span>• @${escapeHtml(item.authorUsername)}</span>` : ''}
          </div>
        `;
        pCard.querySelector('[data-unpin]').onclick = () => togglePinItem(item);
        pinnedGrid.appendChild(pCard);
      });
    } else {
      pinnedSection.classList.add('hidden');
      pinnedGrid.innerHTML = '';
    }

    // Render collections bar
    const grid = $('collections-grid');
    grid.innerHTML = '';

    const allChip = document.createElement('button');
    allChip.type = 'button';
    allChip.className = 'folder-chip col-dark' + (state.selectedColSyncId === 'ALL' ? ' selected' : '');
    allChip.innerHTML = `<span>همه ذخیره‌ها</span><span class="folder-count">${state.items.length}</span>`;
    allChip.onclick = () => { state.selectedColSyncId = 'ALL'; render(); };
    grid.appendChild(allChip);

    state.collections.forEach((col) => {
      const count = state.items.filter((i) => i.collectionSyncId === col.syncId).length;
      const chip = document.createElement('button');
      chip.type = 'button';
      chip.className = `folder-chip col-${col.colorKey || 'mint'}` + (state.selectedColSyncId === col.syncId ? ' selected' : '');
      chip.innerHTML = `<span>${escapeHtml(col.name)}</span><span class="folder-count">${count}</span>`;
      chip.onclick = () => { state.selectedColSyncId = col.syncId; render(); };
      grid.appendChild(chip);
    });

    // Active collection header & view controls
    const activeCol = state.collections.find((c) => c.syncId === state.selectedColSyncId);
    $('active-col-title').textContent = activeCol ? activeCol.name : 'همه ذخیره‌ها';
    $('btn-sort-order').textContent = state.newestFirst ? 'جدیدترین ↓' : 'قدیمی‌ترین ↑';
    const viewBtn = $('btn-view-mode');
    viewBtn.textContent = state.viewMode === 'timeline' ? 'نمایش شبکه‌ای' : 'نمایش تایم‌لاین';
    viewBtn.className = 'khs-button ' + (state.viewMode === 'timeline' ? 'khs-button--primary' : 'khs-button--outline');

    if (activeCol && !activeCol.isDefault) {
      $('btn-del-col').classList.remove('hidden');
    } else {
      $('btn-del-col').classList.add('hidden');
    }

    // Filter & chronologically sort items
    const q = state.search.trim().toLowerCase();
    const visible = state.items
      .filter((item) => {
        if (state.selectedColSyncId !== 'ALL' && item.collectionSyncId !== state.selectedColSyncId) return false;
        if (!q) return true;
        return (
          (item.title || '').toLowerCase().includes(q) ||
          (item.caption || '').toLowerCase().includes(q) ||
          (item.authorUsername || '').toLowerCase().includes(q) ||
          (item.canonicalUrl || '').toLowerCase().includes(q)
        );
      })
      .sort((a, b) => state.newestFirst
        ? (b.savedAt || 0) - (a.savedAt || 0)
        : (a.savedAt || 0) - (b.savedAt || 0)
      );

    const itemsGrid = $('items-grid');
    itemsGrid.className = state.viewMode === 'timeline' ? 'timeline-feed' : 'items-grid';
    itemsGrid.innerHTML = '';
    if (visible.length === 0) {
      $('empty-state').classList.remove('hidden');
      return;
    }
    $('empty-state').classList.add('hidden');

    visible.forEach((item) => {
      const card = document.createElement('article');
      const isTimeline = state.viewMode === 'timeline';
      const isPinned = !!(item.pinnedAt && item.pinnedAt > 0);
      card.className = 'khs-card item-card' + (isTimeline ? ' timeline-card' : '');
      const title = item.title || (item.caption ? item.caption.slice(0, isTimeline ? 110 : 72) : '') || item.authorUsername || item.canonicalUrl;
      const colName = colNameBySync[item.collectionSyncId] || 'عمومی';
      const isYt = item.postType === 'YOUTUBE' || item.postType === 'YOUTUBE_SHORT';
      const isX = item.postType === 'X_POST' || (item.canonicalUrl || '').includes('x.com/') || (item.canonicalUrl || '').includes('twitter.com/');
      const openLabel = isYt
        ? 'باز کردن در یوتیوب'
        : isX
          ? 'باز کردن در X (توییتر)'
          : item.canonicalUrl.includes('instagram')
            ? 'باز کردن در اینستاگرام'
            : 'باز کردن لینک';
      const dateStr = formatFaDate(item.savedAt);

      if (isTimeline) {
        card.innerHTML = `
          <div class="timeline-header">
            <div class="timeline-author-block">
              <strong>${item.authorUsername ? (isYt ? escapeHtml(item.authorUsername) : '@' + escapeHtml(item.authorUsername)) : escapeHtml(colName)}</strong>
              ${dateStr ? `<span class="timeline-date">${escapeHtml(dateStr)}</span>` : ''}
            </div>
            <div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap">
              <span class="khs-badge">${escapeHtml(colName)}</span>
              <span class="khs-badge khs-badge--lime">${escapeHtml(item.postType || 'LINK')}</span>
            </div>
          </div>
          ${item.title ? `<h3 class="item-title">${escapeHtml(item.title)}</h3>` : ''}
          ${item.caption ? `<p class="timeline-caption">${escapeHtml(item.caption)}</p>` : (!item.title ? `<h3 class="item-title">${escapeHtml(title)}</h3>` : '')}
          <div class="item-url">${escapeHtml(item.canonicalUrl)}</div>
          <div class="item-actions">
            <a class="khs-button khs-button--primary" href="${escapeAttr(item.canonicalUrl)}" target="_blank" rel="noopener">${openLabel}</a>
            <button type="button" class="khs-button ${isPinned ? 'khs-button--dark btn-pinned' : 'khs-button--outline'}" data-pin>${isPinned ? 'پین‌شده ★' : 'پین بالای کالکشن'}</button>
            <button type="button" class="khs-button khs-button--outline" data-copy>کپی</button>
            <button type="button" class="khs-button khs-button--outline btn-danger" data-del>حذف</button>
          </div>
        `;
      } else {
        card.innerHTML = `
          <div>
            <div class="item-top">
              <span class="khs-badge">${escapeHtml(colName)}</span>
              <div style="display:flex;gap:6px;align-items:center">
                ${isPinned ? '<span class="khs-badge khs-badge--lime">پین ★</span>' : ''}
                <span class="khs-badge khs-badge--lime">${escapeHtml(item.postType || 'LINK')}</span>
              </div>
            </div>
            <h3 class="item-title" style="margin-top:10px">${escapeHtml(title)}</h3>
            ${item.authorUsername ? `<div class="item-author">${isYt ? 'کانال: ' : '@'}${escapeHtml(item.authorUsername)}</div>` : ''}
            ${dateStr ? `<div class="item-date">${escapeHtml(dateStr)}</div>` : ''}
            <div class="item-url" style="margin-top:6px">${escapeHtml(item.canonicalUrl)}</div>
          </div>
          <div class="item-actions">
            <a class="khs-button khs-button--primary" href="${escapeAttr(item.canonicalUrl)}" target="_blank" rel="noopener">${openLabel}</a>
            <button type="button" class="khs-button ${isPinned ? 'khs-button--dark btn-pinned' : 'khs-button--outline'}" data-pin>${isPinned ? 'برداشتن پین' : 'پین'}</button>
            <button type="button" class="khs-button khs-button--outline" data-copy>کپی</button>
            <button type="button" class="khs-button khs-button--outline btn-danger" data-del>حذف</button>
          </div>
        `;
      }

      card.querySelector('[data-pin]').onclick = () => togglePinItem(item);
      card.querySelector('[data-copy]').onclick = async () => {
        await navigator.clipboard.writeText(item.canonicalUrl).catch(() => {});
        showToast('لینک کپی شد');
      };
      card.querySelector('[data-del]').onclick = async () => {
        if (!confirm('این لینک حذف شود؟')) return;
        const now = Date.now();
        await syncNow([], [{ ...item, updatedAt: now, deletedAt: now, pinnedAt: null }]);
        showToast('حذف و همگام‌سازی شد');
      };
      itemsGrid.appendChild(card);
    });
  }

  function escapeHtml(s) {
    return String(s || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
  }
  function escapeAttr(s) {
    return escapeHtml(s);
  }

  // Event bindings
  document.querySelectorAll('#auth-tabs .tab').forEach((btn) => {
    btn.onclick = () => {
      document.querySelectorAll('#auth-tabs .tab').forEach((b) => b.classList.remove('active'));
      btn.classList.add('active');
      state.authMode = btn.dataset.mode;
      const isReg = state.authMode === 'register';
      $('auth-submit').textContent = isReg ? 'ساخت حساب و ورود' : 'ورود به حساب';
      const inviteReq = document.body.dataset.inviteRequired === '1';
      $('invite-group').classList.toggle('hidden', !(isReg && inviteReq));
      $('auth-error').classList.add('hidden');
    };
  });

  $('auth-form').onsubmit = async (e) => {
    e.preventDefault();
    $('auth-error').classList.add('hidden');
    $('auth-submit').disabled = true;
    try {
      const route = state.authMode === 'register' ? 'register' : 'login';
      const data = await api(route, 'POST', {
        username: $('auth-username').value.trim(),
        password: $('auth-password').value,
        inviteCode: $('auth-invite').value.trim(),
        deviceName: 'Web Browser',
      });
      state.token = data.token;
      state.username = data.user.username;
      localStorage.setItem(TOKEN_KEY, state.token);
      localStorage.setItem(USER_KEY, state.username);
      showApp();
      await syncNow();
    } catch (err) {
      $('auth-error').textContent = err.message;
      $('auth-error').classList.remove('hidden');
    } finally {
      $('auth-submit').disabled = false;
    }
  };

  $('btn-logout').onclick = async () => {
    try { await api('logout', 'POST'); } catch (_) {}
    logoutLocal();
  };

  $('btn-sync').onclick = () => syncNow();
  $('btn-import-file').onclick = () => $('import-file-input').click();
  $('import-file-input').onchange = async (e) => {
    const file = e.target.files && e.target.files[0];
    e.target.value = '';
    if (!file) return;
    try {
      const text = await file.text();
      await importInstagramHtmlOrJson(text);
    } catch (err) {
      showToast(err.message || 'فایل انتخاب‌شده معتبر نبود');
    }
  };

  function extractJsArray(html, varName) {
    const re = new RegExp(`(?:var|let|const)\\s+${varName}\\s*=\\s*\\[`);
    const m = re.exec(html);
    if (!m) return null;
    const start = html.indexOf('[', m.index);
    if (start < 0) return null;
    let depth = 0, inStr = false, esc = false;
    for (let i = start; i < html.length; i++) {
      const ch = html[i];
      if (esc) { esc = false; continue; }
      if (ch === '\\' && inStr) { esc = true; continue; }
      if (ch === '"') { inStr = !inStr; continue; }
      if (!inStr) {
        if (ch === '[') depth++;
        else if (ch === ']') {
          depth--;
          if (depth === 0) return html.slice(start, i + 1);
        }
      }
    }
    return null;
  }

  async function importInstagramHtmlOrJson(rawText) {
    const pastelCycle = ['mint', 'butter', 'sky', 'lilac', 'neutral', 'dark'];
    const now = Date.now();
    const pushCols = [];
    const pushItems = [];

    // Helper: find or create collection syncId by name
    const colSyncByLowerName = new Map();
    let defaultColSyncId = null;
    state.collections.forEach((c) => {
      colSyncByLowerName.set((c.name || '').trim().toLowerCase(), c.syncId);
      if (c.isDefault) defaultColSyncId = c.syncId;
    });
    function ensureCol(name, colorKey, isDefault = false) {
      const clean = (name || '').trim() || 'ذخیره‌های عمومی';
      const key = clean.toLowerCase();
      if (isDefault && defaultColSyncId) return defaultColSyncId;
      if (colSyncByLowerName.has(key)) return colSyncByLowerName.get(key);
      const id = uuid();
      colSyncByLowerName.set(key, id);
      if (isDefault) defaultColSyncId = id;
      pushCols.push({
        syncId: id,
        name: clean,
        colorKey: colorKey || 'mint',
        isDefault: isDefault && !defaultColSyncId,
        createdAt: now,
        updatedAt: now,
        deletedAt: null,
      });
      return id;
    }

    const existingKeys = new Set(state.items.map((i) => `${i.collectionSyncId}|${i.canonicalUrl}`.toLowerCase()));
    const addItem = (colSyncId, rawUrl, typeHint, author, caption, dateStr) => {
      const parsed = parseShareLink(rawUrl);
      if (!parsed.canonicalUrl || !/^https?:\/\//i.test(parsed.canonicalUrl)) return false;
      const dedupKey = `${colSyncId}|${parsed.canonicalUrl}`.toLowerCase();
      if (existingKeys.has(dedupKey)) return false;
      existingKeys.add(dedupKey);
      let postType = parsed.postType;
      const th = (typeHint || '').toLowerCase();
      if (th === 'reel') postType = 'REEL';
      else if (th === 'post') postType = 'POST';
      else if (th === 'video' || th === 'tv') postType = 'TV';
      const ts = dateStr && !Number.isNaN(Date.parse(dateStr)) ? Date.parse(dateStr) : now;
      const cleanCap = String(caption || '').replace(/[\u2068\u2069]/g, '').trim();
      pushItems.push({
        syncId: uuid(),
        collectionSyncId: colSyncId,
        originalUrl: rawUrl,
        canonicalUrl: parsed.canonicalUrl,
        shortcode: parsed.shortcode,
        postType,
        title: '',
        caption: cleanCap,
        authorUsername: String(author || '').replace(/^@/, '').trim(),
        remoteThumbnailUrl: null,
        isVideo: postType === 'REEL' || postType === 'TV' || postType === 'YOUTUBE' || postType === 'YOUTUBE_SHORT',
        savedAt: ts,
        updatedAt: now,
        deletedAt: null,
        pinnedAt: null,
      });
      return true;
    };

    let colorIdx = 0;
    const museArrStr = extractJsArray(rawText, 'COLLECTIONS');
    if (museArrStr) {
      const arr = JSON.parse(museArrStr);
      const personal = [];
      const autoCols = [];
      for (const c of arr) {
        if (!c || typeof c !== 'object') continue;
        if (String(c.privacy || '').toLowerCase() === 'auto' || String(c.id || '').toUpperCase() === 'ALL_MEDIA_AUTO_COLLECTION') {
          autoCols.push(c);
        } else {
          personal.push(c);
        }
      }
      const assignedUrls = new Set();
      for (const c of personal) {
        const colId = ensureCol(c.name, pastelCycle[colorIdx++ % pastelCycle.length], false);
        for (const it of (c.items || [])) {
          if (!it || !it.url) continue;
          const p = parseShareLink(it.url);
          assignedUrls.add(p.canonicalUrl.toLowerCase());
          addItem(colId, it.url, it.t, it.u, it.cap, it.date);
        }
      }
      const defId = ensureCol('ذخیره‌های عمومی', 'mint', true);
      for (const c of autoCols) {
        for (const it of (c.items || [])) {
          if (!it || !it.url) continue;
          const p = parseShareLink(it.url);
          if (assignedUrls.has(p.canonicalUrl.toLowerCase())) continue;
          assignedUrls.add(p.canonicalUrl.toLowerCase());
          addItem(defId, it.url, it.t, it.u, it.cap, it.date);
        }
      }
    } else if (rawText.trimStart().startsWith('{')) {
      const obj = JSON.parse(rawText);
      if (obj.app && Array.isArray(obj.items)) {
        const idMap = new Map();
        for (const c of (obj.collections || [])) {
          const cid = ensureCol(c.name, c.colorKey || 'mint', !!c.isDefault);
          if (c.syncId) idMap.set(c.syncId, cid);
          if (c.id !== undefined) idMap.set(String(c.id), cid);
        }
        const defId = ensureCol('ذخیره‌های عمومی', 'mint', true);
        for (const it of obj.items) {
          const cid = idMap.get(it.collectionSyncId) || idMap.get(String(it.collectionId)) || defId;
          addItem(cid, it.canonicalUrl || it.originalUrl, it.postType, it.authorUsername, it.caption || it.title, null);
        }
      } else if (Array.isArray(obj.saved_saved_media)) {
        const defId = ensureCol('ذخیره‌های عمومی', 'mint', true);
        for (const e of obj.saved_saved_media) {
          const href = e?.string_map_data?.['Saved on']?.href;
          if (href) addItem(defId, href, '', e.title || '', '', null);
        }
      }
    } else {
      const links = rawText.match(/https?:\/\/(?:www\.|m\.|mobile\.)?(?:instagram\.com\/(?:reel|reels|p|tv|stories)\/[A-Za-z0-9_-]+\/?|youtu\.be\/[A-Za-z0-9_-]{11}|youtube\.com\/(?:watch\?v=|shorts\/)[A-Za-z0-9_-]{11}|(?:x|twitter)\.com\/[^/\s]+\/status\/\d{5,22})/gi) || [];
      if (links.length) {
        const defId = ensureCol('ذخیره‌های عمومی', 'mint', true);
        links.forEach((l) => addItem(defId, l, '', '', '', null));
      }
    }

    if (pushCols.length === 0 && pushItems.length === 0) {
      throw new Error('مورد جدیدی برای ایمپورت در این فایل یافت نشد');
    }

    await syncNow(pushCols, pushItems);
    showToast(`${pushCols.length} کالکشن و ${pushItems.length} سیو ایمپورت و همگام‌سازی شد`);
  }
  $('btn-admin-stats').onclick = () => {
    state.showAdmin = !state.showAdmin;
    $('admin-panel').classList.toggle('hidden', !state.showAdmin);
    $('vault-workspace').classList.toggle('hidden', state.showAdmin);
    if (state.showAdmin) loadAdminStats();
  };
  $('btn-close-admin').onclick = () => {
    state.showAdmin = false;
    $('admin-panel').classList.add('hidden');
    $('vault-workspace').classList.remove('hidden');
  };
  $('btn-refresh-admin').onclick = () => loadAdminStats();
  $('btn-view-mode').onclick = () => {
    state.viewMode = state.viewMode === 'timeline' ? 'grid' : 'timeline';
    render();
  };
  $('btn-sort-order').onclick = () => {
    state.newestFirst = !state.newestFirst;
    render();
  };
  $('search-input').oninput = (e) => { state.search = e.target.value; render(); };

  $('btn-theme').onclick = () => {
    const isDark = document.documentElement.getAttribute('data-theme') === 'dark';
    applyTheme(isDark ? 'light' : 'dark');
  };

  $('btn-new-col').onclick = () => {
    $('col-name').value = '';
    $('modal-col').classList.remove('hidden');
    $('col-name').focus();
  };

  document.querySelectorAll('#col-swatches .swatch').forEach((sw) => {
    sw.onclick = () => {
      document.querySelectorAll('#col-swatches .swatch').forEach((s) => s.classList.remove('active'));
      sw.classList.add('active');
      state.newColColor = sw.dataset.color;
    };
  });

  $('form-col').onsubmit = async (e) => {
    e.preventDefault();
    const name = $('col-name').value.trim();
    if (!name) return;
    const now = Date.now();
    $('modal-col').classList.add('hidden');
    await syncNow([{
      syncId: uuid(),
      name,
      colorKey: state.newColColor,
      isDefault: false,
      createdAt: now,
      updatedAt: now,
      deletedAt: null,
    }], []);
    showToast('کالکشن ساخته و همگام‌سازی شد');
  };

  $('btn-del-col').onclick = async () => {
    const col = state.collections.find((c) => c.syncId === state.selectedColSyncId);
    if (!col || col.isDefault) return;
    if (!confirm(`کالکشن «${col.name}» حذف شود؟`)) return;
    const now = Date.now();
    state.selectedColSyncId = 'ALL';
    await syncNow([{ ...col, updatedAt: now, deletedAt: now }], []);
    showToast('کالکشن حذف شد');
  };

  $('btn-add-link').onclick = () => {
    const sel = $('link-col');
    sel.innerHTML = '';
    if (state.collections.length === 0) {
      const opt = document.createElement('option');
      opt.value = '';
      opt.textContent = 'ذخیره‌های عمومی';
      sel.appendChild(opt);
    } else {
      state.collections.forEach((c) => {
        const opt = document.createElement('option');
        opt.value = c.syncId;
        opt.textContent = c.name;
        if (c.syncId === state.selectedColSyncId) opt.selected = true;
        sel.appendChild(opt);
      });
    }
    $('link-url').value = '';
    $('link-title').value = '';
    $('modal-link').classList.remove('hidden');
    $('link-url').focus();
  };

  $('form-link').onsubmit = async (e) => {
    e.preventDefault();
    const rawUrl = $('link-url').value.trim();
    if (!rawUrl) return;
    const parsed = parseShareLink(rawUrl);
    const now = Date.now();
    let colSyncId = $('link-col').value || null;
    const pushCols = [];
    if (!colSyncId && state.collections.length === 0) {
      colSyncId = uuid();
      pushCols.push({
        syncId: colSyncId,
        name: 'ذخیره‌های عمومی',
        colorKey: 'mint',
        isDefault: true,
        createdAt: now,
        updatedAt: now,
        deletedAt: null,
      });
    }
    $('modal-link').classList.add('hidden');
    await syncNow(pushCols, [{
      syncId: uuid(),
      collectionSyncId: colSyncId,
      originalUrl: rawUrl,
      canonicalUrl: parsed.canonicalUrl,
      shortcode: parsed.shortcode,
      postType: parsed.postType,
      title: $('link-title').value.trim(),
      caption: '',
      authorUsername: '',
      remoteThumbnailUrl: null,
      isVideo: parsed.isVideo,
      savedAt: now,
      updatedAt: now,
      deletedAt: null,
      pinnedAt: null,
    }]);
    showToast('لینک ذخیره و همگام‌سازی شد');
  };

  document.querySelectorAll('[data-close-modal]').forEach((btn) => {
    btn.onclick = () => btn.closest('.modal-backdrop').classList.add('hidden');
  });

  // Boot
  applyTheme(localStorage.getItem(THEME_KEY) || 'light');
  if (state.token) {
    showApp();
    syncNow();
  }
})();
