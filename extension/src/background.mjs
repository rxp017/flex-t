import { computeConversationLedger } from './tokenizer.mjs';

const PROVIDERS = {
  chatgpt_web: {
    name: 'ChatGPT Web',
    url: 'https://chatgpt.com/',
    hostPattern: 'https://chatgpt.com/*',
  },
  claude_web: {
    name: 'Claude Web',
    url: 'https://claude.ai/',
    hostPattern: 'https://claude.ai/*',
  },
  gemini_web: {
    name: 'Gemini Web',
    url: 'https://gemini.google.com/app',
    hostPattern: 'https://gemini.google.com/*',
  },
};

const BRIDGE_PORTS = [
  47616, 47617, 47618, 47619, 47620, 47621, 47622, 47623, 47624, 47625,
];

let activeBridgePort = null;
let bridgeInfo = null;
const providerTabs = {}; // providerId -> tabId
const providerState = {
  chatgpt_web: defaultProviderState(),
  claude_web: defaultProviderState(),
  gemini_web: defaultProviderState(),
};
let stateHydrated = false;

function defaultProviderState() {
  return {
    status: 'idle', // idle | opening | signed_out | discovering | indexing | synced | error
    signedIn: false,
    account: null,
    done: 0,
    total: 0,
    tokensSynced: 0,
    detail: 'Waiting for permission',
    tabId: null,
  };
}

async function ensureStateHydrated() {
  if (stateHydrated) return;
  stateHydrated = true;
  try {
    const sess = chrome.storage.session
      ? await chrome.storage.session.get(['lastProviderState', 'providerTabs'])
      : {};
    const local = await chrome.storage.local.get(['lastProviderState']);
    const saved = sess?.lastProviderState || local?.lastProviderState;
    if (saved && typeof saved === 'object') {
      for (const pid of Object.keys(PROVIDERS)) {
        if (saved[pid] && typeof saved[pid] === 'object') {
          providerState[pid] = {
            ...defaultProviderState(),
            ...saved[pid],
          };
        }
      }
    }
    if (sess?.providerTabs && typeof sess.providerTabs === 'object') {
      Object.assign(providerTabs, sess.providerTabs);
    }
  } catch {}
}

function broadcastState() {
  const payload = {
    type: 'STATE_UPDATE',
    bridge: bridgeInfo,
    providers: providerState,
  };
  chrome.runtime.sendMessage(payload).catch(() => {});
  chrome.storage.local.set({ lastProviderState: providerState }).catch(() => {});
  if (chrome.storage.session) {
    chrome.storage.session
      .set({ lastProviderState: providerState, providerTabs })
      .catch(() => {});
  }
}

// Keep MV3 service worker alive while any content script is actively syncing
chrome.runtime.onConnect.addListener((port) => {
  if (port.name !== 'flext-sync') return;
  port.onMessage.addListener(() => {
    // Heartbeat resets Chrome MV3 30s idle timer automatically
  });
});

// On first install, open welcome.html for explicit user permission before touching any site
chrome.runtime.onInstalled.addListener(async (details) => {
  if (details.reason === 'install') {
    await chrome.storage.local.set({
      consentGranted: false,
      enabledProviders: {
        chatgpt_web: true,
        claude_web: true,
        gemini_web: true,
      },
      watermarks: {
        chatgpt_web: {},
        claude_web: {},
        gemini_web: {},
      },
      emptyWatermarks: {
        chatgpt_web: {},
        claude_web: {},
        gemini_web: {},
      },
    });
    chrome.tabs.create({ url: chrome.runtime.getURL('welcome.html') });
  }
  chrome.alarms.create('flext-periodic-sync', { periodInMinutes: 15 });
});

chrome.alarms.onAlarm.addListener(async (alarm) => {
  if (alarm.name !== 'flext-periodic-sync') return;
  await ensureStateHydrated();
  const st = await chrome.storage.local.get(['consentGranted', 'enabledProviders']);
  if (!st.consentGranted) return;
  await discoverBridge();
  for (const pid of Object.keys(PROVIDERS)) {
    if (st.enabledProviders?.[pid] === false) continue;
    const tabs = await chrome.tabs.query({ url: PROVIDERS[pid].hostPattern });
    if (tabs.length > 0 && tabs[0].id != null) {
      providerTabs[pid] = tabs[0].id;
      await probeAndSyncProvider(pid, tabs[0].id);
    }
  }
});

