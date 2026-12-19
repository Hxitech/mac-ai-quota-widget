"use strict";

const alarmName = "localQuotaAutoSync";
const settingsKey = "syncSettings";
const readingsKey = "lastReadings";
const nativeHost = "com.localquotapanel.bridge";
const CURRENT_SETTINGS_VERSION = 2;

const PROVIDERS = {
  gemini: {
    kind: "quota",
    origin: "https://gemini.google.com",
    url: "https://gemini.google.com/usage",
    path: /^(?:\/u\/\d+)?\/usage\/?$/,
    queryPatterns: ["https://gemini.google.com/usage*", "https://gemini.google.com/u/*/usage*"],
  },
  minimax: {
    kind: "quota",
    origin: "https://platform.minimax.cn",
    url: "https://platform.minimax.cn/console/usage",
    path: /^\/console\/usage\/?$/,
    queryPatterns: ["https://platform.minimax.cn/console/usage*"],
  },
  openai: {
    kind: "balance",
    origin: "https://platform.openai.com",
    url: "https://platform.openai.com/settings/organization/billing/overview",
    path: /^\/settings\/organization\/billing(?:\/overview)?\/?$/,
    queryPatterns: ["https://platform.openai.com/settings/organization/billing*"],
  },
};

const DEFAULT_SETTINGS = {
  autoSyncGemini: true,
  autoSyncMiniMax: false,
  autoSyncOpenAI: false,
  backgroundTab: false,
  intervalMinutes: 15,
  settingsVersion: CURRENT_SETTINGS_VERSION,
};

function normalizeInterval(value) {
  const n = Math.round(Number(value));
  if (!Number.isFinite(n) || n < 5) return 15;
  return Math.min(180, n);
}

function providerForUrl(url) {
  try {
    const page = new URL(url);
    for (const [id, spec] of Object.entries(PROVIDERS)) {
      if (page.origin === spec.origin && spec.path.test(page.pathname)) {
        return { id, pathname: page.pathname };
      }
    }
  } catch { /* ignore */ }
  return undefined;
}

function emptyPayload(providerId, status) {
  const spec = PROVIDERS[providerId];
  if (spec?.kind === "balance") {
    return { kind: "balance", provider: providerId, observedAt: new Date().toISOString(), status };
  }
  return { provider: providerId, observedAt: new Date().toISOString(), status, windows: [] };
}

