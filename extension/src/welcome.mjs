const PROVIDER_META = [
  { id: 'chatgpt_web', name: 'ChatGPT Web', color: 'var(--chatgpt)' },
  { id: 'claude_web', name: 'Claude Web', color: 'var(--claude)' },
  { id: 'gemini_web', name: 'Gemini Web', color: 'var(--gemini)' },
];

const bridgePill = document.getElementById('bridge-pill');
const consentSection = document.getElementById('consent-section');
const syncSection = document.getElementById('sync-section');
const loginHintBanner = document.getElementById('login-hint-banner');
const providersContainer = document.getElementById('providers-container');
const totalTokensLabel = document.getElementById('total-tokens-label');

function formatTokens(n) {
  const v = Number(n || 0);
  if (v >= 1e9) return `${(v / 1e9).toFixed(2)}B`;
  if (v >= 1e6) return `${(v / 1e6).toFixed(1)}M`;
  if (v >= 1e3) return `${(v / 1e3).toFixed(1)}K`;
  return String(Math.round(v));
}

function renderBridge(bridge) {
  if (bridge?.connected) {
    bridgePill.className = 'pill ok';
    bridgePill.innerHTML = `<span class="dot"></span><span>Connected to ${escapeHtml(bridge.pc || 'Flex T.')}</span>`;
  } else {
    bridgePill.className = 'pill warn';
    bridgePill.innerHTML = `<span class="dot"></span><span>Open Flex T. on your laptop</span>`;
  }
}

function badgeForStatus(st) {
  switch (st) {
    case 'synced':
      return ['ok', 'Live & Synced'];
    case 'signed_out':
      return ['warn', 'Sign In Needed'];
    case 'discovering':
    case 'indexing':
    case 'opening':
      return ['info', 'Syncing...'];
    case 'error':
      return ['warn', 'Retry Needed'];
    default:
      return ['', 'Standby'];
  }
}

function renderProviders(providers = {}) {
  let anySignedOut = false;
  let totalTokens = 0;

  providersContainer.innerHTML = '';
  for (const meta of PROVIDER_META) {
    const p = providers[meta.id] || {};
    totalTokens += Number(p.tokensSynced || 0);
    if (p.status === 'signed_out') anySignedOut = true;

    const [cls, label] = badgeForStatus(p.status);
    const pct =
      p.total > 0
        ? Math.min(100, Math.round((Number(p.done || 0) / p.total) * 100))
        : p.status === 'synced'
          ? 100
          : p.status === 'discovering'
            ? 15
            : 0;

    const card = document.createElement('div');
    card.className = 'provider-card';
    card.innerHTML = `
      <div class="provider-top">
        <div class="row-left">
          <span class="swatch" style="background: ${meta.color};"></span>
          <div>
            <div class="row-title">${meta.name}${p.account?.label ? ` · <span style="color:var(--muted);font-weight:500;">${escapeHtml(p.account.label)}</span>` : ''}</div>
            <div class="row-sub">${escapeHtml(p.detail || 'Ready')}</div>
          </div>
        </div>
        <span class="pill ${cls}"><span class="dot"></span><span>${label}</span></span>
      </div>
      ${
        p.status === 'discovering' || p.status === 'indexing' || p.status === 'synced'
          ? `<div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div>`
          : ''
      }
      <div class="provider-actions">
        ${
          p.status === 'signed_out'
            ? `<button class="btn warn" data-action="focus" data-provider="${meta.id}">Open Tab to Sign In →</button>`
            : `<button class="btn secondary" data-action="focus" data-provider="${meta.id}">Open Tab</button>`
        }
        <button class="btn secondary" data-action="resync" data-provider="${meta.id}">Sync History</button>
        ${
          p.status === 'indexing' || p.status === 'discovering'
            ? `<button class="btn secondary" data-action="pause" data-provider="${meta.id}">Pause</button>`
            : ''
        }
      </div>
    `;
    providersContainer.appendChild(card);
  }

  loginHintBanner.classList.toggle('hidden', !anySignedOut);
  totalTokensLabel.textContent = `${formatTokens(totalTokens)} tokens synced this session`;
}

function escapeHtml(s) {
  return String(s || '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
}

function applyState(state) {
  renderBridge(state.bridge);
  if (state.consentGranted) {
    consentSection.classList.add('hidden');
    syncSection.classList.remove('hidden');
    renderProviders(state.providers);
  } else {
    consentSection.classList.remove('hidden');
    syncSection.classList.add('hidden');
  }
}

async function refreshState() {
  const state = await chrome.runtime.sendMessage({ type: 'GET_STATE' });
  if (state) applyState(state);
}

document.getElementById('agree-btn').addEventListener('click', async () => {
  const enabledProviders = {
    chatgpt_web: document.getElementById('chk-chatgpt').checked,
    claude_web: document.getElementById('chk-claude').checked,
    gemini_web: document.getElementById('chk-gemini').checked,
  };
  await chrome.runtime.sendMessage({
    type: 'GRANT_CONSENT',
    enabledProviders,
  });
  await refreshState();
});

document.getElementById('resync-all-btn').addEventListener('click', async () => {
  for (const meta of PROVIDER_META) {
    await chrome.runtime.sendMessage({
      type: 'RESYNC_PROVIDER',
      provider: meta.id,
    });
  }
});

document.getElementById('refresh-bridge-btn').addEventListener('click', refreshState);

providersContainer.addEventListener('click', async (ev) => {
  const btn = ev.target.closest('button[data-action]');
  if (!btn) return;
  const action = btn.dataset.action;
  const provider = btn.dataset.provider;
  if (action === 'focus') {
    await chrome.runtime.sendMessage({ type: 'FOCUS_PROVIDER_TAB', provider });
  } else if (action === 'resync') {
    await chrome.runtime.sendMessage({ type: 'RESYNC_PROVIDER', provider });
  } else if (action === 'pause') {
    await chrome.runtime.sendMessage({ type: 'PAUSE_PROVIDER', provider });
  }
});

chrome.runtime.onMessage.addListener((msg) => {
  if (msg?.type === 'STATE_UPDATE') {
    renderBridge(msg.bridge);
    renderProviders(msg.providers);
  }
});

refreshState();
setInterval(refreshState, 4000);
