import { normalizeGeminiConversation } from './parsers/gemini_parser.mjs';

const PROVIDER = 'gemini_web';
let syncRunning = false;
let syncPaused = false;
let liveWatchInstalled = false;
let liveDebounceTimer = null;

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function detectGeminiAccount() {
  // 1. Google Account button aria-label: "Google Account: Name (user@example.com)"
  const accBtn = document.querySelector(
    'a[aria-label*="Google Account:" i], button[aria-label*="Google Account:" i]',
  );
  const label = accBtn?.getAttribute('aria-label') || '';
  const emMatch = label.match(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/);
  if (emMatch) {
    const email = emMatch[0].toLowerCase();
    return { key: email, label: email, email };
  }
  // 2. Check inline account text if visible
  const hasSignInLink = Boolean(
    document.querySelector(
      'a[href*="accounts.google.com/ServiceLogin"], a[aria-label="Sign in"]',
    ),
  );
  if (hasSignInLink) return null;

  // Check if Gemini chat UI is loaded (sidebar / prompt box)
  const hasPromptBox = Boolean(
    document.querySelector(
      'rich-textarea, [contenteditable="true"][aria-label*="prompt" i], [data-test-id="all-conversations"], conversations-list',
    ),
  );
  if (hasPromptBox) {
    return { key: 'gemini-signed-in', label: 'Gemini Account', email: '' };
  }
  return null;
}