function createSyncManager(api, wait = ms => new Promise(resolve => setTimeout(resolve, ms))) {
  const local = api.storage.local;
  const inFlight = new Map();
  const pendingWaiters = new Map();

  async function getSettings() {
    const stored = (await local.get(settingsKey))[settingsKey];
    if (!stored || typeof stored !== "object") {
      return { ...DEFAULT_SETTINGS };
    }
    if ((stored.settingsVersion || 1) < CURRENT_SETTINGS_VERSION) {
      const migrated = {
        ...DEFAULT_SETTINGS,
        ...stored,
        // Disable disruptive unsolicited background tab creation on upgrade from v1 defaults.
        backgroundTab: false,
        intervalMinutes: Math.max(15, normalizeInterval(stored.intervalMinutes)),
        settingsVersion: CURRENT_SETTINGS_VERSION,
      };
      await local.set({ [settingsKey]: migrated });
      return migrated;
    }
    return {
      ...DEFAULT_SETTINGS,
      ...stored,
      intervalMinutes: normalizeInterval(stored.intervalMinutes),
      settingsVersion: CURRENT_SETTINGS_VERSION,
    };
  }

  async function saveSettings(patch) {
    const current = await getSettings();
    const merged = {
      ...current,
      ...patch,
      settingsVersion: CURRENT_SETTINGS_VERSION,
    };
    merged.intervalMinutes = normalizeInterval(merged.intervalMinutes);
    await local.set({ [settingsKey]: merged });
    await configureAlarm(merged);
    return merged;
  }

  async function getLastReadings() {
    return (await local.get(readingsKey))[readingsKey] || {};
  }

  async function recordReading(payload, delivered) {
    const current = await getLastReadings();
    current[payload.provider] = {
      ...payload,
      delivered,
      syncedAt: new Date().toISOString(),
    };
    await local.set({ [readingsKey]: current });
  }

  async function sendToMac(payload) {
    try {
      const response = await api.runtime.sendNativeMessage(nativeHost, payload);
      return response?.ok === true;
    } catch {
      return false;
    }
  }

  async function publish(payload) {
    if (!payload || !PROVIDERS[payload.provider]) {
      return { status: "error", delivered: false };
    }
    const delivered = await sendToMac(payload);
    await recordReading(payload, delivered);

    const waiter = pendingWaiters.get(payload.provider);
    if (waiter && (payload.status === "ok" || payload.status === "loginRequired")) {
      waiter({ payload, delivered });
    }
    return { status: payload.status, delivered, payload };
  }

  async function configureAlarm(settings) {
    const anyEnabled = Boolean(settings.autoSyncGemini || settings.autoSyncMiniMax || settings.autoSyncOpenAI);
    if (!anyEnabled) {
      await api.alarms.clear(alarmName);
      return;
    }
    const minutes = normalizeInterval(settings.intervalMinutes);
    await api.alarms.create(alarmName, { delayInMinutes: minutes, periodInMinutes: minutes });
  }

  async function findExistingTab(providerId) {
    const spec = PROVIDERS[providerId];
    if (!spec) return undefined;
    try {
      const tabs = await api.tabs.query({ url: spec.queryPatterns });
      return tabs.find(t => providerForUrl(t.url)?.id === providerId);
    } catch {
      return undefined;
    }
  }

  async function findVisibleNormalWindow() {
    if (!api.windows?.getAll) return { available: true, windowId: undefined };
    try {
      const windows = await api.windows.getAll({ windowTypes: ["normal"] });
      const visible = windows.filter(w => w.state !== "minimized");
      if (!visible.length) return { available: false, windowId: undefined };
      const chosen = visible.find(w => w.focused) || visible[0];
      return { available: true, windowId: chosen.id };
    } catch {
      return { available: false, windowId: undefined };
    }
  }

  async function waitForTabComplete(tabId, maxChecks = 24) {
    for (let i = 0; i < maxChecks; i += 1) {
      await wait(450);
      try {
        const tab = await api.tabs.get(tabId);
        if (tab?.status === "complete") return tab;
      } catch {
        return undefined;
      }
    }
    return undefined;
  }

  async function executeReadOnTab(tabId) {
    try {
      const results = await api.scripting.executeScript({
        target: { tabId },
        func: async () => {
          if (globalThis.__localQuotaReader?.readPage) {
            return await globalThis.__localQuotaReader.readPage(document, location, { maxAttempts: 12, intervalMs: 400 });
          }
          return undefined;
        },
      });
      const existing = results?.[0]?.result;
      if (existing) return existing;
    } catch { /* fallback to injecting reader.js */ }

    try {
      const [reading] = await api.scripting.executeScript({
        target: { tabId },
        files: ["reader.js"],
      });
      return reading?.result;
    } catch {
      return undefined;
    }
  }

  async function syncProvider(providerId, { allowBackgroundTab = false, reloadExisting = true, fromUserAction = false } = {}) {
    if (!PROVIDERS[providerId]) return { status: "error", delivered: false };
    if (inFlight.has(providerId)) return inFlight.get(providerId);

    const job = (async () => {
      const existing = await findExistingTab(providerId);
      if (existing) {
        if (reloadExisting) {
          try {
            await api.tabs.reload(existing.id);
            await waitForTabComplete(existing.id, 20);
          } catch { /* tab may have closed */ }
        }
        const payload = await executeReadOnTab(existing.id);
        if (payload?.provider === providerId) {
          return publish(payload);
        }
        return publish(emptyPayload(providerId, "unavailable"));
      }

      if (!allowBackgroundTab) {
        return { status: "noTab", delivered: false };
      }

      // Guard against waking/stealing focus when Chrome has no open normal window during scheduled alarms.
      let targetWindowId;
      if (!fromUserAction) {
        const win = await findVisibleNormalWindow();
        if (!win.available) {
          return { status: "skippedNoWindow", delivered: false };
        }
        targetWindowId = win.windowId;
      }

      let tempTab;
      try {
        const receivedPromise = new Promise(resolve => {
          pendingWaiters.set(providerId, resolve);
        });
        const createOpts = { url: PROVIDERS[providerId].url, active: false };
        if (targetWindowId !== undefined) createOpts.windowId = targetWindowId;
        tempTab = await api.tabs.create(createOpts);
        const loaded = await waitForTabComplete(tempTab.id, 24);
        if (!loaded) {
          return publish(emptyPayload(providerId, "error"));
        }

        const direct = await Promise.race([
          receivedPromise.then(r => ({ fromContent: true, ...r })),
          (async () => {
            const payload = await executeReadOnTab(tempTab.id);
            return { fromContent: false, payload };
          })(),
        ]);

        if (direct.fromContent) {
          return { status: direct.payload.status, delivered: direct.delivered, payload: direct.payload };
        }
        if (direct.payload?.provider === providerId) {
          return publish(direct.payload);
        }
        return publish(emptyPayload(providerId, "unavailable"));
      } catch {
        return publish(emptyPayload(providerId, "error"));
      } finally {
        pendingWaiters.delete(providerId);
        if (tempTab?.id !== undefined) {
          try { await api.tabs.remove(tempTab.id); } catch { /* already closed */ }
        }
      }
    })().finally(() => inFlight.delete(providerId));

    inFlight.set(providerId, job);
    return job;
  }

  async function onAlarm(name) {
    if (name !== alarmName) return;
    const settings = await getSettings();
    const targets = [];
    if (settings.autoSyncGemini) targets.push("gemini");
    if (settings.autoSyncMiniMax) targets.push("minimax");
    if (settings.autoSyncOpenAI) targets.push("openai");
    for (const providerId of targets) {
      await syncProvider(providerId, {
        allowBackgroundTab: Boolean(settings.backgroundTab),
        reloadExisting: true,
        fromUserAction: false,
      });
    }
  }

  async function init() {
    const settings = await getSettings();
    await configureAlarm(settings);
  }

  return { init, getSettings, saveSettings, getLastReadings, publish, syncProvider, onAlarm };
}

