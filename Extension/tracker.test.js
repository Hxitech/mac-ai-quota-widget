const assert = require("node:assert/strict");
const test = require("node:test");
const { createSyncManager, providerForUrl, alarmName } = require("./tracker.js");

function makeFixture({ openTabs = [], bridgeOffline = false } = {}) {
  const memory = {};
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
    tabs: {
      query: async () => [...tabs.values()],
      get: async id => tabs.get(id),
      reload: async id => { recorded.reloads.push(id); },
      create: async opts => {
        const id = nextTabId++;
        const tab = { id, url: opts.url, active: Boolean(opts.active), status: "complete" };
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

test("opens an inactive background tab when no usage tab is open and closes it cleanly afterward", async () => {
  const { api, recorded, tabs } = makeFixture({ openTabs: [] });
  const manager = createSyncManager(api, async () => {});
  const res = await manager.syncProvider("gemini", { allowBackgroundTab: true });
  assert.equal(res.status, "ok");
  assert.equal(res.delivered, true);
  assert.equal(recorded.created.length, 1);
  assert.equal(recorded.created[0].active, false);
  assert.equal(recorded.removed.length, 1);
  assert.equal(tabs.size, 0);
});

test("persists settings in local storage and honors alarm triggers for enabled providers", async () => {
  const { api, recorded } = makeFixture();
  const manager = createSyncManager(api, async () => {});
  await manager.init();
  assert.equal(recorded.alarms.at(-1).name, alarmName);
  await manager.onAlarm(alarmName);
  assert.equal(recorded.messages.length, 1);
  assert.equal(recorded.messages[0].provider, "gemini");

  await manager.saveSettings({ autoSyncGemini: false, autoSyncMiniMax: false });
  assert.equal(recorded.cleared.at(-1), alarmName);
});

test("reports bridge offline cleanly while keeping the parsed reading", async () => {
  const { api } = makeFixture({ bridgeOffline: true });
  const manager = createSyncManager(api, async () => {});
  const res = await manager.syncProvider("minimax");
  assert.equal(res.status, "ok");
  assert.equal(res.delivered, false);
});

test("syncs OpenAI Billing balance via background tab and delivers balance payload", async () => {
  const { api, recorded, tabs } = makeFixture({ openTabs: [] });
  const manager = createSyncManager(api, async () => {});
  const res = await manager.syncProvider("openai", { allowBackgroundTab: true });
  assert.equal(res.status, "ok");
  assert.equal(res.delivered, true);
  assert.equal(recorded.messages[0].kind, "balance");
  assert.equal(recorded.messages[0].provider, "openai");
  assert.equal(recorded.messages[0].amount, 24.6);
  assert.equal(tabs.size, 0);
});
