import { parseChatGptConversation } from './parsers/chatgpt_parser.mjs';

const PROVIDER = 'chatgpt_web';
let syncRunning = false;
let syncPaused = false;
let liveWatchInstalled = false;
let cachedSession = null;
let liveDebounceTimer = null;

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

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
  if (resp.status === 429 && attempt < 4) {
    const retryAfter = Number(resp.headers.get('Retry-After') || 0);
    const delayMs = Math.max(1500, retryAfter * 1000 || (attempt + 1) * 2000);
    await sleep(delayMs);
    return apiGetJson(path, accessToken, attempt + 1);
  }
  if (resp.status === 401 && attempt === 0) {
    const fresh = await fetchSession();
    if (fresh) return apiGetJson(path, fresh.accessToken, 1);
  }
  if (!resp.ok) return null;
  return resp.json();
}

async function enumerateAllConversations(accessToken) {
  const items = new Map();
  for (const archived of [false, true]) {
    let offset = 0;
    const limit = 100;
    for (let page = 0; page < 120; page++) {
      if (syncPaused) break;
      const q = `/backend-api/conversations?offset=${offset}&limit=${limit}&order=updated${archived ? '&is_archived=true' : ''}`;
      const data = await apiGetJson(q, accessToken);
      const batch = Array.isArray(data?.items) ? data.items : [];
      if (batch.length === 0) break;
      for (const it of batch) {
        if (!it?.id) continue;
        const ts = parseTimeSec(it.update_time || it.create_time);
        items.set(String(it.id), {
          id: String(it.id),
          title: String(it.title || ''),
          updatedAt: ts,
        });
      }
      offset += batch.length;
      if (batch.length < limit) break;
      await sleep(320);
    }
  }
  return Array.from(items.values());
}

/**
 * Fallback sidebar auto-scroller if ChatGPT ever changes the list endpoint.
 */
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
            updatedAt: Math.floor(Date.now() / 1000),
          });
        }
      }
      if (found.size === prevSize) stable++;
      else stable = 0;
      nav.scrollTop = nav.scrollHeight;
      await sleep(420);
    }
  }
  return Array.from(found.values());
}

async function syncSingleConversation(convId, sess) {
  const raw = await apiGetJson(`/backend-api/conversation/${convId}`, sess.accessToken);
  if (!raw) return null;
  return parseChatGptConversation(raw, sess.account);
}

async function runFullHistorySync(watermarks = {}) {
  if (syncRunning) return;
  syncRunning = true;
  syncPaused = false;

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

    let allConvs = await enumerateAllConversations(sess.accessToken);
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
          : `Syncing ${total} new/updated chats (${allConvs.length} total)...`,
    });

    const batch = [];
    let processed = 0;

    for (const item of toFetch) {
      if (syncPaused) break;
      const parsed = await syncSingleConversation(item.id, sess);
      if (parsed && parsed.turns.length > 0) {
        batch.push(parsed);
      }
      processed++;

      if (batch.length >= 8 || processed === total) {
        if (batch.length > 0) {
          await sendBatchToBackground(batch.splice(0, batch.length), sess.account);
        }
        chrome.runtime.sendMessage({
          type: 'SYNC_PROGRESS',
          provider: PROVIDER,
          phase: 'indexing',
          done: alreadySynced + processed,
          total: allConvs.length,
          detail: item.title || `Chat ${processed}/${total}`,
        });
      }
      await sleep(300);
    }

    chrome.runtime.sendMessage({
      type: 'SYNC_COMPLETE',
      provider: PROVIDER,
      totalChats: allConvs.length,
      account: sess.account,
    });
  } catch (err) {
    chrome.runtime.sendMessage({
      type: 'SYNC_ERROR',
      provider: PROVIDER,
      message: String(err?.message || err),
    });
  } finally {
    syncRunning = false;
  }
}

function sendBatchToBackground(conversations, account) {
  return new Promise((resolve) => {
    chrome.runtime.sendMessage(
      {
        type: 'RAW_CONVERSATIONS_BATCH',
        provider: PROVIDER,
        account,
        conversations,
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
      // Wait until streaming stop button disappears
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
    }, 1800);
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

// Auto-arm live watcher if user already granted consent
chrome.storage.local.get(['consentGranted', 'enabledProviders'], (st) => {
  if (st?.consentGranted && st?.enabledProviders?.chatgpt_web !== false) {
    installLiveWatcher();
  }
});
