import { parseClaudeConversation } from './parsers/claude_parser.mjs';

const PROVIDER = 'claude_web';
let syncRunning = false;
let syncPaused = false;
let liveWatchInstalled = false;
let cachedOrg = null;
let liveDebounceTimer = null;

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

async function apiGetJson(path, attempt = 0) {
  const resp = await fetch(path, {
    credentials: 'include',
    cache: 'no-store',
    headers: { Accept: 'application/json' },
  });
  if (resp.status === 429 && attempt < 4) {
    const retryAfter = Number(resp.headers.get('Retry-After') || 0);
    const delayMs = Math.max(1800, retryAfter * 1000 || (attempt + 1) * 2200);
    await sleep(delayMs);
    return apiGetJson(path, attempt + 1);
  }
  if (!resp.ok) return null;
  return resp.json();
}

async function fetchOrgAndAccount() {
  try {
    const orgs = await apiGetJson('/api/organizations');
    if (!Array.isArray(orgs) || orgs.length === 0) return null;
    const chatOrg =
      orgs.find((o) =>
        Array.isArray(o.capabilities) && o.capabilities.includes('chat'),
      ) || orgs[0];
    if (!chatOrg?.uuid) return null;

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

    const orgId = String(chatOrg.uuid);
    cachedOrg = {
      orgId,
      account: {
        key: email || orgId,
        label: email || String(chatOrg.name || 'Claude User'),
        email,
      },
    };
    return cachedOrg;
  } catch {
    return null;
  }
}

async function checkAuthState() {
  const org = await fetchOrgAndAccount();
  if (org) {
    return { signedIn: true, account: org.account };
  }
  return {
    signedIn: false,
    needsLogin: true,
    hint: 'Please sign in to Claude in the opened tab — counting starts automatically once signed in.',
  };
}

async function enumerateAllConversations(orgId) {
  const list = await apiGetJson(
    `/api/organizations/${orgId}/chat_conversations`,
  );
  if (!Array.isArray(list)) return [];
  return list
    .filter((c) => c && c.uuid)
    .map((c) => ({
      id: String(c.uuid),
      title: String(c.name || ''),
      updatedAt: parseIsoSec(c.updated_at || c.created_at),
    }));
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

  try {
    const org = await fetchOrgAndAccount();
    if (!org) {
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
      account: org.account,
    });

    chrome.runtime.sendMessage({
      type: 'SYNC_PROGRESS',
      provider: PROVIDER,
      phase: 'discovering',
      done: 0,
      total: 0,
      detail: 'Loading complete Claude conversation history...',
    });

    const allConvs = await enumerateAllConversations(org.orgId);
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
          : `Syncing ${total} new/updated chats (${allConvs.length} total)...`,
    });

    const batch = [];
    let processed = 0;

    for (const item of toFetch) {
      if (syncPaused) break;
      const parsed = await fetchSingleConversation(
        org.orgId,
        item.id,
        org.account,
      );
      if (parsed && parsed.turns.length > 0) {
        batch.push(parsed);
      }
      processed++;

      if (batch.length >= 8 || processed === total) {
        if (batch.length > 0) {
          await sendBatchToBackground(batch.splice(0, batch.length), org.account);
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
      await sleep(320);
    }

    chrome.runtime.sendMessage({
      type: 'SYNC_COMPLETE',
      provider: PROVIDER,
      totalChats: allConvs.length,
      account: org.account,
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
      const org = cachedOrg || (await fetchOrgAndAccount());
      if (!org) return;
      const parsed = await fetchSingleConversation(org.orgId, cid, org.account);
      if (parsed && parsed.turns.length > 0) {
        await sendBatchToBackground([parsed], org.account);
      }
    }, 1800);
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
