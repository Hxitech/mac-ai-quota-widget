(() => {
  "use strict";

  globalThis.__localQuotaContentScriptLoaded = true;
  const reader = globalThis.__localQuotaReader;
  if (!reader) return;

  let lastSignature = "";
  let inFlight = false;
  let settleTimer = null;

  async function pushReading(maxAttempts = 12) {
    if (inFlight) return;
    inFlight = true;
    try {
      const payload = await reader.readPage(document, location, { maxAttempts, intervalMs: 400 });
      if (!payload) return;
      const sig = payload.kind === "balance"
        ? JSON.stringify([payload.kind, payload.provider, payload.status, payload.currency, payload.amount])
        : JSON.stringify([payload.provider, payload.status, payload.windows]);
      if (sig === lastSignature && payload.status !== "ok") return;
      lastSignature = sig;
      chrome.runtime.sendMessage({ action: "page-reading", payload }).catch(() => {});
    } finally {
      inFlight = false;
    }
  }

  pushReading(14);

  const observer = new MutationObserver(() => {
    clearTimeout(settleTimer);
    settleTimer = setTimeout(() => {
      pushReading(3);
    }, 600);
  });

  if (document.body) {
    observer.observe(document.body, { childList: true, subtree: true, characterData: true });
    setTimeout(() => observer.disconnect(), 20_000);
  }
})();
