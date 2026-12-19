const assert = require("node:assert/strict");
const test = require("node:test");
const { createSyncManager, providerForUrl, alarmName, DEFAULT_SETTINGS } = require("./tracker.js");

function makeFixture({ openTabs = [], openWindows = [{ id: 1, type: "normal", state: "normal", focused: true }], bridgeOffline = false, initialSettings } = {}) {
  const memory = initialSettings ? { syncSettings: structuredClone(initialSettings) } : {};
  const tabs = new Map(openTabs.map(t => [t.id, { ...t }]));
  let nextTabId = 100;
  const recorded = { reloads: [], created: [], removed: [], messages: [], alarms: [], cleared: [] };
  const payloadFor = provider => provider === "openai"
    ? {
      kind: "balance",
      provider: "openai",
      observedAt: new Date().toISOString(),
      status: "ok",
      currency: "USD",
      amount: 24.6,
    }
    : {
      provider,
      observedAt: new Date().toISOString(),
      status: "ok",
      windows: [{ label: "5 小时", remaining: 75 }],
    };

  const api = {
    alarms: {
      create: async (name, setup) => { recorded.alarms.push({ name, setup }); },
      clear: async name => { recorded.cleared.push(name); },
    },
    storage: {
      local: {
        get: async key => ({ [key]: structuredClone(memory[key]) }),
        set: async obj => { Object.assign(memory, structuredClone(obj)); },
      },
    },
    windows: {
      getAll: async () => structuredClone(openWindows),
    },
    tabs: {
      query: async () => [...tabs.values()],
      get: async id => tabs.get(id),
      reload: async id => { recorded.reloads.push(id); },
      create: async opts => {
        const id = nextTabId++;
        const tab = { id, url: opts.url, active: Boolean(opts.active), windowId: opts.windowId, status: "complete" };
        tabs.set(id, tab);
        recorded.created.push(opts);
        return tab;
      },
      remove: async id => {
        tabs.delete(id);
        recorded.removed.push(id);
      },
    },
    scripting: {
      executeScript: async ({ target }) => {
        const tab = tabs.get(target.tabId);
        const match = providerForUrl(tab?.url);
        return [{ result: match ? payloadFor(match.id) : undefined }];
      },
    },
    runtime: {
      sendNativeMessage: async (host, data) => {
        assert.equal(host, "com.localquotapanel.bridge");
        recorded.messages.push(data);
        return { ok: !bridgeOffline };
      },
    },
  };
  return { api, recorded, memory, tabs };
}

test("reuses an existing Gemini usage tab, reloads it quietly, and delivers to native bridge", async () => {
  const { api, recorded } = makeFixture({
    openTabs: [{ id: 7, url: "https://gemini.google.com/u/1/usage", status: "complete" }],
  });
  const manager = createSyncManager(api, async () => {});
  const res = await manager.syncProvider("gemini");
  assert.equal(res.status, "ok");
  assert.equal(res.delivered, true);
  assert.deepEqual(recorded.reloads, [7]);
  assert.deepEqual(recorded.created, []);
  assert.equal(recorded.messages.length, 1);
  assert.equal(recorded.messages[0].provider, "gemini");
});

test("defaults to backgroundTab=false and 15m interval so alarms never pop up new tabs when no usage tab is open", async () => {
  assert.equal(DEFAULT_SETTINGS.backgroundTab, false);
  assert.equal(DEFAULT_SETTINGS.intervalMinutes, 15);
  const { api, recorded } = makeFixture({ openTabs: [] });
  const manager = createSyncManager(api, async () => {});
  await manager.init();
  assert.deepEqual(recorded.alarms.at(-1), { name: alarmName, setup: { delayInMinutes: 15, periodInMinutes: 15 } });
  await manager.onAlarm(alarmName);
  assert.equal(recorded.created.length, 0);
  assert.equal(recorded.messages.length, 0);
});

test("opens an inactive background tab inside an existing visible window when backgroundTab is explicitly enabled", async () => {
  const { api, recorded, tabs } = makeFixture({
    openTabs: [],
    openWindows: [{ id: 42, type: "normal", state: "normal", focused: true }],
  });
  const manager = createSyncManager(api, async () => {});
  const res = await manager.syncProvider("gemini", { allowBackgroundTab: true, fromUserAction: false });
  assert.equal(res.status, "ok");
  assert.equal(res.delivered, true);
  assert.equal(recorded.created.length, 1);
  assert.equal(recorded.created[0].active, false);
  assert.equal(recorded.created[0].windowId, 42);
  assert.equal(recorded.removed.length, 1);
  assert.equal(tabs.size, 0);
});

test("skips scheduled background tab creation when Chrome has no visible normal window (all minimized or closed)", async () => {
  const { api, recorded } = makeFixture({
    openTabs: [],
    openWindows: [{ id: 9, type: "normal", state: "minimized", focused: false }],
  });
  const manager = createSyncManager(api, async () => {});
  const res = await manager.syncProvider("gemini", { allowBackgroundTab: true, fromUserAction: false });
  assert.equal(res.status, "skippedNoWindow");
  assert.equal(recorded.created.length, 0);

  // Explicit user-triggered sync still works
  const manual = await manager.syncProvider("gemini", { allowBackgroundTab: true, fromUserAction: true });
  assert.equal(manual.status, "ok");
  assert.equal(recorded.created.length, 1);
});

test("migrates legacy v1 settings to disable unsolicited 5-minute tab popups and respects subsequent user changes", async () => {
  const { api, recorded } = makeFixture({
    initialSettings: { autoSyncGemini: true, backgroundTab: true, intervalMinutes: 5 },
  });
  const manager = createSyncManager(api, async () => {});
  const migrated = await manager.getSettings();
  assert.equal(migrated.backgroundTab, false);
  assert.equal(migrated.intervalMinutes, 15);
  assert.equal(migrated.settingsVersion, 2);

  await manager.saveSettings({ intervalMinutes: 30, backgroundTab: true });
  assert.deepEqual(recorded.alarms.at(-1), { name: alarmName, setup: { delayInMinutes: 30, periodInMinutes: 30 } });
  const updated = await manager.getSettings();
  assert.equal(updated.backgroundTab, true);
  assert.equal(updated.intervalMinutes, 30);

  await manager.saveSettings({ autoSyncGemini: false, autoSyncMiniMax: false, autoSyncOpenAI: false });
  assert.equal(recorded.cleared.at(-1), alarmName);
});

test("reports bridge offline cleanly while keeping the parsed reading", async () => {
  const { api } = makeFixture({ bridgeOffline: true });
  const manager = createSyncManager(api, async () => {});
  const res = await manager.syncProvider("minimax", { allowBackgroundTab: true, fromUserAction: true });
  assert.equal(res.status, "ok");
  assert.equal(res.delivered, false);
});

test("syncs OpenAI Billing balance via background tab and delivers balance payload", async () => {
  const { api, recorded, tabs } = makeFixture({ openTabs: [] });
  const manager = createSyncManager(api, async () => {});
  const res = await manager.syncProvider("openai", { allowBackgroundTab: true, fromUserAction: true });
  assert.equal(res.status, "ok");
  assert.equal(res.delivered, true);
  assert.equal(recorded.messages[0].kind, "balance");
  assert.equal(recorded.messages[0].provider, "openai");
  assert.equal(recorded.messages[0].amount, 24.6);
  assert.equal(tabs.size, 0);
});
