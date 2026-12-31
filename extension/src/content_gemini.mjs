import {
  normalizeGeminiConversation,
  parseBatchExecuteEnvelope,
  parseGeminiListResponse,
  parseGeminiRpcConversation,
} from './parsers/gemini_parser.mjs';
import { runPool, bgSleep, openKeepAlivePort } from './sync_pool.mjs';

const PROVIDER = 'gemini_web';
const FETCH_CONCURRENCY = 6;
const FLUSH_BATCH_SIZE = 15;

let syncRunning = false;
let syncPaused = false;
let liveWatchInstalled = false;
let liveDebounceTimer = null;
let cachedRpcParams = null;

function extractRpcParamsFromHtml(html) {
  if (typeof html !== 'string' || !html) return null;
  const atMatch = html.match(/"SNlM0e":"([^"]+)"/);
  if (!atMatch) return null;
  const blMatch = html.match(/"cfb2h":"([^"]+)"/);
  const emailMatch = html.match(/"oPEP7c":"([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})"/);
  return {
    at: atMatch[1],
    bl: blMatch ? blMatch[1] : '',
    email: emailMatch ? emailMatch[1].toLowerCase() : '',
  };
}

async function resolveRpcParams(forceRefresh = false) {
  if (cachedRpcParams && !forceRefresh) return cachedRpcParams;

  // 1. Read inline WIZ_global_data script directly from DOM (zero network!)
  try {
    const gdScript = document.querySelector('script[data-id="_gd"]')?.textContent || '';
    const fromScript = extractRpcParamsFromHtml(gdScript);
    if (fromScript) {
      cachedRpcParams = fromScript;
      return cachedRpcParams;
    }
    const fromDoc = extractRpcParamsFromHtml(document.documentElement?.innerHTML || '');
    if (fromDoc) {
      cachedRpcParams = fromDoc;
      return cachedRpcParams;
    }
  } catch {}

  // 2. Fetch `/app` HTML with credentials to obtain fresh SNlM0e & cfb2h
  try {
    const resp = await fetch('/app', { credentials: 'include', cache: 'no-store' });
    if (resp.ok) {
      const html = await resp.text();
      const fromFetch = extractRpcParamsFromHtml(html);
      if (fromFetch) {
        cachedRpcParams = fromFetch;
        return cachedRpcParams;
      }
    }
  } catch {}

  return null;
}

async function callBatchExecute(rpcId, innerPayload, params, attempt = 0) {
  const reqId = Math.floor(100000 + Math.random() * 899999);
  const qs = new URLSearchParams({
    rpcids: rpcId,
    'source-path': '/app',
    hl: 'en',
    rt: 'c',
    _reqid: String(reqId),
  });
  if (params.bl) qs.set('bl', params.bl);

  const fReq = JSON.stringify([[[rpcId, JSON.stringify(innerPayload), null, 'generic']]]);
  const body = new URLSearchParams({
    'f.req': fReq,
    at: params.at,
  });

  const resp = await fetch(`/_/BardChatUi/data/batchexecute?${qs.toString()}`, {
    method: 'POST',
    credentials: 'include',
    headers: {
      'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
    },
    body: body.toString(),
  });

  if ((resp.status === 429 || resp.status >= 500) && attempt < 4) {
    const delayMs = Math.max(1200, (attempt + 1) * 1800);
    await bgSleep(delayMs);
    return callBatchExecute(rpcId, innerPayload, params, attempt + 1);
  }
  if ((resp.status === 400 || resp.status === 401 || resp.status === 403) && attempt === 0) {
    const refreshed = await resolveRpcParams(true);
    if (refreshed) {
      return callBatchExecute(rpcId, innerPayload, refreshed, 1);
    }
  }
  if (!resp.ok) return null;
  const rawText = await resp.text();
  return parseBatchExecuteEnvelope(rawText, rpcId);
}

