// 只有完整版扩展能获取本机名单的摘要。自动匹配不上传浏览地址，也不把名单写进扩展存储。
const customButtons = (() => {
  const pending = new Map();
  let reading;

  async function readRules() {
    const response = await fetch("http://127.0.0.1:6800/extension/custom-video-buttons", {
      method: "POST", cache: "no-store", signal: AbortSignal.timeout(1500)
    });
    if (!response.ok) throw new Error("Local settings unavailable");
    return new Set((await response.json()).hashes);
  }

  async function matches(hostname, hashes) {
    if (!hashes.size) return false;
    const labels = hostname.toLowerCase().replace(/\.$/, "").split(".");
    const encoder = new TextEncoder();
    for (let i = 0; i < labels.length - 1; i++) {
      const data = encoder.encode(labels.slice(i).join("."));
      const digest = await crypto.subtle.digest("SHA-256", data);
      if (hashes.has(btoa(String.fromCharCode(...new Uint8Array(digest))))) return true;
    }
    return false;
  }

  async function refresh(tab, restoreOpen = false) {
    if (!Number.isInteger(tab?.id) || tab.discarded || !/^https?:\/\//i.test(tab.url)) return;
    const url = new URL(tab.url);
    const builtIn = /(^|\.)(youtube|x|twitter)\.com$/i.test(url.hostname);
    if (url.username || url.password || (!tab.active && !(restoreOpen && builtIn))) return;
    const token = {};
    pending.set(tab.id, token);
    try {
      // 更新扩展不会重新加载已打开的网页。补载 YouTube 和 X，无需刷新信息流或读取本机名单。
      if (!builtIn) {
        reading ??= readRules().finally(() => { reading = undefined; });
        // 仅已匹配的主机再检查文件后缀等规则，避免把直链误作视频页。
        const enabled = await matches(url.hostname, await reading) && await isCustomVideoPage(tab.url);
        if (pending.get(tab.id) !== token) return;
        if (!enabled) {
          await chrome.tabs.sendMessage(tab.id, { type: "removeCustomVideoButton" }, { frameId: 0 }).catch(() => {});
          return;
        }
      }
      await chrome.scripting.executeScript({
        target: { tabId: tab.id }, func: installIDMVideoButton, args: [url.hostname, !builtIn]
      });
    } catch (_) {
      // IDM 尚未启动、标签页已关闭或浏览器不允许注入。下次激活页面时再检查。
    } finally {
      if (pending.get(tab.id) === token) pending.delete(tab.id);
    }
  }

  async function active(restoreOpen = false) {
    const [tab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true }).catch(() => []);
    if (!restoreOpen) return refresh(tab);
    // 用户通常在扩展管理页点重新加载，只处理当前页会漏掉后台的视频。
    const pages = await chrome.tabs.query({
      url: ["*://*.youtube.com/*", "*://*.x.com/*", "*://*.twitter.com/*"], discarded: false
    }).catch(() => []);
    if (tab && !pages.some(page => page.id === tab.id)) pages.push(tab);
    await Promise.all(pages.map(page => refresh(page, true)));
  }

  chrome.tabs.onUpdated.addListener((_, change, tab) => {
    if (change.url || change.status === "complete") void refresh(tab);
  });
  chrome.tabs.onActivated.addListener(({ tabId }) => {
    chrome.tabs.get(tabId).then(refresh).catch(() => {});
  });
  chrome.windows.onFocusChanged.addListener(id => {
    if (id !== chrome.windows.WINDOW_ID_NONE) void active();
  });
  chrome.runtime.onInstalled.addListener(() => active(true));
  chrome.runtime.onStartup.addListener(() => active(true));
  return { active, refresh };
})();
