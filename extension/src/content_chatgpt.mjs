import { parseChatGptConversation } from './parsers/chatgpt_parser.mjs';
import { runPool, bgSleep, openKeepAlivePort } from './sync_pool.mjs';

const PROVIDER = 'chatgpt_web';
const FETCH_CONCURRENCY = 6;
const FLUSH_BATCH_SIZE = 15;

let syncRunning = false;
let syncPaused = false;
let liveWatchInstalled = false;
let cachedSession = null;
let liveDebounceTimer = null;

async function fetchSession() {
  try {
    const resp = await fetch('/api/auth/session', {
      credentials: 'include',
      cache: 'no-store',
    });
    if (!resp.ok) return null;
    const data = await resp.json();
    if (!data || !data.accessToken) return null;
    const email = String(data.user?.email || '').trim().toLowerCase();
    const id = String(data.user?.id || email || 'default').trim();
    cachedSession = {
      accessToken: String(data.accessToken),
      account: {
        key: email || id,
        label: email || String(data.user?.name || 'ChatGPT User'),
        email,
      },
    };
    return cachedSession;
  } catch {
    return null;
  }
}

async function checkAuthState() {
  const sess = await fetchSession();
  if (sess) {
    return { signedIn: true, account: sess.account };
  }
  const hasLoginBtn = Boolean(
    document.querySelector('[data-testid="login-button"], a[href*="/auth/login"]'),
  );
  return {
    signedIn: false,
    needsLogin: true,
    hint: hasLoginBtn
      ? 'Click "Log in" in the ChatGPT tab — counting starts automatically once signed in.'
      : 'Please sign in to ChatGPT in the opened tab.',
  };
}

async function apiGetJson(path, accessToken, attempt = 0) {
  const resp = await fetch(path, {
    credentials: 'include',
    headers: {
      Authorization: `Bearer ${accessToken}`,
      Accept: 'application/json',
    },
  });
  if ((resp.status === 429 || resp.status >= 500) && attempt < 4) {
    const retryAfter = Number(resp.headers.get('Retry-After') || 0);
    const delayMs = Math.max(1200, retryAfter * 1000 || (attempt + 1) * 1800);
    await bgSleep(delayMs);
    return apiGetJson(path, accessToken, attempt + 1);
  }
  if (resp.status === 401 && attempt === 0) {
    const fresh = await fetchSession();
    if (fresh) return apiGetJson(path, fresh.accessToken, 1);
  }
  if (!resp.ok) return null;
  return resp.json();
}

/**
 * Enumerates ALL ChatGPT conversations:
 * - Regular chats (`/backend-api/conversations`)
 * - Archived chats (`is_archived=true`)
 * - ChatGPT Projects / Gizmo folders (`/backend-api/gizmos/snorlax/sidebar`)
 *
 * Fixes early truncation when ChatGPT caps server page size (e.g. 28/50 < 100):
 * never breaks on `batch.length < limit`; paginates until empty page, zero new IDs,
 * or `offset >= data.total`.
 */