async function checkAuthState() {
  const account = detectGeminiAccount();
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

function findSidebarScroller() {
  const candidates = [
    document.querySelector('infinite-scroller[data-test-id="all-conversations"]'),
    document.querySelector('[data-test-id="all-conversations"]'),
    document.querySelector('conversations-list'),
    document.querySelector('side-navigation-content'),
    document.querySelector('nav'),
  ].filter(Boolean);

  for (const el of candidates) {
    if (el.scrollHeight > el.clientHeight + 20) return el;
    let cur = el.parentElement;
    while (cur && cur !== document.body) {
      const style = window.getComputedStyle(cur);
      if (
        (style.overflowY === 'auto' || style.overflowY === 'scroll') &&
        cur.scrollHeight > cur.clientHeight + 20
      ) {
        return cur;
      }
      cur = cur.parentElement;
    }
  }
  return candidates[0] || null;
}

function ensureSidebarExpanded() {
  const listVisible = Boolean(
    document.querySelector('a[href*="/app/"], [data-test-id="conversation"]'),
  );
  if (listVisible) return;
  const menuBtn = document.querySelector(
    'button[aria-label*="Main menu" i], button[data-test-id="side-nav-menu-button"]',
  );
  if (menuBtn) menuBtn.click();
}

function collectSidebarConversationLinks() {
  const map = new Map();
  const links = document.querySelectorAll('a[href*="/app/"]');
  for (const a of links) {
    const href = a.getAttribute('href') || '';
    const m = href.match(/\/app\/([a-zA-Z0-9_-]{6,})/);
    if (!m) continue;
    const id = m[1];
    const title = (a.textContent || '').replace(/\s+/g, ' ').trim();
    map.set(id, { id, title, element: a });
  }
  return map;
}

/**
 * Automatically scrolls Gemini's lazy-loaded sidebar and clicks "Show more"
 * until ALL historical chats have been discovered.
 */
async function discoverAllSidebarConversations() {
  ensureSidebarExpanded();
  await sleep(600);

  const discovered = new Map();
  let stableRounds = 0;

  for (let round = 0; round < 150 && stableRounds < 4 && !syncPaused; round++) {
    const prevCount = discovered.size;

    // Click any "Show more" / "More" expansion button in the sidebar
    const buttons = document.querySelectorAll('nav button, side-navigation-content button, conversations-list button');
    for (const btn of buttons) {
      const txt = (btn.textContent || '').trim().toLowerCase();
      if (txt === 'show more' || txt === 'more' || txt === 'load more') {
        try {
          btn.click();
        } catch {}
      }
    }

    const cur = collectSidebarConversationLinks();
    for (const [id, info] of cur.entries()) {
      if (!discovered.has(id) || (!discovered.get(id).title && info.title)) {
        discovered.set(id, info);
      }
    }

    if (discovered.size === prevCount) {
      stableRounds++;
    } else {
      stableRounds = 0;
    }

    const scroller = findSidebarScroller();
    if (scroller) {
      scroller.scrollTop = scroller.scrollHeight;
    }

    chrome.runtime.sendMessage({
      type: 'SYNC_PROGRESS',
      provider: PROVIDER,
      phase: 'discovering',
      done: discovered.size,
      total: discovered.size,
      detail: `Loading Gemini sidebar history (${discovered.size} chats found)...`,
    });

    await sleep(450);
  }

  return Array.from(discovered.values());
}

function findChatThreadScroller() {
  const candidates = [
    document.querySelector('infinite-scroller.chat-history'),
    document.querySelector('[data-test-id="chat-history-container"]'),
    document.querySelector('chat-window-content infinite-scroller'),
    document.querySelector('main infinite-scroller'),
    document.querySelector('main'),
  ].filter(Boolean);

  for (const el of candidates) {
    if (el.scrollHeight > el.clientHeight + 20) return el;
  }
  return candidates[0] || document.scrollingElement;
}

function countRenderedTurns() {
  const userNodes = document.querySelectorAll(
    'user-query, [data-test-id="user-query"], .query-text',
  );
  const modelNodes = document.querySelectorAll(
    'model-response, [data-test-id="model-response"], response-container',
  );
  return Math.max(userNodes.length, modelNodes.length);
}

/**
 * Reverse-scrolls the active Gemini conversation all the way to the top until
 * lazy-loaded older turns stop mounting, ensuring 100% of a long single chat is loaded.
 */
async function hydrateEntireOpenChat() {
  await sleep(600);
  const scroller = findChatThreadScroller();
  if (!scroller) return;

  let stable = 0;
  let lastTurns = 0;
  let lastHeight = 0;

  for (let i = 0; i < 45 && stable < 3 && !syncPaused; i++) {
    scroller.scrollTop = 0;
    await sleep(420);
    const curTurns = countRenderedTurns();
    const curHeight = scroller.scrollHeight;
    if (curTurns === lastTurns && Math.abs(curHeight - lastHeight) < 40) {
      stable++;
    } else {
      stable = 0;
      lastTurns = curTurns;
      lastHeight = curHeight;
    }
  }

  // Safely expand any collapsed "Show thinking" toggles (read-only UI toggles)
  const thoughtToggles = document.querySelectorAll(
    'model-thoughts button[aria-expanded="false"], button[aria-label*="Show thinking" i]',
  );
  for (const btn of thoughtToggles) {
    try {
      btn.click();
    } catch {}
  }
  if (thoughtToggles.length > 0) {
    await sleep(300);
  }
}

function detectActiveGeminiModel() {
  const badge = document.querySelector(
    '[data-test-id="bard-mode-menu-button"], button[aria-label*="model" i], .logo-pill-label-container',
  );
  const txt = (badge?.textContent || '').replace(/\s+/g, ' ').trim();
  if (txt && txt.length <= 40) return txt;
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
      // Clone to exclude thinking drawer text from visible assistantText so thinking isn't double-counted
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

async function waitForConvNavigation(targetId, timeoutMs = 8000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    if (getActiveConvId() === targetId && countRenderedTurns() > 0) {
      return true;
    }
    await sleep(250);
  }
  return getActiveConvId() === targetId;
}

async function runFullHistorySync(watermarks = {}) {
  if (syncRunning) return;
  syncRunning = true;
  syncPaused = false;

  try {
    const account = detectGeminiAccount();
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

    const allLinks = await discoverAllSidebarConversations();
    const activeId = getActiveConvId();
    if (activeId && !allLinks.some((c) => c.id === activeId)) {
      allLinks.unshift({ id: activeId, title: '', element: null });
    }

    const toHydrate = allLinks.filter((c) => !watermarks[c.id]);
    const alreadySynced = allLinks.length - toHydrate.length;

    chrome.runtime.sendMessage({
      type: 'SYNC_PROGRESS',
      provider: PROVIDER,
      phase: 'indexing',
      done: alreadySynced,
      total: allLinks.length,
      detail:
        toHydrate.length === 0
          ? `All ${allLinks.length} Gemini chats are synced`
          : `Hydrating ${toHydrate.length} Gemini chats (${allLinks.length} total)...`,
    });

    let processed = 0;
    for (const item of toHydrate) {
      if (syncPaused) break;

      // Navigate via SPA sidebar link click (fast, no reload!)
      if (getActiveConvId() !== item.id) {
        const liveLink =
          document.querySelector(`a[href*="/app/${item.id}"]`) || item.element;
        if (liveLink && document.contains(liveLink)) {
          liveLink.click();
          await waitForConvNavigation(item.id, 7000);
        } else {
          // Skip chats not clickable in SPA without forcing a full page reload that aborts script
          processed++;
          continue;
        }
      }

      await hydrateEntireOpenChat();
      const rawData = extractOpenChatData(item.id, item.title);
      const normalized = normalizeGeminiConversation(rawData, account);

      if (normalized && normalized.turns.length > 0) {
        await sendBatchToBackground([normalized], account);
      }

      processed++;
      chrome.runtime.sendMessage({
        type: 'SYNC_PROGRESS',
        provider: PROVIDER,
        phase: 'indexing',
        done: alreadySynced + processed,
        total: allLinks.length,
        detail: item.title || `Chat ${processed}/${toHydrate.length}`,
      });
      await sleep(350);
    }

    chrome.runtime.sendMessage({
      type: 'SYNC_COMPLETE',
      provider: PROVIDER,
      totalChats: allLinks.length,
      account,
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
      const account = detectGeminiAccount();
      if (!account) return;
      const rawData = extractOpenChatData(cid);
      const normalized = normalizeGeminiConversation(rawData, account);
      if (normalized && normalized.turns.length > 0) {
        await sendBatchToBackground([normalized], account);
      }
    }, 2000);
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
