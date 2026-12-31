import { parseClaudeConversation } from './parsers/claude_parser.mjs';
import { runPool, bgSleep, openKeepAlivePort } from './sync_pool.mjs';

const PROVIDER = 'claude_web';
const FETCH_CONCURRENCY = 6;
const FLUSH_BATCH_SIZE = 15;

let syncRunning = false;
let syncPaused = false;
let liveWatchInstalled = false;
let cachedSession = null;
let liveDebounceTimer = null;

async function apiGetJson(path, attempt = 0) {
  const resp = await fetch(path, {
    credentials: 'include',
    cache: 'no-store',
    headers: { Accept: 'application/json' },
  });
  if ((resp.status === 429 || resp.status >= 500) && attempt < 4) {
    const retryAfter = Number(resp.headers.get('Retry-After') || 0);
    const delayMs = Math.max(1200, retryAfter * 1000 || (attempt + 1) * 1800);
    await bgSleep(delayMs);
    return apiGetJson(path, attempt + 1);
  }
  if (!resp.ok) return null;
  return resp.json();
}

async function fetchOrgsAndAccount() {
  try {
    const orgs = await apiGetJson('/api/organizations');
    if (!Array.isArray(orgs) || orgs.length === 0) return null;

    // Collect ALL chat-capable organizations (Personal + Work/Edu workspaces)
    const chatOrgs = orgs.filter(
      (o) =>
        o?.uuid &&
        (!Array.isArray(o.capabilities) || o.capabilities.includes('chat')),
    );
    const activeOrgs = chatOrgs.length > 0 ? chatOrgs : orgs.filter((o) => o?.uuid);
    if (activeOrgs.length === 0) return null;

    let email = '';
    try {
      const boot = await apiGetJson('/api/bootstrap');
      email = String(
        boot?.account?.email_address || boot?.account?.email || '',
      )
        .trim()
        .toLowerCase();
    } catch {}
    if (!email) {
      try {
        const acc = await apiGetJson('/api/account');
        email = String(acc?.email_address || acc?.email || '')
          .trim()
          .toLowerCase();
      } catch {}
    }

    const primaryOrg = activeOrgs[0];
    cachedSession = {
      orgId: String(primaryOrg.uuid),
      orgs: activeOrgs.map((o) => ({
        uuid: String(o.uuid),
        name: String(o.name || ''),
      })),
      account: {
        key: email || String(primaryOrg.uuid),
        label: email || String(primaryOrg.name || 'Claude User'),
        email,
      },
    };
    return cachedSession;
  } catch {
    return null;
  }
}

async function checkAuthState() {
  const sess = await fetchOrgsAndAccount();
  if (sess) {
    return { signedIn: true, account: sess.account };
  }
  return {
    signedIn: false,
    needsLogin: true,
    hint: 'Please sign in to Claude in the opened tab — counting starts automatically once signed in.',
  };
}

async function enumerateAllConversations(orgs, keepAlive) {
  const byId = new Map();

  for (const org of orgs) {
    if (syncPaused) break;
    const list = await apiGetJson(
      `/api/organizations/${org.uuid}/chat_conversations`,
    );
    if (Array.isArray(list)) {
      for (const c of list) {
        if (!c?.uuid) continue;
        const id = String(c.uuid);
        const ts = parseIsoSec(c.updated_at || c.created_at);
        if (!byId.has(id) || ts > byId.get(id).updatedAt) {
          byId.set(id, {
            id,
            orgId: org.uuid,
            title: String(c.name || ''),
            updatedAt: ts,
          });
        }
      }
      keepAlive?.ping(byId.size, byId.size);
    }
  }

  return Array.from(byId.values());
}

async function fetchSingleConversation(orgId, convId, account) {
  const raw = await apiGetJson(
    `/api/organizations/${orgId}/chat_conversations/${convId}?tree=True&rendering_mode=messages&render_all_tools=true`,
  );
  if (!raw) return null;
  return parseClaudeConversation(raw, account);
}

async function runFullHistorySync(watermarks = {}) {
  if (syncRunning) return;
  syncRunning = true;
  syncPaused = false;
  const keepAlive = openKeepAlivePort(PROVIDER);

  try {
    const sess = await fetchOrgsAndAccount();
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
      detail: 'Loading complete Claude conversation history...',
    });

    const allConvs = await enumerateAllConversations(sess.orgs, keepAlive);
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
          ? `All ${allConvs.length} Claude chats are up to date`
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
        const parsed = await fetchSingleConversation(
          item.orgId,
          item.id,
          sess.account,
        );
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
  const m = window.location.pathname.match(/^\/chat\/([a-zA-Z0-9_-]+)/);
  return m ? m[1] : null;
}

function installLiveWatcher() {
  if (liveWatchInstalled) return;
  liveWatchInstalled = true;
  let lastLen = 0;

  const scheduleActiveSync = () => {
    clearTimeout(liveDebounceTimer);
    liveDebounceTimer = setTimeout(async () => {
      const { consentGranted } = await chrome.storage.local.get('consentGranted');
      if (!consentGranted || syncRunning) return;
      const cid = getActiveConversationIdFromUrl();
      if (!cid) return;
      if (document.querySelector('button[aria-label*="Stop" i]')) {
        scheduleActiveSync();
        return;
      }
      const sess = cachedSession || (await fetchOrgsAndAccount());
      if (!sess) return;
      for (const org of sess.orgs) {
        const parsed = await fetchSingleConversation(org.uuid, cid, sess.account);
        if (parsed && parsed.turns.length > 0) {
          await sendBatchToBackground([parsed], sess.account);
          break;
        }
      }
    }, 1500);
  };

  const obs = new MutationObserver(() => {
    const main = document.querySelector('main') || document.body;
    const len = main?.innerText?.length || 0;
    if (Math.abs(len - lastLen) > 20) {
      lastLen = len;
      scheduleActiveSync();
    }
  });

  if (document.body) {
    obs.observe(document.body, { childList: true, subtree: true });
  }
}

function parseIsoSec(val) {
  if (typeof val === 'number' && Number.isFinite(val)) {
    return val > 1e12 ? val / 1000 : val;
  }
  if (typeof val === 'string') {
    const ms = Date.parse(val);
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
  if (st?.consentGranted && st?.enabledProviders?.claude_web !== false) {
    installLiveWatcher();
  }
});