async function enumerateAllConversations(accessToken, keepAlive) {
  const items = new Map();

  for (const archived of [false, true]) {
    let offset = 0;
    const limit = 100;
    for (let page = 0; page < 200; page++) {
      if (syncPaused) break;
      const q = `/backend-api/conversations?offset=${offset}&limit=${limit}&order=updated${archived ? '&is_archived=true' : ''}`;
      const data = await apiGetJson(q, accessToken);
      const batch = Array.isArray(data?.items) ? data.items : [];
      if (batch.length === 0) break;

      let addedInPage = 0;
      for (const it of batch) {
        if (!it?.id) continue;
        const cid = String(it.id);
        const ts = parseTimeSec(it.update_time || it.create_time);
        const prev = items.get(cid);
        if (!prev) {
          addedInPage++;
          items.set(cid, {
            id: cid,
            title: String(it.title || ''),
            workspace: '',
            updatedAt: ts,
          });
        } else if (ts > prev.updatedAt) {
          prev.updatedAt = ts;
        }
      }

      offset += batch.length;
      keepAlive?.ping(items.size, items.size);
      chrome.runtime.sendMessage({
        type: 'SYNC_PROGRESS',
        provider: PROVIDER,
        phase: 'discovering',
        done: items.size,
        total: Math.max(items.size, Number(data?.total || 0)),
        detail: `Discovered ${items.size} ChatGPT chats...`,
      });

      if (addedInPage === 0) break;
      if (typeof data?.total === 'number' && data.total > 0 && offset >= data.total) {
        break;
      }
    }
  }

  // Also discover ChatGPT Projects / Gizmo folder conversations (snorlax sidebar)
  try {
    const sidebar = await apiGetJson('/backend-api/gizmos/snorlax/sidebar', accessToken);
    const rawList = Array.isArray(sidebar?.items)
      ? sidebar.items
      : Array.isArray(sidebar?.gizmos)
        ? sidebar.gizmos
        : [];
    const gizmos = [];
    for (const entry of rawList) {
      const g = entry?.gizmo?.gizmo || entry?.gizmo || entry;
      const gid = String(g?.id || entry?.id || '').trim();
      const gname = String(g?.display?.name || g?.name || 'Project').trim();
      if (gid && (gid.startsWith('g-p-') || entry?.conversations)) {
        gizmos.push({ id: gid, name: gname, inlineConvs: entry?.conversations });
      }
    }

    for (const gz of gizmos) {
      if (syncPaused) break;
      // Add any inline conversations first
      const inlineItems = Array.isArray(gz.inlineConvs?.items)
        ? gz.inlineConvs.items
        : [];
      for (const it of inlineItems) {
        if (!it?.id) continue;
        const cid = String(it.id);
        const ts = parseTimeSec(it.update_time || it.create_time);
        if (!items.has(cid)) {
          items.set(cid, {
            id: cid,
            title: String(it.title || ''),
            workspace: gz.name,
            updatedAt: ts,
          });
        }
      }
      // Paginate full gizmo conversations via cursor
      let cursor = gz.inlineConvs?.cursor || '0';
      const seenCursors = new Set();
      for (let page = 0; page < 50 && cursor && !syncPaused; page++) {
        if (seenCursors.has(cursor)) break;
        seenCursors.add(cursor);
        const gData = await apiGetJson(
          `/backend-api/gizmos/${encodeURIComponent(gz.id)}/conversations?cursor=${encodeURIComponent(cursor)}`,
          accessToken,
        );
        const gBatch = Array.isArray(gData?.items) ? gData.items : [];
        if (gBatch.length === 0) break;
        for (const it of gBatch) {
          if (!it?.id) continue;
          const cid = String(it.id);
          const ts = parseTimeSec(it.update_time || it.create_time);
          const existing = items.get(cid);
          if (!existing) {
            items.set(cid, {
              id: cid,
              title: String(it.title || ''),
              workspace: gz.name,
              updatedAt: ts,
            });
          } else if (!existing.workspace) {
            existing.workspace = gz.name;
          }
        }
        cursor = gData?.cursor ? String(gData.cursor) : null;
      }
    }
  } catch {}

  return Array.from(items.values());
}

async function fallbackScrollSidebarLinks() {
  const found = new Map();
  const nav =
    document.querySelector('nav [class*="overflow-y"], nav') ||
    document.querySelector('aside');
  if (nav) {
    let stable = 0;
    for (let i = 0; i < 60 && stable < 4 && !syncPaused; i++) {
      const prevSize = found.size;
      for (const a of document.querySelectorAll('a[href^="/c/"]')) {
        const m = a.getAttribute('href')?.match(/^\/c\/([a-zA-Z0-9_-]+)/);
        if (m) {
          found.set(m[1], {
            id: m[1],
            title: (a.textContent || '').trim(),
            workspace: '',
            updatedAt: Math.floor(Date.now() / 1000),
          });
        }
      }
      if (found.size === prevSize) stable++;
      else stable = 0;
      nav.scrollTop = nav.scrollHeight;
      await bgSleep(300);
    }
  }
  return Array.from(found.values());
}

async function syncSingleConversation(item, sess) {
  const convId = typeof item === 'string' ? item : item.id;
  const raw = await apiGetJson(`/backend-api/conversation/${convId}`, sess.accessToken);
  if (!raw) return null;
  const parsed = parseChatGptConversation(raw, sess.account);
  if (parsed && typeof item === 'object' && item.workspace && !parsed.workspace) {
    parsed.workspace = item.workspace;
  }
  return parsed;
}