async function discoverBridge() {
  const candidates = activeBridgePort
    ? [activeBridgePort, ...BRIDGE_PORTS.filter((p) => p !== activeBridgePort)]
    : BRIDGE_PORTS;

  for (const port of candidates) {
    try {
      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), 1400);
      const resp = await fetch(`http://127.0.0.1:${port}/v1/ext/status`, {
        headers: { 'X-FlexT-Extension': '1' },
        signal: ctrl.signal,
      });
      clearTimeout(timer);
      if (resp.ok) {
        const data = await resp.json();
        if (data?.ok && data?.app === 'flex_t') {
          activeBridgePort = port;
          bridgeInfo = {
            connected: true,
            port,
            pc: data.pc || 'Local PC',
            version: data.version || '',
            syncedChats: data.synced_chats || 0,
          };
          return bridgeInfo;
        }
      }
    } catch {}
  }

  bridgeInfo = { connected: false, port: null, pc: null };
  return bridgeInfo;
}

async function fetchMergedWatermarks(provider) {
  const stored = await chrome.storage.local.get(['watermarks', 'emptyWatermarks']);
  const localWm = { ...(stored?.watermarks?.[provider] || {}) };
  const emptyWm = stored?.emptyWatermarks?.[provider] || {};
  for (const [k, v] of Object.entries(emptyWm)) {
    localWm[k] = Math.max(Number(localWm[k] || 0), Number(v || 0));
  }

  if (!activeBridgePort) await discoverBridge();
  if (activeBridgePort) {
    try {
      const resp = await fetch(
        `http://127.0.0.1:${activeBridgePort}/v1/ext/watermarks?provider=${encodeURIComponent(provider)}`,
        { headers: { 'X-FlexT-Extension': '1' } },
      );
      if (resp.ok) {
        const data = await resp.json();
        if (data?.watermarks && typeof data.watermarks === 'object') {
          for (const [k, v] of Object.entries(data.watermarks)) {
            localWm[k] = Math.max(Number(localWm[k] || 0), Number(v || 0));
          }
        }
      }
    } catch {}
  }
  return localWm;
}

async function recordEmptyWatermarks(provider, emptyEntries) {
  if (!Array.isArray(emptyEntries) || emptyEntries.length === 0) return;
  const st = await chrome.storage.local.get('emptyWatermarks');
  const allEmpty = st.emptyWatermarks || {
    chatgpt_web: {},
    claude_web: {},
    gemini_web: {},
  };
  const pEmpty = { ...(allEmpty[provider] || {}) };
  const nowSec = Math.floor(Date.now() / 1000);
  for (const item of emptyEntries) {
    if (typeof item === 'string' && item) {
      pEmpty[item] = Math.max(Number(pEmpty[item] || 0), nowSec);
    } else if (item && typeof item === 'object' && item.id) {
      pEmpty[item.id] = Math.max(
        Number(pEmpty[item.id] || 0),
        Number(item.updatedAt || nowSec),
      );
    }
  }
  allEmpty[provider] = pEmpty;
  await chrome.storage.local.set({ emptyWatermarks: allEmpty });
}

async function openOrReuseTab(provider) {
  const cfg = PROVIDERS[provider];
  const existing = await chrome.tabs.query({ url: cfg.hostPattern });
  if (existing.length > 0 && existing[0].id != null) {
    providerTabs[provider] = existing[0].id;
    providerState[provider].tabId = existing[0].id;
    return existing[0].id;
  }
  const tab = await chrome.tabs.create({ url: cfg.url, active: false });
  providerTabs[provider] = tab.id;
  providerState[provider].tabId = tab.id;
  return tab.id;
}

function sendTabMessage(tabId, msg) {
  return new Promise((resolve) => {
    chrome.tabs.sendMessage(tabId, msg, (resp) => {
      if (chrome.runtime.lastError) {
        resolve(null);
      } else {
        resolve(resp);
      }
    });
  });
}

async function waitForTabReady(tabId, timeoutMs = 15000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    const resp = await sendTabMessage(tabId, { type: 'CHECK_AUTH' });
    if (resp != null) return resp;
    await new Promise((r) => setTimeout(r, 500));
  }
  return null;
}

async function probeAndSyncProvider(provider, tabId) {
  await ensureStateHydrated();
  providerState[provider].status = 'opening';
  providerState[provider].tabId = tabId;
  providerState[provider].detail = `Checking ${PROVIDERS[provider].name} sign-in...`;
  broadcastState();

  const auth = await waitForTabReady(tabId);
  if (!auth) {
    providerState[provider].status = 'signed_out';
    providerState[provider].signedIn = false;
    providerState[provider].detail = `Open ${PROVIDERS[provider].name} tab to finish loading or sign in.`;
    broadcastState();
    watchTabUntilSignedIn(provider, tabId);
    return;
  }

  if (!auth.signedIn) {
    providerState[provider].status = 'signed_out';
    providerState[provider].signedIn = false;
    providerState[provider].detail =
      auth.hint || `Sign in to ${PROVIDERS[provider].name} — counting begins automatically.`;
    broadcastState();
    watchTabUntilSignedIn(provider, tabId);
    return;
  }

  providerState[provider].signedIn = true;
  providerState[provider].account = auth.account || null;
  providerState[provider].status = 'discovering';
  providerState[provider].detail = 'Signed in — preparing fast parallel sync...';
  broadcastState();

  const watermarks = await fetchMergedWatermarks(provider);
  await sendTabMessage(tabId, { type: 'START_SYNC', watermarks });
}

