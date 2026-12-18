const assert = require("node:assert/strict");
const test = require("node:test");
const { parse, parseOpenAIBalance, parseMiniMaxCredits, providerFor, readPage, extractProgressBars } = require("./reader.js");

test("Gemini used percentages convert to remainder, keeping each reset with its own window", () => {
  const text = ["Usage limits", "Current usage", "62% used", "Resets at 2:55 PM", "Weekly limit", "3% used", "Resets Oct 21 at 12:43 PM"].join("\n");
  assert.deepEqual(parse(text), [
    { label: "5 小时", remaining: 38, resetText: "14:55" },
    { label: "每周", remaining: 97, resetText: "10月21日 12:43" },
  ]);
});

test("Chinese used and remaining labels retain their distinct meaning", () => {
  const text = ["5 小时用量", "已用", "23.5%", "重置时间：12月12日 02:30", "周额度", "70% 剩余", "2 天后重置"].join("\n");
  assert.deepEqual(parse(text), [
    { label: "5 小时", remaining: 76.5, resetText: "12月12日 02:30" },
    { label: "每周", remaining: 70, resetText: "2 天后" },
  ]);
});

test("inline natural sentences from Google usage pages are parsed accurately", () => {
  const text = [
    "You've used 18% of your 5-hour limit",
    "Resets in 3 hr 12 min",
    "Weekly limit",
    "12% of your weekly limit used",
  ].join("\n");
  assert.deepEqual(parse(text), [
    { label: "5 小时", remaining: 82 },
    { label: "每周", remaining: 88 },
  ]);
});

test("ARIA progressbar fallback extracts used/remaining quotas even when text is fragmented", () => {
  const card5h = {
    innerText: "5-hour limit\nUsed\nResets in 2 hr 10 min",
    matches: () => false,
    parentElement: null,
  };
  const cardWeekly = {
    innerText: "Weekly limit\nRemaining",
    matches: () => false,
    parentElement: null,
  };
  const bar1 = {
    getAttribute: k => (k === "aria-valuenow" ? "35" : k === "aria-valuemax" ? "100" : null),
    closest: () => null,
    parentElement: card5h,
  };
  const bar2 = {
    getAttribute: k => (k === "aria-valuenow" ? "84" : k === "aria-valuemax" ? "100" : null),
    closest: () => null,
    parentElement: cardWeekly,
  };
  const root = { querySelectorAll: () => [bar1, bar2] };
  assert.deepEqual(extractProgressBars([root]), [
    { label: "5 小时", remaining: 65, resetText: "2小时 10分后" },
    { label: "每周", remaining: 84 },
  ]);
});

test("missing, conflicting and out-of-range values never masquerade as a quota", () => {
  assert.deepEqual(parse("5 小时用量 1000% used\n每周用量\n限时优惠 70%"), []);
  assert.deepEqual(parse("本周额度\n已用 4%\n本周额度\n已用 5%"), []);
  assert.deepEqual(parse("每周限额\n100% used\n5 小时限额\n不限量"), [{ label: "每周", remaining: 0 }]);
});

test("unrelated text in the DOM is never joined to the reset or included in output", async () => {
  const page = { querySelector: () => ({ innerText: "Current usage\n0% used\nResets at 2:18:34 PM account@example.com\nWeekly limit\n1% used" }) };
  const data = await readPage(page, new URL("https://gemini.google.com/u/2/usage"), { maxAttempts: 2, intervalMs: 1 });
  assert.equal(data.status, "ok");
  assert.equal(data.provider, "gemini");
  assert.match(data.observedAt, /^\d{4}-\d{2}-\d{2}T.*Z$/);
  assert.deepEqual(data.windows, [{ label: "5 小时", remaining: 100 }, { label: "每周", remaining: 99 }]);
});

