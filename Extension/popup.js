"use strict";

const URLS = {
  gemini: "https://gemini.google.com/usage",
  minimax: "https://platform.minimax.cn/console/usage",
  openai: "https://platform.openai.com/settings/organization/billing/overview",
};

const NAMES = {
  gemini: "Gemini 网页版",
  minimax: "MiniMax",
  openai: "OpenAI Billing",
};

const statusEl = document.getElementById("status");
const bridgePill = document.getElementById("bridge-pill");
const optGemini = document.getElementById("opt-gemini");
const optMiniMax = document.getElementById("opt-minimax");
const optOpenAI = document.getElementById("opt-openai");
const optBgTab = document.getElementById("opt-bg-tab");
const optInterval = document.getElementById("opt-interval");

const syncButtons = {
  gemini: document.getElementById("sync-gemini"),
  minimax: document.getElementById("sync-minimax"),
  openai: document.getElementById("sync-openai"),
};

function showStatus(message, isError = false) {
  statusEl.textContent = message;
  statusEl.dataset.error = String(isError);
}

function relativeTime(iso) {
  if (!iso) return "未同步";
  const diff = Math.max(0, Math.floor((Date.now() - Date.parse(iso)) / 60000));
  if (!Number.isFinite(diff)) return "已同步";
  if (diff === 0) return "刚刚";
  if (diff < 60) return `${diff} 分钟前`;
  return `${Math.floor(diff / 60)} 小时前`;
}

function formatMoney(currency, amount) {
  const sym = currency === "CNY" ? "¥" : "$";
  const sign = amount < 0 ? "-" : "";
  return `${sign}${sym}${Math.abs(amount).toFixed(2)}`;
}

function formatLocalReset(w) {
  if (w?.resetAt) {
    const d = new Date(w.resetAt);
    if (!Number.isNaN(d.getTime())) {
      const hh = String(d.getHours()).padStart(2, "0");
      const mm = String(d.getMinutes()).padStart(2, "0");
      if (d.getTime() - Date.now() < 86_400_000) return `${hh}:${mm}`;
      return `${d.getMonth() + 1}/${d.getDate()} ${hh}:${mm}`;
    }
  }
  return w?.resetText || "";
}

function renderCard(provider, reading) {
  const metaEl = document.getElementById(`meta-${provider}`);
  const valEl = document.getElementById(`val-${provider}`);
  if (!reading) {
    metaEl.textContent = "未同步";
    return;
  }
  metaEl.textContent = relativeTime(reading.syncedAt || reading.observedAt);
  if (reading.kind === "balance") {
    if (reading.status === "ok" && typeof reading.amount === "number") {
      valEl.innerHTML = `剩余余额 <strong>${formatMoney(reading.currency, reading.amount)}</strong>`;
    } else if (reading.status === "loginRequired") {
      valEl.textContent = "需要登录 OpenAI Platform，请点「打开 Billing」登录后重试";
    } else {
      valEl.textContent = "暂未读到 Credit balance，请确认页面已加载余额卡片";
    }
    return;
  }
  if (reading.status === "ok" && Array.isArray(reading.windows) && reading.windows.length) {
    const windowHtml = reading.windows
      .map(w => {
        const reset = formatLocalReset(w);
        const value = w.unlimited ? "无限制" : `${Math.round(w.remaining)}%`;
        return `${w.label} <strong>${value}</strong>${reset ? ` (${reset})` : ""}`;
      })
      .join(" · ");
    const creditsHtml = typeof reading.credits === "number"
      ? ` · 积分 <strong>${reading.credits.toLocaleString("en-US")}</strong>`
      : "";
    valEl.innerHTML = windowHtml + creditsHtml;
  } else if (reading.status === "loginRequired") {
    valEl.textContent = "需要登录官方页面，请点「打开页面」登录后重试";
  } else {
    valEl.textContent = "暂未读到额度数字，请确认页面已加载用量卡片";
  }
}

async function refreshUI() {
  try {
    const state = await chrome.runtime.sendMessage({ action: "get-state" });
    if (!state) return;
    optGemini.checked = Boolean(state.settings?.autoSyncGemini);
    optMiniMax.checked = Boolean(state.settings?.autoSyncMiniMax);
    optOpenAI.checked = Boolean(state.settings?.autoSyncOpenAI);
    optBgTab.checked = Boolean(state.settings?.backgroundTab);
    if (optInterval && state.settings?.intervalMinutes) {
      optInterval.value = String(state.settings.intervalMinutes);
    }

    const readings = state.readings || {};
    renderCard("gemini", readings.gemini);
    renderCard("minimax", readings.minimax);
    renderCard("openai", readings.openai);

    const latest = [readings.gemini, readings.minimax, readings.openai]
      .filter(Boolean)
      .sort((a, b) => Date.parse(b.syncedAt || 0) - Date.parse(a.syncedAt || 0))[0];

    if (!latest) {
      bridgePill.textContent = "待首次同步";
      delete bridgePill.dataset.ok;
    } else if (latest.delivered) {
      bridgePill.textContent = "Mac 已连通";
      bridgePill.dataset.ok = "true";
    } else {
      bridgePill.textContent = "桥接未连";
      bridgePill.dataset.ok = "false";
    }
  } catch {
    showStatus("无法读取扩展状态，请重新加载扩展。", true);
  }
}

async function triggerSync(provider) {
  Object.values(syncButtons).forEach(btn => { btn.disabled = true; });
  showStatus(`正在读取 ${NAMES[provider]}…`);
  try {
    const res = await chrome.runtime.sendMessage({ action: "sync-now", provider });
    if (res?.status === "ok" && res?.delivered) {
      showStatus("同步成功，已推送到 Mac 桌面小组件。");
    } else if (res?.status === "ok" && !res?.delivered) {
      showStatus("已读到页面数据，但未送到 Mac。请打开本机额度面板检查 Chrome 桥接。", true);
    } else if (res?.status === "loginRequired") {
      showStatus("检测到未登录，请先点右侧按钮打开官方页登录账号。", true);
    } else {
      showStatus("未能读到数据，请打开官方页面确认卡片已加载。", true);
    }
  } catch {
    showStatus("同步中断，请稍后重试。", true);
  } finally {
    Object.values(syncButtons).forEach(btn => { btn.disabled = false; });
    await refreshUI();
  }
}

async function savePatch(patch) {
  await chrome.runtime.sendMessage({ action: "save-settings", patch });
  showStatus("自动同步设置已保存。");
}

syncButtons.gemini.addEventListener("click", () => triggerSync("gemini"));
syncButtons.minimax.addEventListener("click", () => triggerSync("minimax"));
syncButtons.openai.addEventListener("click", () => triggerSync("openai"));

document.getElementById("open-gemini").addEventListener("click", () => chrome.tabs.create({ url: URLS.gemini }));
document.getElementById("open-minimax").addEventListener("click", () => chrome.tabs.create({ url: URLS.minimax }));
document.getElementById("open-openai").addEventListener("click", () => chrome.tabs.create({ url: URLS.openai }));

optGemini.addEventListener("change", () => savePatch({ autoSyncGemini: optGemini.checked }));
optMiniMax.addEventListener("change", () => savePatch({ autoSyncMiniMax: optMiniMax.checked }));
optOpenAI.addEventListener("change", () => savePatch({ autoSyncOpenAI: optOpenAI.checked }));
optBgTab.addEventListener("change", () => savePatch({ backgroundTab: optBgTab.checked }));
optInterval.addEventListener("change", () => savePatch({ intervalMinutes: Number(optInterval.value) }));

refreshUI();