const activeLoginPollers = new Set();

function watchTabUntilSignedIn(provider, tabId) {
  if (activeLoginPollers.has(provider)) return;
  activeLoginPollers.add(provider);

  let attempts = 0;
  const poll = async () => {
    attempts++;
    if (attempts > 180) {
      activeLoginPollers.delete(provider);
      return;
    }
    const { consentGranted } = await chrome.storage.local.get('consentGranted');
    if (!consentGranted) {
      activeLoginPollers.delete(provider);
      return;
    }
    const auth = await sendTabMessage(tabId, { type: 'CHECK_AUTH' });
    if (auth?.signedIn) {
      activeLoginPollers.delete(provider);
      await probeAndSyncProvider(provider, tabId);
      return;
    }
    setTimeout(poll, 3500);
  };
  setTimeout(poll, 3500);
}

async function handleConsentAndLaunch(enabledProviders) {
  await ensureStateHydrated();
  await chrome.storage.local.set({
    consentGranted: true,
    enabledProviders,
  });
  await discoverBridge();

  for (const pid of Object.keys(PROVIDERS)) {
    if (enabledProviders[pid] === false) {
      providerState[pid].status = 'idle';
      providerState[pid].detail = 'Disabled';
      continue;
    }
    const tabId = await openOrReuseTab(pid);
    probeAndSyncProvider(pid, tabId);
  }
  broadcastState();
}