if (typeof module === "object") {
  module.exports = { createSyncManager, providerForUrl, alarmName, PROVIDERS, DEFAULT_SETTINGS, normalizeInterval };
} else {
  const manager = createSyncManager(chrome);

  chrome.runtime.onInstalled.addListener(() => { manager.init().catch(() => {}); });
  chrome.runtime.onStartup.addListener(() => { manager.init().catch(() => {}); });
  chrome.alarms.onAlarm.addListener(alarm => { manager.onAlarm(alarm.name).catch(() => {}); });

  chrome.runtime.onMessage.addListener((message, sender, reply) => {
    if (!message || sender.id !== chrome.runtime.id) return false;
    let action;

    if (message.action === "page-reading" && message.payload) {
      const fromUrl = providerForUrl(sender.tab?.url);
      if (fromUrl && fromUrl.id === message.payload.provider) {
        action = manager.publish(message.payload);
      }
    } else if (sender.url === chrome.runtime.getURL("popup.html")) {
      if (message.action === "get-state") {
        action = Promise.all([manager.getSettings(), manager.getLastReadings()])
          .then(([settings, readings]) => ({ settings, readings }));
      } else if (message.action === "save-settings" && message.patch) {
        action = manager.saveSettings(message.patch);
      } else if (message.action === "sync-now" && PROVIDERS[message.provider]) {
        action = manager.syncProvider(message.provider, { allowBackgroundTab: true, reloadExisting: true, fromUserAction: true });
      }
    }

    if (!action) return false;
    action.then(value => reply(value ?? null), () => reply({ status: "error", delivered: false }));
    return true;
  });
}