test("OpenAI Billing Overview credit balance parses standard, API credit balance, large, zero, and negative USD amounts", () => {
  assert.deepEqual(
    parseOpenAIBalance("Billing\nPay as you go\nAPI credit balance\n$2,345.67\nAuto-reload is OFF\nBuy credits\nNext expiration: $500.00 on Mar 15, 2027"),
    { currency: "USD", amount: 2345.67 },
  );
  assert.deepEqual(
    parseOpenAIBalance("Billing\nPay as you go\nCredit balance\n$24.60\nAdd to credit balance\nAuto recharge is off"),
    { currency: "USD", amount: 24.6 },
  );
  assert.deepEqual(
    parseOpenAIBalance("Credit balance\n$1,234.50\nMonthly budget\n$100.00"),
    { currency: "USD", amount: 1234.5 },
  );
  assert.deepEqual(
    parseOpenAIBalance("Credit balance\n-$0.42\nAdd to credit balance"),
    { currency: "USD", amount: -0.42 },
  );
  assert.deepEqual(
    parseOpenAIBalance("Credit balance\n$\n0.00\nAdd to credit balance"),
    { currency: "USD", amount: 0 },
  );
  // Conflicting credit balances on page must be rejected
  assert.equal(
    parseOpenAIBalance("Credit balance\n$10.00\nCredit balance\n$20.00"),
    undefined,
  );
});

test("readPage produces balance payload for OpenAI Billing Overview", async () => {
  const page = { querySelector: () => ({ innerText: "Overview\nCredit balance\n$18.25\nAdd to credit balance" }) };
  const data = await readPage(page, new URL("https://platform.openai.com/settings/organization/billing/overview"), { maxAttempts: 2, intervalMs: 1 });
  assert.equal(data.kind, "balance");
  assert.equal(data.provider, "openai");
  assert.equal(data.status, "ok");
  assert.equal(data.currency, "USD");
  assert.equal(data.amount, 18.25);
});

test("only the official usage paths may be read", () => {
  assert.equal(providerFor(new URL("https://platform.minimax.cn/console/usage")), "minimax");
  assert.equal(providerFor(new URL("https://gemini.google.com/usage")), "gemini");
  assert.equal(providerFor(new URL("https://gemini.google.com/u/2/usage/")), "gemini");
  assert.equal(providerFor(new URL("https://platform.openai.com/settings/organization/billing/overview")), "openai");
  assert.equal(providerFor(new URL("https://platform.openai.com/settings/organization/billing")), "openai");
  for (const url of [
    "https://gemini.google.com/app",
    "https://gemini.google.com.example.com/usage",
    "https://platform.minimax.cn/console/usage/other",
    "http://platform.minimax.cn/console/usage",
    "https://www.minimax.cn/console/usage",
    "https://platform.openai.com/settings/organization/api-keys",
    "http://platform.openai.com/settings/organization/billing/overview",
  ]) assert.equal(providerFor(new URL(url)), undefined);
});

test("MiniMax console usage parses compound 5h used percentage, unlimited weekly quota, credits, and computes resetAt", async () => {
  const text = [
    "订阅配额",
    "5h 限额",
    "2 小时 36 分钟后重置",
    "总额度 100% · 已用 2%",
    "周限额",
    "2 天 11 小时后重置",
    "无限制",
    "积分余额",
    "明细",
    "充值积分",
    "18,493 积分 赠送积分 18,493",
    "积分自动消耗",
  ].join("\n");

  assert.deepEqual(parse(text), [
    { label: "5 小时", remaining: 98, resetText: "2 小时 36 分后" },
    { label: "每周", remaining: 100, resetText: "2 天 11 小时后", unlimited: true },
  ]);
  assert.deepEqual(parseMiniMaxCredits(text), { credits: 18493, grantedCredits: 18493 });
  assert.deepEqual(parseMiniMaxCredits("积分余额\n2,500\n赠送积分：500"), { credits: 2500, grantedCredits: 500 });
  assert.equal(parseMiniMaxCredits("积分余额\n100 积分\n积分余额\n200 积分"), undefined);

  const page = { querySelector: () => ({ innerText: text }) };
  const data = await readPage(page, new URL("https://platform.minimax.cn/console/usage"), { maxAttempts: 2, intervalMs: 1 });
  assert.equal(data.status, "ok");
  assert.equal(data.provider, "minimax");
  assert.equal(data.windows.length, 2);
  assert.equal(data.windows[1].unlimited, true);
  assert.equal(data.credits, 18493);
  assert.equal(data.grantedCredits, 18493);
  const obsMs = Date.parse(data.observedAt);
  const reset5hMs = Date.parse(data.windows[0].resetAt);
  const resetWeeklyMs = Date.parse(data.windows[1].resetAt);
  assert.equal(Math.round((reset5hMs - obsMs) / 60000), 2 * 60 + 36);
  assert.equal(Math.round((resetWeeklyMs - obsMs) / 3600000), 2 * 24 + 11);
});