function detectGeminiAccount(rpcParams = null) {
  if (rpcParams?.email) {
    return { key: rpcParams.email, label: rpcParams.email, email: rpcParams.email };
  }
  const accBtn = document.querySelector(
    'a[aria-label*="Google Account:" i], button[aria-label*="Google Account:" i]',
  );
  const label = accBtn?.getAttribute('aria-label') || '';
  const emMatch = label.match(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/);
  if (emMatch) {
    const email = emMatch[0].toLowerCase();
    return { key: email, label: email, email };
  }
  const hasSignInLink = Boolean(
    document.querySelector(
      'a[href*="accounts.google.com/ServiceLogin"], a[aria-label="Sign in"]',
    ),
  );
  if (hasSignInLink) return null;

  const hasPromptBox = Boolean(
    document.querySelector(
      'rich-textarea, [contenteditable="true"][aria-label*="prompt" i], [data-test-id="all-conversations"], conversations-list',
    ),
  );
  if (hasPromptBox || rpcParams?.at) {
    return { key: 'gemini-signed-in', label: 'Gemini Account', email: '' };
  }
  return null;
}

async function checkAuthState() {
  const rpcParams = await resolveRpcParams(false);
  const account = detectGeminiAccount(rpcParams);
  if (account) {
    return { signedIn: true, account };
  }
  return {
    signedIn: false,
    needsLogin: true,
    hint: 'Please sign in to Google Gemini in the opened tab — counting starts automatically once signed in.',
  };
}

function getActiveConvId() {
  const m = window.location.pathname.match(/\/app\/([a-zA-Z0-9_-]+)/);
  return m ? m[1] : null;
}

/**
 * Joins element text pieces with spaces so nested badge spans ("Gemini Neon" + "High")
 * never concatenate into mangled strings like "Gemini NeonHigh".
 */
function cleanElementTextWithSpaces(el) {
  if (!el) return '';
  const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
  const parts = [];
  let node;
  while ((node = walker.nextNode())) {
    const t = (node.nodeValue || '').trim();
    if (t) parts.push(t);
  }
  return parts.join(' ').replace(/\s+/g, ' ').trim();
}

function detectActiveGeminiModel() {
  const badge = document.querySelector(
    '[data-test-id="bard-mode-menu-button"], button[aria-label*="model" i], .logo-pill-label-container',
  );
  const txt = cleanElementTextWithSpaces(badge);
  if (txt && txt.length <= 42) return txt;
  return 'Gemini 2.5 Pro';
}

