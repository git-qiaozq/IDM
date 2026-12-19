(() => {
  // The manifest and update-time injection may both run on a newly opened tab.
  if (globalThis.shandianDownloadClickInstalled) return;
  globalThis.shandianDownloadClickInstalled = true;

  // 记录用户真实点击和受信任的页面操作（现代网页按钮常在 JS 获取签名链接后触发下载）。
  let lastActionSentAt = 0;

  // 扩展重载后，旧标签页中的运行环境可能已失效，不能影响网页本身的点击。
  function safeSend(message) {
    try {
      if (chrome.runtime?.id) chrome.runtime.sendMessage(message)?.catch(() => {});
    } catch (_) {}
  }

  function rememberDownloadClick(event) {
    if (!event.isTrusted || (event.type === "click" ? event.button !== 0 : event.button !== 1)) return;
    const now = Date.now();
    const link = event.composedPath().find(node => node instanceof HTMLAnchorElement && node.hasAttribute("href"));
    if (link && /^https?:/i.test(link.href)) {
      safeSend({ type: "downloadLinkClick", url: link.href, time: now });
    }
    if (now - lastActionSentAt >= 300) {
      lastActionSentAt = now;
      safeSend({ type: "downloadUserAction", time: now });
    }
  }

  function rememberDownloadKey(event) {
    if (!event.isTrusted || (event.key !== "Enter" && event.key !== " ")) return;
    const now = Date.now();
    if (now - lastActionSentAt >= 300) {
      lastActionSentAt = now;
      safeSend({ type: "downloadUserAction", time: now });
    }
  }

  document.addEventListener("click", rememberDownloadClick, true);
  document.addEventListener("auxclick", rememberDownloadClick, true);
  document.addEventListener("keydown", rememberDownloadKey, true);
})();
