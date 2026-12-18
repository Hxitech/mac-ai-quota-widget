(() => {
  "use strict";

  const labels = [
    ["5 小时", /(?:^|[\s:：·—–-])(?:current usage|(?:(?:rolling |fixed )?5[ -]*(?:h(?:our)?s?))(?:\s+(?:limit|usage|quota|allowance|window))?|当前用量|目前(?:的)?用量|当前使用量|目前(?:的)?使用量|目前(?:的)?使用情況|当前周期|(?:(?:每|最近|当前|过去|固定|滚动)\s*)?5\s*(?:小时|小時)(?:\s*(?:固定|滚动|用量|额度|限额|上限|配额|窗口|总额度|使用量|使用限制|限制)){0,3})/i],
    ["每周", /(?:^|[\s:：·—–-])(?:weekly(?:\s+(?:limit|usage|quota|allowance|window))?|7[ -]*days?(?:\s+(?:limit|usage|quota|allowance|window))?|(?:每周|本周|周度|一周|7\s*天|每週|本週|每星期)\s*(?:总)?(?:使用限制|使用量|额度|上限|用量|限额|配额|限制|窗口|額度)|周(?:额度|限额|用量|上限|总量)|週(?:額度|上限|用量))/i],
    ["每月", /(?:^|[\s:：·—–-])(?:monthly(?:\s+(?:limit|usage|quota|allowance|window))?|(?:每月|本月|月度|月)(?:使用限制|使用量|总额度|额度|上限|用量|限额|配额))/i],
    ["每日", /(?:^|[\s:：·—–-])(?:daily(?:\s+(?:limit|usage|quota|allowance|window))?|(?:每日|每天|今日|当日|日)(?:使用限制|使用量|总额度|额度|上限|用量|限额|配额))/i],
  ];

  const headingLabels = [
    ["5 小时", /^(?:current usage|(?:(?:rolling |fixed )?5[ -]*(?:h(?:our)?s?))(?:\s+(?:limit|usage|quota|allowance|window))?|当前用量|目前(?:的)?用量|当前使用量|目前(?:的)?使用量|目前(?:的)?使用情況|当前周期|(?:(?:每|最近|当前|过去|固定|滚动)\s*)?5\s*(?:小时|小時)(?:\s*(?:固定|滚动|用量|额度|限额|上限|配额|窗口|总额度|使用量|使用限制|限制)){0,3})/i],
    ["每周", /^(?:weekly\s+(?:limit|usage|quota|allowance|window)|7[ -]*days?(?:\s+(?:limit|usage|quota|allowance|window))?|(?:每周|本周|周度|一周|7\s*天|每週|本週|每星期)\s*(?:总)?(?:使用限制|使用量|额度|上限|用量|限额|配额|限制|窗口|額度)|周(?:额度|限额|用量|上限|总量)|週(?:額度|上限|用量))/i],
    ["每月", /^(?:monthly\s+(?:limit|usage|quota|allowance|window)|(?:每月|本月|月度|月)(?:使用限制|使用量|总额度|额度|上限|用量|限额|配额))/i],
    ["每日", /^(?:daily\s+(?:limit|usage|quota|allowance|window)|(?:每日|每天|今日|当日|日)(?:使用限制|使用量|总额度|额度|上限|用量|限额|配额))/i],
  ];

  const remainingWords = "remaining|left|available|剩餘|剩余|还剩|可用";
  const usedWords = "used|consumed|usage rate|已使用|已消耗|已用|已耗|使用率|消耗率|使用了|消耗了|使用量|已使用量";
  const timeWords = /^(?:(?:reset(?:s)?|refresh(?:es)?)(?:\s+(?:on|at|in))?|(?:重置|刷新|恢复)时间|(?:重置|刷新|恢复)(?:于|在|將於|将于)?|(?:重新整理|重設)(?:時間)?|将于|將於|预计|預計)\s*[:：]?\s*/i;
  const timeSuffix = /\s*(?:后|後)?\s*(?:重置|刷新|恢复|重設|重新整理)\s*$/i;
  const safeTime = /^(?:[0-9\s:.,/()+-]|(?:a\.?m\.?|p\.?m\.?|utc|gmt|today|tomorrow|next|at|in|on|days?|hours?|hrs?|minutes?|mins?|seconds?|secs?|mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?|jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?|[dhms])\b|[年月日号號周週星期一二三四五六七天个個小时小時分钟分鐘分秒点點凌晨早上中午下午晚上今明后後])/i;
  const months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];

  const balanceHeadingPattern = /^(?:(?:api|total|prepaid|organization|account)\s+)?(?:credit\s+balance|available\s+credit(?:s)?|remaining\s+(?:credit|balance)|pay\s+as\s+you\s+go\s+balance|信用(?:额度)?余额|可用(?:信用)?余额|剩余余额|账户余额)\b/i;
  const balanceStopPattern = /^(?:auto[- ]?re(?:charge|load)|buy\s+credits|cancel\s+plan|payment\s+methods?|billing\s+history|monthly\s+budget|usage\s+limits?|add\s+to\s+credit\s+balance|enable\s+auto|invoices?|preferences?|next\s+expiration|subscription\s+benefit|自动充值|付款方式|账单历史)/i;
  const moneyPattern = /^([+-−–]?)\s*(?:US\s*\$|USD\s*\$?|\$)\s*(\d{1,3}(?:,\d{3})*(?:\.\d{1,4})?|\d+(?:\.\d{1,4})?)(?:\s*USD)?$/i;

  function normalize(text) {
    return (text || "").normalize("NFKC").replace(/[\u200b-\u200f\u2066-\u2069]/g, "").replace(/[^\S\n]+/g, " ").trim();
  }

  function matchLabel(line) {
    for (const [label, pattern] of headingLabels) {
      const match = line.match(pattern);
      if (!match) continue;
      const suffix = line.slice(match[0].length);
      if (!suffix || /^[\s:：、|（(–—·-]/.test(suffix) || /^\d{1,3}(?:[.,]\d{1,3})?\s*%/.test(suffix)) {
        return { label, suffix: suffix.replace(/^[\s:：、|–—·-]+/, "") };
      }
    }
    return undefined;
  }

  function findLabelInText(text) {
    for (const [label, pattern] of labels) {
      if (pattern.test(text)) return label;
    }
    return undefined;
  }

  function quotaFromSegment(segment) {
    if (!segment) return undefined;
    const percentage = "(\\d{1,3}(?:[.,]\\d{1,3})?)\\s*%";
    for (const [words, isRemaining] of [[remainingWords, true], [usedWords, false]]) {
      const bySuffix = new RegExp("^" + percentage + "\\s*(?:of\\s+(?:your\\s+)?[\\w\\s-]{1,35}?\\s+)?(?:" + words + ")[。.]?$", "i");
      const byPrefix = new RegExp("^(?:you(?:'ve| have)\\s+)?(?:" + words + ")\\s*[:：]?\\s*" + percentage + "(?:\\s*(?:of|的)\\b[^\\n]{0,35})?[。.]?$", "i");
      const match = segment.match(byPrefix) || segment.match(bySuffix);
      if (!match) continue;
      const percent = Number(match[1].replace(",", "."));
      if (!Number.isFinite(percent) || percent > 100) return undefined;
      return Math.round((isRemaining ? percent : 100 - percent) * 1000) / 1000;
    }
    return undefined;
  }

  function quotaFrom(line) {
    if (!line || line.length > 140 || /^(?:额度|配额|用量|已用|剩余)?(?:约|近|不到|高于|低于)|[<>≤≥＜＞]/.test(line)) return undefined;
    const direct = quotaFromSegment(line);
    if (direct !== undefined) return direct;
    if (!/[·•|｜/／,，;；]/.test(line)) return undefined;
    const values = line
      .split(/[·•|｜/／,，;；]+/)
      .map(part => quotaFromSegment(part.trim()))
      .filter(value => value !== undefined);
    if (!values.length) return undefined;
    const first = values[0];
    return values.every(value => Math.abs(value - first) <= 0.15) ? first : undefined;
  }

  function isUnlimitedLine(line) {
    if (!line || line.length > 80) return false;
    const pattern = /^(?:无限制|无上限|unlimited|no limit)$/i;
    if (pattern.test(line)) return true;
    return line.split(/[·•|｜/／,，;；]+/).some(part => pattern.test(part.trim()));
  }

  function relativeDurationMs(resetText) {
    if (!resetText || !/[后後]/.test(resetText)) return undefined;
    const tokenPattern = /(\d+)\s*(天|小时|小時|时|時|分钟|分鐘|分|秒)/g;
    let totalSeconds = 0;
    let match;
    while ((match = tokenPattern.exec(resetText)) !== null) {
      const value = Number(match[1]);
      if (!Number.isFinite(value)) continue;
      switch (match[2]) {
        case "天": totalSeconds += value * 86_400; break;
        case "小时":
        case "小時":
        case "时":
        case "時": totalSeconds += value * 3_600; break;
        case "分钟":
        case "分鐘":
        case "分": totalSeconds += value * 60; break;
        case "秒": totalSeconds += value; break;
      }
    }
    return totalSeconds > 0 ? totalSeconds * 1000 : undefined;
  }

  function resetFrom(line) {
    if (!line) return undefined;
    const prefix = line.match(timeWords);
    const suffix = line.match(timeSuffix);
    if (!prefix && !suffix) return undefined;
    const time = prefix ? line.slice(prefix[0].length).replace(timeSuffix, "").trim() : line.slice(0, suffix.index).trim();
    if (!time || time.length > 64 || !/\d/.test(time)) return undefined;
    let rest = time;
    while (rest) {
      const part = rest.match(safeTime);
      if (!part) return undefined;
      rest = rest.slice(part[0].length);
    }
    const localized = time
      .replace(/\b([a-z]{3})[a-z]*\.?\s+(\d{1,2})(?=\b)/gi, (full, month, day) => {
        const index = months.indexOf(month.toLowerCase());
        return index < 0 ? full : `${index + 1}月${day}日`;
      })
      .replace(/\b(\d{1,2}):(\d{2})\s*([ap])\.?m\.?\b/gi, (_, hour, minute, half) =>
        `${String((Number(hour) % 12) + (half.toLowerCase() === "p" ? 12 : 0)).padStart(2, "0")}:${minute}`)
      .replace(/\b(?:at|on|in)\s+/gi, "")
      .replace(/\btoday\b/gi, "今天").replace(/\btomorrow\b/gi, "明天")
      .replace(/(\d)\s*(?:days?|d)\b/gi, "$1天")
      .replace(/(\d)\s*(?:hours?|hrs?|h)\b/gi, "$1小时")
      .replace(/(\d)\s*(?:minutes?|mins?|m)\b/gi, "$1分")
      .replace(/(\d)\s*(?:seconds?|secs?|s)\b/gi, "$1秒")
      .replace(/分[钟鐘]/g, "分").replaceAll("小時", "小时")
      .replaceAll("時", "时").replaceAll("週", "周").replaceAll("號", "日").replaceAll("後", "后")
      .replaceAll("号", "日").trim();
    const relative = /\bin\b/i.test(prefix?.[0] || "") || /[后後]/.test(suffix?.[0] || "");
    const display = relative ? `${localized}后` : localized;
    return /^[0-9 APMamp年月日周今天明后星期一二三四五六七八九十小时秒分:./+,\-\s]{1,55}$/.test(display) ? display : undefined;
  }

  function mergeWindow(map, label, remaining, resetText, unlimited = false) {
    const previous = map.get(label);
    if (previous === null || (previous && Math.abs(previous.remaining - remaining) > 0.15)) {
      map.set(label, null);
      return;
    }
    const entry = { label, remaining };
    if (resetText || previous?.resetText) entry.resetText = resetText || previous.resetText;
    if (unlimited || previous?.unlimited) entry.unlimited = true;
    map.set(label, entry);
  }

  function parse(text) {
    const lines = normalize(text).split("\n").map(line => line.trim()).filter(Boolean);
    const windows = new Map();
    for (let index = 0; index < lines.length; index += 1) {
      const heading = matchLabel(lines[index]);
      if (!heading) continue;
      const detail = [heading.suffix];
      for (let next = index + 1; next <= index + 10 && next < lines.length; next += 1) {
        if (matchLabel(lines[next])) break;
        detail.push(lines[next]);
      }
      let remaining;
      let resetText;
      let unlimited = false;
      for (let item = 0; item < detail.length; item += 1) {
        const line = detail[item];
        remaining ??= quotaFrom(line);
        if (remaining === undefined && (/^\d+(?:[.,]\d+)?\s*%$/.test(line) || new RegExp(`^(?:${remainingWords}|${usedWords})\\s*[:：]?$`, "i").test(line))) {
          remaining = quotaFrom(`${line} ${detail[item + 1] || ""}`);
        }
        resetText ??= resetFrom(line);
        if (!resetText && /%/.test(line)) {
          const reset = line.match(/\b(?:resets?|refresh(?:es)?)\s+|(?:重置|刷新|恢复)时间[：:]?/i);
          if (reset) resetText = resetFrom(line.slice(reset.index));
        }
      }
      if (remaining === undefined && detail.some(isUnlimitedLine)) {
        remaining = 100;
        unlimited = true;
      }
      if (remaining === undefined) continue;
      mergeWindow(windows, heading.label, remaining, resetText, unlimited);
    }

    for (const line of lines) {
      const label = findLabelInText(line);
      if (!label || windows.has(label)) continue;
      const remaining = quotaFrom(line);
      if (remaining === undefined) continue;
      const resetMatch = line.match(/\b(?:resets?|refresh(?:es)?)\s+[^.;]+|(?:重置|刷新)时间[：:][^。；]+/i);
      mergeWindow(windows, label, remaining, resetMatch ? resetFrom(resetMatch[0]) : undefined);
    }

    return headingLabels.map(([label]) => windows.get(label)).filter(Boolean);
  }

  function parseMoney(line) {
    if (!line || line.length > 40) return undefined;
    const match = line.trim().match(moneyPattern);
    if (!match) return undefined;
    const neg = match[1] === "-" || match[1] === "−" || match[1] === "–";
    const value = Number(match[2].replaceAll(",", ""));
    if (!Number.isFinite(value) || value > 10_000_000) return undefined;
    const signed = neg ? -value : value;
    return { currency: "USD", amount: Math.round(signed * 100) / 100 };
  }

  function parseOpenAIBalance(text) {
    const lines = normalize(text).split("\n").map(line => line.trim()).filter(Boolean);
    let found;
    for (let index = 0; index < lines.length; index += 1) {
      const heading = lines[index].match(balanceHeadingPattern);
      if (!heading) continue;
      const suffix = lines[index].slice(heading[0].length).replace(/^[\s:：·—–-]+/, "").trim();
      const candidates = [suffix];
      for (let next = index + 1; next <= index + 4 && next < lines.length; next += 1) {
        if (balanceStopPattern.test(lines[next])) break;
        candidates.push(lines[next]);
      }
      let parsed;
      for (let i = 0; i < candidates.length; i += 1) {
        parsed = parseMoney(candidates[i]);
        if (!parsed && /^[+-−–]?\$?$/.test(candidates[i]) && candidates[i + 1]) {
          parsed = parseMoney(`${candidates[i]}${candidates[i + 1]}`);
        }
        if (parsed) break;
      }
      if (!parsed) continue;
      if (found && (found.currency !== parsed.currency || Math.abs(found.amount - parsed.amount) > 0.005)) {
        return undefined;
      }
      found = parsed;
    }
    return found;
  }

  function parseMiniMaxCredits(text) {
    const headingPattern = /^(?:积分余额|可用积分|剩余积分|credits?\s+balance)(?=$|[\s:：·—–-])/i;
    const stopPattern = /^(?:积分自动消耗|视频\s*[&与和]\s*图片|订阅配额|账单|可用额度|MiniMax\s*订阅|auto[- ]?)/i;
    const primaryLinePattern = /^(\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)(?:\s*(?:积分|credits?))?(?:\s+赠送积分.*)?$/i;
    const grantedPattern = /(?:赠送积分|bonus\s+credits?|granted\s+credits?)\s*[:：]?\s*(\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)/i;

    const lines = normalize(text).split("\n").map(line => line.trim()).filter(Boolean);
    let found;
    for (let index = 0; index < lines.length; index += 1) {
      const heading = lines[index].match(headingPattern);
      if (!heading) continue;
      const suffix = lines[index].slice(heading[0].length).replace(/^[\s:：·—–-]+/, "").trim();
      const candidates = [suffix];
      for (let next = index + 1; next <= index + 6 && next < lines.length; next += 1) {
        if (stopPattern.test(lines[next])) break;
        candidates.push(lines[next]);
      }

      let credits;
      let grantedCredits;
      for (const candidate of candidates) {
        if (!candidate) continue;
        const grantedMatch = candidate.match(grantedPattern);
        if (grantedMatch) {
          const val = Number(grantedMatch[1].replaceAll(",", ""));
          if (Number.isFinite(val) && val >= 0 && val <= 1_000_000_000) {
            grantedCredits ??= Math.round(val * 100) / 100;
          }
        }
        if (/^(?:赠送积分|bonus\s+credits?|granted\s+credits?)/i.test(candidate)) continue;
        if (credits === undefined) {
          const match = candidate.match(primaryLinePattern);
          if (match) {
            const val = Number(match[1].replaceAll(",", ""));
            if (Number.isFinite(val) && val >= 0 && val <= 1_000_000_000) {
              credits = Math.round(val * 100) / 100;
            }
          }
        }
      }
      if (credits === undefined) continue;
      if (found && Math.abs(found.credits - credits) > 0.01) {
        return undefined;
      }
      found = { credits, ...(grantedCredits !== undefined ? { grantedCredits } : {}) };
    }
    return found;
  }

  function collectRoots(document) {
    const roots = [document];
    const visited = new Set([document]);
    const queue = [document];
    while (queue.length && roots.length < 40) {
      const current = queue.shift();
      if (!current?.querySelectorAll) continue;
      for (const el of current.querySelectorAll("*")) {
        if (el.shadowRoot && !visited.has(el.shadowRoot)) {
          visited.add(el.shadowRoot);
          roots.push(el.shadowRoot);
          queue.push(el.shadowRoot);
        }
      }
    }
    return roots;
  }

  function extractProgressBars(roots) {
    const windows = new Map();
    for (const root of roots) {
      if (!root?.querySelectorAll) continue;
      const bars = root.querySelectorAll('[role="progressbar"], progress, mat-progress-bar');
      for (const bar of bars) {
        if (bar.closest?.("nav, header, aside, footer, [role=dialog]")) continue;
        const rawNow = bar.getAttribute?.("aria-valuenow") ?? (typeof bar.value === "number" ? String(bar.value) : null);
        const rawMax = bar.getAttribute?.("aria-valuemax") ?? (typeof bar.max === "number" && bar.max > 0 ? String(bar.max) : "100");
        if (rawNow === null || rawNow === "") continue;
        const nowVal = Number(rawNow);
        const maxVal = Number(rawMax) || 100;
        if (!Number.isFinite(nowVal) || !Number.isFinite(maxVal) || maxVal <= 0 || nowVal < 0 || nowVal > maxVal) continue;
        const pct = Math.round(((nowVal / maxVal) * 100) * 1000) / 1000;

        let card = bar.parentElement;
        for (let depth = 0; card && depth < 5; depth += 1, card = card.parentElement) {
          if (card.matches?.("body, html, nav, header, aside, footer")) break;
          const text = normalize(card.innerText || card.textContent || "");
          if (!text || text.length > 360) break;
          const label = findLabelInText(text);
          if (!label) continue;
          const hasRemaining = new RegExp(`\\b(?:${remainingWords})\\b|剩餘|剩余|还剩|可用`, "i").test(text);
          const hasUsed = new RegExp(`\\b(?:${usedWords})\\b|已使用|已用|消耗|使用率`, "i").test(text);
          if (!hasRemaining && !hasUsed) continue;
          const remaining = hasRemaining && !hasUsed ? pct : Math.round((100 - pct) * 1000) / 1000;
          const lines = text.split("\n").map(s => s.trim()).filter(Boolean);
          let resetText;
          for (const l of lines) {
            resetText ??= resetFrom(l);
          }
          mergeWindow(windows, label, remaining, resetText);
          break;
        }
      }
    }
    return headingLabels.map(([label]) => windows.get(label)).filter(Boolean);
  }

  function providerFor(location) {
    if (!location) return undefined;
    if (location.origin === "https://gemini.google.com" && /^(?:\/u\/\d+)?\/usage\/?$/.test(location.pathname)) return "gemini";
    if (location.origin === "https://platform.minimax.cn" && /^\/console\/usage\/?$/.test(location.pathname)) return "minimax";
    if (location.origin === "https://platform.openai.com" && /^\/settings\/organization\/billing(?:\/overview)?\/?$/.test(location.pathname)) return "openai";
    return undefined;
  }

  function readWindows(document) {
    const roots = collectRoots(document);
    const main = document.querySelector?.("main, [role=main]");
    let textWindows = [];
    if (main) {
      textWindows = parse(main.innerText || "");
    }

    if (!textWindows.length) {
      const cards = new Set();
      for (const root of roots) {
        if (!root?.querySelectorAll) continue;
        const headings = root.querySelectorAll("h1, h2, h3, h4, h5, h6, [role=heading], p, dt, label, div, span");
        for (const element of headings) {
          if (element.childElementCount || (element.getClientRects && !element.getClientRects().length) || element.closest?.("nav, header, aside, footer, [role=dialog]")) continue;
          const title = normalize(element.innerText || element.textContent || "");
          if (!title || title.length > 55 || !matchLabel(title)) continue;
          let card = element;
          for (let depth = 0; card && depth < 6; depth += 1, card = card.parentElement) {
            if (card.matches?.("body, html, nav, header, aside, footer")) break;
            const text = (card.innerText || card.textContent || "").trim();
            if (text.length > 500) break;
            if (parse(text).length) {
              cards.add(text);
              break;
            }
          }
        }
      }
      if (cards.size) {
        textWindows = parse([...cards].join("\n"));
      }
    }

    const barWindows = extractProgressBars(roots);
    if (!textWindows.length) return barWindows;
    if (!barWindows.length) return textWindows;

    const merged = new Map(textWindows.map(w => [w.label, w]));
    for (const w of barWindows) {
      if (!merged.has(w.label)) merged.set(w.label, w);
    }
    return headingLabels.map(([label]) => merged.get(label)).filter(Boolean);
  }

  function readOpenAIBalance(document) {
    const main = document.querySelector?.("main, [role=main]");
    if (main) {
      const hit = parseOpenAIBalance(main.innerText || "");
      if (hit) return hit;
    }
    const bodyText = document.body?.innerText || "";
    return bodyText ? parseOpenAIBalance(bodyText) : undefined;
  }

  function needsLogin(document) {
    if (!document?.querySelectorAll) return false;
    return Array.from(document.querySelectorAll("button, a, [role=button]")).some(element =>
      (!element.getClientRects || element.getClientRects().length) &&
      /^(?:sign in|log ?in|登录|登入|立即登录|请先登录|請先登入)$/i.test(normalize(element.innerText || "")));
  }

  async function readPage(document, location, options = {}) {
    const provider = providerFor(location);
    if (!provider) return undefined;
    const maxAttempts = options.maxAttempts ?? 12;
    const intervalMs = options.intervalMs ?? 400;

    if (provider === "openai") {
      const snapshot = (status, balance = undefined) => ({
        kind: "balance",
        provider: "openai",
        observedAt: new Date().toISOString(),
        status,
        ...(balance ? { currency: balance.currency, amount: balance.amount } : {}),
      });
      try {
        for (let attempt = 0; attempt < maxAttempts; attempt += 1) {
          if (providerFor(location) !== "openai") return undefined;
          const balance = readOpenAIBalance(document);
          if (balance) return snapshot("ok", balance);
          if (attempt < maxAttempts - 1) await new Promise(resolve => setTimeout(resolve, intervalMs));
        }
        return snapshot(needsLogin(document) ? "loginRequired" : "unavailable");
      } catch {
        return snapshot("error");
      }
    }

    const snapshot = (status, windows = [], observedAt = new Date().toISOString(), extra = {}) => ({
      provider, observedAt, status, windows, ...extra,
    });
    try {
      let windows = [];
      for (let attempt = 0; attempt < maxAttempts; attempt += 1) {
        if (providerFor(location) !== provider) return undefined;
        windows = readWindows(document);
        if (windows.some(w => w.label === "5 小时") && windows.some(w => w.label === "每周")) break;
        if (provider === "minimax" && windows.length > 0 && attempt >= 2) break;
        if (attempt < maxAttempts - 1) await new Promise(resolve => setTimeout(resolve, intervalMs));
      }
      if (windows.length) {
        const nowMs = Date.now();
        const enriched = windows.map(w => {
          if (!w.resetAt && w.resetText) {
            const dur = relativeDurationMs(w.resetText);
            if (dur) return { ...w, resetAt: new Date(nowMs + dur).toISOString() };
          }
          return w;
        });
        let extra = {};
        if (provider === "minimax") {
          const mainText = document.querySelector?.("main, [role=main]")?.innerText || "";
          const bodyText = document.body?.innerText || "";
          const creditsInfo = parseMiniMaxCredits(mainText) || (bodyText ? parseMiniMaxCredits(bodyText) : undefined);
          if (creditsInfo) extra = creditsInfo;
        }
        return snapshot("ok", enriched, new Date(nowMs).toISOString(), extra);
      }
      return snapshot(needsLogin(document) ? "loginRequired" : "unavailable");
    } catch {
      return snapshot("error");
    }
  }

  const exported = { parse, parseOpenAIBalance, parseMiniMaxCredits, providerFor, readPage, readWindows, extractProgressBars };

  if (typeof module === "object" && typeof document === "undefined") {
    module.exports = exported;
    return undefined;
  }

  if (typeof globalThis === "object") {
    globalThis.__localQuotaReader = exported;
  }

  if (typeof chrome !== "undefined" && chrome?.runtime?.id && !globalThis.__localQuotaContentScriptLoaded) {
    return readPage(document, location);
  }
  return undefined;
})();