function extractOpenChatData(convId, fallbackTitle = '') {
  const model = detectActiveGeminiModel();
  const userQueries = Array.from(
    document.querySelectorAll('user-query, [data-test-id="user-query"]'),
  );
  const modelResponses = Array.from(
    document.querySelectorAll('model-response, [data-test-id="model-response"]'),
  );

  const turnCount = Math.max(userQueries.length, modelResponses.length);
  const turns = [];

  for (let i = 0; i < turnCount; i++) {
    const uEl = userQueries[i];
    const mEl = modelResponses[i];

    const userText = uEl ? (uEl.innerText || uEl.textContent || '').trim() : '';
    const userImages = uEl
      ? Array.from(uEl.querySelectorAll('img'))
          .filter((img) => (img.naturalWidth || img.width || 0) >= 48)
          .map((img) => ({
            width: img.naturalWidth || img.width || 512,
            height: img.naturalHeight || img.height || 512,
          }))
      : [];
    const userFiles = uEl
      ? Array.from(
          uEl.querySelectorAll(
            'file-preview, [data-test-id*="file"], a[download], .file-chip',
          ),
        ).map((f) => ({
          name: (f.textContent || '').trim(),
          sizeBytes: 4096,
        }))
      : [];

    let thinkingText = '';
    if (mEl) {
      const thoughtEl = mEl.querySelector(
        'model-thoughts, [data-test-id*="thought"], .thoughts-content',
      );
      if (thoughtEl) {
        thinkingText = (thoughtEl.innerText || thoughtEl.textContent || '').trim();
      }
    }

    const codeBlocks = mEl
      ? Array.from(mEl.querySelectorAll('pre code, code-block code'))
          .map((c) => (c.innerText || c.textContent || '').trim())
          .filter((s) => s.length > 0)
      : [];

    const generatedImages = mEl
      ? Array.from(
          mEl.querySelectorAll(
            'generated-image img, single-image img, [data-test-id*="generated-image"] img, img[src*="googleusercontent.com"]',
          ),
        )
          .filter((img) => (img.naturalWidth || img.width || 0) >= 128)
          .map((img) => ({
            width: img.naturalWidth || img.width || 1024,
            height: img.naturalHeight || img.height || 1024,
          }))
      : [];

    const generatedVideos = mEl
      ? Array.from(mEl.querySelectorAll('video')).map((v) => ({
          durationSec:
            Number.isFinite(v.duration) && v.duration > 0 ? v.duration : 8,
        }))
      : [];

    const generatedFiles = mEl
      ? Array.from(
          mEl.querySelectorAll(
            'immersive-entry-chip, [data-test-id*="canvas"], a[download]',
          ),
        ).map((el) => ({
          name: (el.textContent || 'Canvas document').trim(),
          sizeBytes: 4096,
        }))
      : [];

    let assistantText = '';
    if (mEl) {
      const clone = mEl.cloneNode(true);
      clone
        .querySelectorAll('model-thoughts, [data-test-id*="thought"], .thoughts-content')
        .forEach((n) => n.remove());
      assistantText = (clone.innerText || clone.textContent || '').trim();
    }

    turns.push({
      step: `turn-${i}`,
      model,
      userText,
      userImages,
      userFiles,
      assistantText,
      thinkingText,
      codeBlocks,
      generatedImages,
      generatedVideos,
      generatedFiles,
    });
  }

  const title =
    fallbackTitle ||
    (document.title || '').replace(/\s*[-–|]\s*Google Gemini$/i, '').trim() ||
    (turns[0]?.userText?.slice(0, 60) || 'Gemini chat');

  return {
    convId,
    title,
    model,
    updatedAt: Math.floor(Date.now() / 1000),
    turns,
  };
}

/**
 * Primary fast engine: discovers 100% of Gemini chats via `MaZiqc` RPC and fetches
 * full histories + real timestamps in parallel (`CONCURRENCY = 6`) via `hNvQHb` RPC.
 * Zero DOM scrolling, zero missed virtualized sidebar chats!
 */
async function enumerateGeminiChatsRpc(params, keepAlive) {
  const byId = new Map();
  let cursor = null;
  const seenCursors = new Set();

  for (let page = 0; page < 100 && !syncPaused; page++) {
    const inner = await callBatchExecute('MaZiqc', [100, cursor, [0, null, 1]], params);
    if (!inner) break;
    const { conversations, nextCursor } = parseGeminiListResponse(inner);
    if (conversations.length === 0) break;

    let addedInPage = 0;
    for (const c of conversations) {
      if (!byId.has(c.id)) {
        addedInPage++;
        byId.set(c.id, c);
      } else if (c.updatedAt > byId.get(c.id).updatedAt) {
        byId.get(c.id).updatedAt = c.updatedAt;
      }
    }

    keepAlive?.ping(byId.size, byId.size);
    chrome.runtime.sendMessage({
      type: 'SYNC_PROGRESS',
      provider: PROVIDER,
      phase: 'discovering',
      done: byId.size,
      total: byId.size,
      detail: `Discovered ${byId.size} Gemini chats via fast RPC...`,
    });

    if (addedInPage === 0 || !nextCursor || seenCursors.has(nextCursor)) break;
    seenCursors.add(nextCursor);
    cursor = nextCursor;
  }

  return Array.from(byId.values());
}

async function fetchSingleGeminiChatRpc(meta, params, account) {
  const rawId = meta.rawId || `c_${String(meta.id).replace(/^c_/, '')}`;
  const inner = await callBatchExecute(
    'hNvQHb',
    [rawId, 500, null, 1, [0], [4], null, 1],
    params,
  );
  if (!inner) return null;
  return parseGeminiRpcConversation(inner, meta, account);
}