async function runFullHistorySync(watermarks = {}) {
  if (syncRunning) return;
  syncRunning = true;
  syncPaused = false;
  const keepAlive = openKeepAlivePort(PROVIDER);

  try {
    const sess = await fetchSession();
    if (!sess) {
      chrome.runtime.sendMessage({
        type: 'PROVIDER_AUTH_STATE',
        provider: PROVIDER,
        signedIn: false,
      });
      return;
    }

    chrome.runtime.sendMessage({
      type: 'PROVIDER_AUTH_STATE',
      provider: PROVIDER,
      signedIn: true,
      account: sess.account,
    });

    chrome.runtime.sendMessage({
      type: 'SYNC_PROGRESS',
      provider: PROVIDER,
      phase: 'discovering',
      done: 0,
      total: 0,
      detail: 'Loading complete ChatGPT conversation list...',
    });

    let allConvs = await enumerateAllConversations(sess.accessToken, keepAlive);
    if (allConvs.length === 0) {
      allConvs = await fallbackScrollSidebarLinks();
    }

    const toFetch = allConvs.filter((c) => {
      const prev = Number(watermarks[c.id] || 0);
      return prev <= 0 || c.updatedAt > prev + 1;
    });

    const total = toFetch.length;
    const alreadySynced = allConvs.length - total;

    chrome.runtime.sendMessage({
      type: 'SYNC_PROGRESS',
      provider: PROVIDER,
      phase: 'indexing',
      done: alreadySynced,
      total: allConvs.length,
      detail:
        total === 0
          ? `All ${allConvs.length} ChatGPT chats are up to date`
          : `Fast parallel sync: ${total} new/updated chats (${allConvs.length} total)...`,
    });

    const pendingBatch = [];
    const pendingEmpty = [];
    let processed = 0;
    let newlyCounted = 0;
    let emptySkipped = 0;
    let flushing = Promise.resolve();

    function enqueueFlush(force = false) {
      if (!force && pendingBatch.length < FLUSH_BATCH_SIZE && pendingEmpty.length < 30) {
        return;
      }
      const convsSlice = pendingBatch.splice(0, pendingBatch.length);
      const emptySlice = pendingEmpty.splice(0, pendingEmpty.length);
      if (convsSlice.length === 0 && emptySlice.length === 0) return;

      flushing = flushing.then(() =>
        sendBatchToBackground(convsSlice, sess.account, emptySlice),
      );
    }

    await runPool(
      toFetch,
      FETCH_CONCURRENCY,
      async (item) => {
        const parsed = await syncSingleConversation(item, sess);
        if (parsed && parsed.turns.length > 0) {
          pendingBatch.push(parsed);
          newlyCounted++;
        } else {
          pendingEmpty.push({ id: item.id, updatedAt: item.updatedAt });
          emptySkipped++;
        }
        processed++;

        if (processed % 6 === 0 || processed === total) {
          enqueueFlush(false);
          keepAlive.ping(alreadySynced + processed, allConvs.length);
          chrome.runtime.sendMessage({
            type: 'SYNC_PROGRESS',
            provider: PROVIDER,
            phase: 'indexing',
            done: alreadySynced + processed,
            total: allConvs.length,
            detail: `${alreadySynced + processed}/${allConvs.length} · ${item.title || 'Syncing...'}`,
          });
        }
      },
      () => syncPaused,
    );

    enqueueFlush(true);
    await flushing;

    chrome.runtime.sendMessage({
      type: 'SYNC_COMPLETE',
      provider: PROVIDER,
      totalChats: allConvs.length,
      countedChats: alreadySynced + newlyCounted,
      emptySkipped,
      account: sess.account,
    });
  } catch (err) {
    chrome.runtime.sendMessage({
      type: 'SYNC_ERROR',
      provider: PROVIDER,
      message: String(err?.message || err),
    });
  } finally {
    keepAlive.close();
    syncRunning = false;
  }
}

function sendBatchToBackground(conversations, account, emptyConvIds = []) {
  return new Promise((resolve) => {
    chrome.runtime.sendMessage(
      {
        type: 'RAW_CONVERSATIONS_BATCH',
        provider: PROVIDER,
        account,
        conversations,
        emptyConvIds,
      },
      () => resolve(),
    );
  });
}

function getActiveConversationIdFromUrl() {
  const m = window.location.pathname.match(/^\/c\/([a-zA-Z0-9_-]+)/);
  return m ? m[1] : null;
}

function installLiveWatcher() {
  if (liveWatchInstalled) return;
  liveWatchInstalled = true;

  let lastObservedTextLen = 0;

  const scheduleActiveSync = () => {
    clearTimeout(liveDebounceTimer);
    liveDebounceTimer = setTimeout(async () => {
      const { consentGranted } = await chrome.storage.local.get('consentGranted');
      if (!consentGranted || syncRunning) return;
      const cid = getActiveConversationIdFromUrl();
      if (!cid) return;
      if (document.querySelector('[data-testid="stop-button"]')) {
        scheduleActiveSync();
        return;
      }
      const sess = cachedSession || (await fetchSession());
      if (!sess) return;
      const parsed = await syncSingleConversation(cid, sess);
      if (parsed && parsed.turns.length > 0) {
        await sendBatchToBackground([parsed], sess.account);
      }
    }, 1500);
  };

  const obs = new MutationObserver(() => {
    const main = document.querySelector('main');
    if (!main) return;
    const len = main.innerText?.length || 0;
    if (Math.abs(len - lastObservedTextLen) > 20) {
      lastObservedTextLen = len;
      scheduleActiveSync();
    }
  });

  if (document.body) {
    obs.observe(document.body, { childList: true, subtree: true });
  }
}

function parseTimeSec(v) {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v > 1e12 ? v / 1000 : v;
  }
  if (typeof v === 'string') {
    const ms = Date.parse(v);
    if (Number.isFinite(ms)) return ms / 1000;
  }
  return 0;
}

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg?.type === 'CHECK_AUTH') {
    checkAuthState().then(sendResponse);
    return true;
  }
  if (msg?.type === 'START_SYNC') {
    installLiveWatcher();
    runFullHistorySync(msg.watermarks || {});
    sendResponse({ ok: true });
    return false;
  }
  if (msg?.type === 'PAUSE_SYNC') {
    syncPaused = true;
    sendResponse({ ok: true });
    return false;
  }
  return false;
});

chrome.storage.local.get(['consentGranted', 'enabledProviders'], (st) => {
  if (st?.consentGranted && st?.enabledProviders?.chatgpt_web !== false) {
    installLiveWatcher();
  }
});