async function handleRawConversationsBatch(
  provider,
  account,
  rawConversations,
  emptyConvIds = [],
) {
  await ensureStateHydrated();
  if (Array.isArray(emptyConvIds) && emptyConvIds.length > 0) {
    await recordEmptyWatermarks(provider, emptyConvIds);
  }
  if (!Array.isArray(rawConversations) || rawConversations.length === 0) {
    return { ok: true, accepted: 0 };
  }

  // Exact o200k_base BPE tokenization runs here in the service worker;
  // raw prompt/reply strings are discarded immediately after computing numeric ledgers!
  const ledgers = [];
  const discoveredEmpty = [];
  let batchTokens = 0;
  for (const rawConv of rawConversations) {
    const ledger = computeConversationLedger(provider, rawConv);
    if (ledger && ledger.turns.length > 0) {
      ledgers.push(ledger);
      for (const t of ledger.turns) {
        batchTokens += (t.input || 0) + (t.cache_read || 0) + (t.output || 0);
      }
    } else if (rawConv?.convId) {
      discoveredEmpty.push({
        id: String(rawConv.convId),
        updatedAt: Number(rawConv.updatedAt || 0),
      });
    }
  }

  if (discoveredEmpty.length > 0) {
    await recordEmptyWatermarks(provider, discoveredEmpty);
  }

  if (ledgers.length === 0) return { ok: true, accepted: 0 };

  if (!activeBridgePort) await discoverBridge();
  if (!activeBridgePort) {
    providerState[provider].detail =
      'Flex T. laptop app is closed — open Flex T. to receive tokens.';
    broadcastState();
    return { ok: false, error: 'bridge_offline' };
  }

  try {
    const resp = await fetch(`http://127.0.0.1:${activeBridgePort}/v1/ext/ingest`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-FlexT-Extension': '1',
      },
      body: JSON.stringify({
        provider,
        account,
        conversations: ledgers,
      }),
    });
    if (!resp.ok) {
      return { ok: false, error: `http_${resp.status}` };
    }
    const data = await resp.json();

    // Update watermarks locally so unchanged historical chats aren't re-fetched
    const st = await chrome.storage.local.get('watermarks');
    const allWm = st.watermarks || {
      chatgpt_web: {},
      claude_web: {},
      gemini_web: {},
    };
    const pWm = { ...(allWm[provider] || {}) };
    for (const l of ledgers) {
      pWm[l.conv_id] = Math.max(Number(pWm[l.conv_id] || 0), Number(l.updated_at || 0));
    }
    allWm[provider] = pWm;
    await chrome.storage.local.set({ watermarks: allWm });

    providerState[provider].tokensSynced += batchTokens;
    broadcastState();
    return data;
  } catch (err) {
    activeBridgePort = null;
    bridgeInfo = { connected: false, port: null, pc: null };
    broadcastState();
    return { ok: false, error: String(err) };
  }
}

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg?.type === 'BG_SLEEP') {
    const delayMs = Math.max(50, Math.min(Number(msg.ms) || 500, 15000));
    setTimeout(() => sendResponse({ ok: true }), delayMs);
    return true;
  }

  if (msg?.type === 'GET_STATE') {
    (async () => {
      await ensureStateHydrated();
      const st = await chrome.storage.local.get([
        'consentGranted',
        'enabledProviders',
      ]);
      await discoverBridge();
      sendResponse({
        consentGranted: Boolean(st.consentGranted),
        enabledProviders: st.enabledProviders || {
          chatgpt_web: true,
          claude_web: true,
          gemini_web: true,
        },
        bridge: bridgeInfo,
        providers: providerState,
      });
    })();
    return true;
  }

  if (msg?.type === 'GRANT_CONSENT') {
    handleConsentAndLaunch(
      msg.enabledProviders || {
        chatgpt_web: true,
        claude_web: true,
        gemini_web: true,
      },
    ).then(() => sendResponse({ ok: true }));
    return true;
  }

  if (msg?.type === 'RESYNC_PROVIDER') {
    (async () => {
      await ensureStateHydrated();
      const pid = msg.provider;
      if (!PROVIDERS[pid]) {
        sendResponse({ ok: false });
        return;
      }
      if (msg.fullReset) {
        const st = await chrome.storage.local.get([
          'watermarks',
          'emptyWatermarks',
        ]);
        const allWm = st.watermarks || {};
        const allEmpty = st.emptyWatermarks || {};
        allWm[pid] = {};
        allEmpty[pid] = {};
        await chrome.storage.local.set({
          watermarks: allWm,
          emptyWatermarks: allEmpty,
        });
      }
      const tabId = await openOrReuseTab(pid);
      await probeAndSyncProvider(pid, tabId);
      sendResponse({ ok: true });
    })();
    return true;
  }

  if (msg?.type === 'FOCUS_PROVIDER_TAB') {
    (async () => {
      await ensureStateHydrated();
      const pid = msg.provider;
      const tabId = providerTabs[pid] || (await openOrReuseTab(pid));
      try {
        const tab = await chrome.tabs.update(tabId, { active: true });
        if (tab?.windowId != null) {
          await chrome.windows.update(tab.windowId, { focused: true });
        }
      } catch {
        const fresh = await openOrReuseTab(pid);
        await chrome.tabs.update(fresh, { active: true });
      }
      sendResponse({ ok: true });
    })();
    return true;
  }

  if (msg?.type === 'PAUSE_PROVIDER') {
    const tabId = providerTabs[msg.provider];
    if (tabId != null) {
      sendTabMessage(tabId, { type: 'PAUSE_SYNC' });
    }
    sendResponse({ ok: true });
    return false;
  }

  if (msg?.type === 'PROVIDER_AUTH_STATE') {
    ensureStateHydrated().then(() => {
      const p = providerState[msg.provider];
      if (p) {
        p.signedIn = Boolean(msg.signedIn);
        p.account = msg.account || p.account;
        if (!msg.signedIn) {
          p.status = 'signed_out';
          p.detail = `Sign in to ${PROVIDERS[msg.provider].name} to start counting.`;
        }
        broadcastState();
      }
    });
    return false;
  }

  if (msg?.type === 'SYNC_PROGRESS') {
    ensureStateHydrated().then(() => {
      const p = providerState[msg.provider];
      if (p) {
        p.status = msg.phase || 'indexing';
        p.done = Number(msg.done || 0);
        p.total = Number(msg.total || 0);
        p.detail = String(msg.detail || '');
        broadcastState();
      }
    });
    return false;
  }

  if (msg?.type === 'SYNC_COMPLETE') {
    ensureStateHydrated().then(() => {
      const p = providerState[msg.provider];
      if (p) {
        p.status = 'synced';
        p.signedIn = true;
        p.account = msg.account || p.account;
        const counted = Number(msg.countedChats ?? msg.totalChats ?? p.done);
        const emptySkipped = Number(msg.emptySkipped || 0);
        p.done = counted;
        p.total = counted;
        p.detail =
          emptySkipped > 0
            ? `${counted} chats synced (${emptySkipped} empty skipped) · Watching live turns`
            : `${counted} chats synced · Watching live turns`;
        broadcastState();
      }
    });
    return false;
  }

  if (msg?.type === 'SYNC_ERROR') {
    ensureStateHydrated().then(() => {
      const p = providerState[msg.provider];
      if (p) {
        p.status = 'error';
        p.detail = String(msg.message || 'Sync error');
        broadcastState();
      }
    });
    return false;
  }

  if (msg?.type === 'RAW_CONVERSATIONS_BATCH') {
    handleRawConversationsBatch(
      msg.provider,
      msg.account || null,
      msg.conversations || [],
      msg.emptyConvIds || [],
    ).then(sendResponse);
    return true;
  }

  return false;
});