async function runFullHistorySync(watermarks = {}) {
  if (syncRunning) return;
  syncRunning = true;
  syncPaused = false;
  const keepAlive = openKeepAlivePort(PROVIDER);

  try {
    const rpcParams = await resolveRpcParams(false);
    const account = detectGeminiAccount(rpcParams);
    if (!account) {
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
      account,
    });

    chrome.runtime.sendMessage({
      type: 'SYNC_PROGRESS',
      provider: PROVIDER,
      phase: 'discovering',
      done: 0,
      total: 0,
      detail: 'Loading complete Gemini conversation history...',
    });

    let allConvs = rpcParams ? await enumerateGeminiChatsRpc(rpcParams, keepAlive) : [];

    // Ensure currently open chat is always included
    const activeId = getActiveConvId();
    if (activeId && !allConvs.some((c) => c.id === activeId)) {
      allConvs.unshift({
        id: activeId,
        rawId: `c_${activeId}`,
        title: '',
        updatedAt: Math.floor(Date.now() / 1000),
      });
    }

    if (allConvs.length > 0 && rpcParams) {
      const toFetch = allConvs.filter((c) => {
        const prev = Number(watermarks[c.id] || 0);
        return prev <= 0 || (c.updatedAt > 0 && c.updatedAt > prev + 1);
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
            ? `All ${allConvs.length} Gemini chats are up to date`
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
          sendBatchToBackground(convsSlice, account, emptySlice),
        );
      }

      await runPool(
        toFetch,
        FETCH_CONCURRENCY,
        async (item) => {
          let normalized = await fetchSingleGeminiChatRpc(item, rpcParams, account);
          if ((!normalized || normalized.turns.length === 0) && getActiveConvId() === item.id) {
            normalized = normalizeGeminiConversation(
              extractOpenChatData(item.id, item.title),
              account,
            );
          }

          if (normalized && normalized.turns.length > 0) {
            pendingBatch.push(normalized);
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
        account,
      });
      return;
    }

    // Fallback: if Google changes RPC format, extract currently open chat cleanly
    let fallbackCounted = 0;
    if (activeId) {
      const rawData = extractOpenChatData(activeId);
      const normalized = normalizeGeminiConversation(rawData, account);
      if (normalized && normalized.turns.length > 0) {
        await sendBatchToBackground([normalized], account);
        fallbackCounted = 1;
      }
    }
    chrome.runtime.sendMessage({
      type: 'SYNC_COMPLETE',
      provider: PROVIDER,
      totalChats: fallbackCounted,
      countedChats: fallbackCounted,
      account,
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

function installLiveWatcher() {
  if (liveWatchInstalled) return;
  liveWatchInstalled = true;
  let lastLen = 0;

  const scheduleSync = () => {
    clearTimeout(liveDebounceTimer);
    liveDebounceTimer = setTimeout(async () => {
      const { consentGranted } = await chrome.storage.local.get('consentGranted');
      if (!consentGranted || syncRunning) return;
      const cid = getActiveConvId();
      if (!cid) return;
      if (document.querySelector('button[aria-label*="Stop" i]')) {
        scheduleSync();
        return;
      }
      const rpcParams = await resolveRpcParams(false);
      const account = detectGeminiAccount(rpcParams);
      if (!account) return;

      // Prefer fast RPC fetch for complete turns + exact timestamps, fallback to DOM
      let normalized = rpcParams
        ? await fetchSingleGeminiChatRpc(
            { id: cid, rawId: `c_${cid}`, model: detectActiveGeminiModel() },
            rpcParams,
            account,
          )
        : null;
      if (!normalized || normalized.turns.length === 0) {
        normalized = normalizeGeminiConversation(extractOpenChatData(cid), account);
      }
      if (normalized && normalized.turns.length > 0) {
        await sendBatchToBackground([normalized], account);
      }
    }, 1800);
  };

  const obs = new MutationObserver(() => {
    const main = document.querySelector('main') || document.body;
    const len = main?.innerText?.length || 0;
    if (Math.abs(len - lastLen) > 25) {
      lastLen = len;
      scheduleSync();
    }
  });

  if (document.body) {
    obs.observe(document.body, { childList: true, subtree: true });
  }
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
  if (st?.consentGranted && st?.enabledProviders?.gemini_web !== false) {
    installLiveWatcher();
  }
});
