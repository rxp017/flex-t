/**
 * Unthrottled parallel worker pool & MV3 keepalive helpers for Flex T. web sync.
 *
 * Avoids Chromium's background-tab `setTimeout` throttling (1s -> 60s/tick) by:
 * 1. Running `concurrency` (default 6) concurrent fetch workers with ZERO
 *    artificial inter-request sleeps.
 * 2. Delegating rate-limit (429) backoff timers to the MV3 service worker
 *    (`BG_SLEEP`) instead of the throttled background tab renderer.
 * 3. Holding an active `chrome.runtime.Port` (`flext-sync`) with heartbeats so
 *    Chrome never terminates the MV3 service worker mid-sync.
 */

export async function runPool(items, concurrency, workerFn, shouldStopFn) {
  if (!Array.isArray(items) || items.length === 0) return;
  const maxWorkers = Math.max(1, Math.min(concurrency || 6, items.length));
  let cursor = 0;

  async function worker() {
    while (cursor < items.length) {
      if (shouldStopFn && shouldStopFn()) return;
      const idx = cursor++;
      if (idx >= items.length) return;
      await workerFn(items[idx], idx);
    }
  }

  const workers = [];
  for (let i = 0; i < maxWorkers; i++) {
    workers.push(worker());
  }
  await Promise.all(workers);
}

export function bgSleep(ms) {
  const safeMs = Math.max(50, Math.min(Number(ms) || 500, 15000));
  if (typeof chrome !== 'undefined' && chrome?.runtime?.sendMessage) {
    return new Promise((resolve) => {
      let settled = false;
      const fallback = setTimeout(() => {
        if (!settled) {
          settled = true;
          resolve();
        }
      }, safeMs + 1500);
      try {
        chrome.runtime.sendMessage({ type: 'BG_SLEEP', ms: safeMs }, () => {
          clearTimeout(fallback);
          if (!settled) {
            settled = true;
            resolve();
          }
        });
      } catch {
        // Fallback timer will resolve
      }
    });
  }
  return new Promise((resolve) => setTimeout(resolve, safeMs));
}

export function openKeepAlivePort(provider) {
  let port = null;
  let closed = false;

  function connect() {
    if (closed) return;
    if (typeof chrome === 'undefined' || !chrome?.runtime?.connect) return;
    try {
      port = chrome.runtime.connect({ name: 'flext-sync' });
      port.onDisconnect.addListener(() => {
        port = null;
        if (!closed) {
          connect();
        }
      });
      port.postMessage({ type: 'HEARTBEAT', provider });
    } catch {
      port = null;
    }
  }

  connect();

  return {
    ping(done = 0, total = 0) {
      if (closed) return;
      if (!port) connect();
      try {
        port?.postMessage({ type: 'HEARTBEAT', provider, done, total });
      } catch {
        port = null;
      }
    },
    close() {
      closed = true;
      try {
        port?.disconnect();
      } catch {}
      port = null;
    },
  };
}
