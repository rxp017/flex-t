const PROVIDER_META = [
  { id: 'chatgpt_web', name: 'ChatGPT', color: 'var(--chatgpt)' },
  { id: 'claude_web', name: 'Claude', color: 'var(--claude)' },
  { id: 'gemini_web', name: 'Gemini', color: 'var(--gemini)' },
];

const bridgeEl = document.getElementById('popup-bridge');
const consentEl = document.getElementById('popup-consent');
const statusEl = document.getElementById('popup-status');
const listEl = document.getElementById('popup-list');

function escapeHtml(s) {
  return String(s || '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
}

function render(state) {
  if (state.bridge?.connected) {
    bridgeEl.className = 'pill ok';
    bridgeEl.innerHTML = `<span class="dot"></span><span>Connected · ${escapeHtml(state.bridge.pc || 'PC')}</span>`;
  } else {
    bridgeEl.className = 'pill warn';
    bridgeEl.innerHTML = `<span class="dot"></span><span>Open Flex T. on laptop</span>`;
  }

  if (!state.consentGranted) {
    consentEl.classList.remove('hidden');
    statusEl.classList.add('hidden');
    return;
  }

  consentEl.classList.add('hidden');
  statusEl.classList.remove('hidden');
  listEl.innerHTML = '';

  const providers = state.providers || {};
  for (const meta of PROVIDER_META) {
    const p = providers[meta.id] || {};
    const isSignedOut = p.status === 'signed_out';
    const row = document.createElement('div');
    row.className = 'row';
    row.style.padding = '10px 12px';
    row.innerHTML = `
      <div class="row-left">
        <span class="swatch" style="background:${meta.color};"></span>
        <div style="min-width:0;">
          <div class="row-title" style="font-size:13px;">${meta.name}</div>
          <div class="row-sub" style="font-size:11px;">${escapeHtml(p.detail || 'Ready')}</div>
        </div>
      </div>
      ${
        isSignedOut
          ? `<button class="btn warn" data-focus="${meta.id}">Sign In</button>`
          : `<button class="btn secondary" data-resync="${meta.id}">${p.status === 'synced' ? 'Synced' : 'Sync'}</button>`
      }
    `;
    listEl.appendChild(row);
  }
}

async function load() {
  const state = await chrome.runtime.sendMessage({ type: 'GET_STATE' });
  if (state) render(state);
}

document.getElementById('open-setup-btn').addEventListener('click', () => {
  chrome.tabs.create({ url: chrome.runtime.getURL('welcome.html') });
  window.close();
});

document.getElementById('popup-open-welcome').addEventListener('click', () => {
  chrome.tabs.create({ url: chrome.runtime.getURL('welcome.html') });
  window.close();
});

document.getElementById('popup-sync-all').addEventListener('click', async () => {
  for (const m of PROVIDER_META) {
    await chrome.runtime.sendMessage({ type: 'RESYNC_PROVIDER', provider: m.id });
  }
  await load();
});

listEl.addEventListener('click', async (ev) => {
  const focusBtn = ev.target.closest('button[data-focus]');
  if (focusBtn) {
    await chrome.runtime.sendMessage({
      type: 'FOCUS_PROVIDER_TAB',
      provider: focusBtn.dataset.focus,
    });
    window.close();
    return;
  }
  const syncBtn = ev.target.closest('button[data-resync]');
  if (syncBtn) {
    await chrome.runtime.sendMessage({
      type: 'RESYNC_PROVIDER',
      provider: syncBtn.dataset.resync,
    });
    await load();
  }
});

chrome.runtime.onMessage.addListener((msg) => {
  if (msg?.type === 'STATE_UPDATE') {
    render({ consentGranted: true, bridge: msg.bridge, providers: msg.providers });
  }
});

load();
