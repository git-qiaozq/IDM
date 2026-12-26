(() => {
  // The manifest and update-time injection may both run on a newly opened tab.
  if (globalThis.shandianDownloadClickInstalled) return;
  globalThis.shandianDownloadClickInstalled = true;

  // 记录用户真实点击和受信任的页面操作（现代网页按钮常在 JS 获取签名链接后触发下载）。
  let lastActionSentAt = 0;

  // 扩展重载后，旧标签页中的运行环境可能已失效，不能影响网页本身的点击。
  let detached = false;
  function detachIfStale(error) {
    if (detached) return;
    if (error && !/Extension context invalidated/i.test(error.message || String(error))) return;
    detached = true;
    document.removeEventListener?.("click", rememberDownloadClick, true);
    document.removeEventListener?.("auxclick", rememberDownloadClick, true);
    document.removeEventListener?.("keydown", rememberDownloadKey, true);
  }
  function safeSend(message) {
    if (detached) return;
    try {
      if (!chrome.runtime?.id) return detachIfStale();
      chrome.runtime.sendMessage(message)?.catch(detachIfStale);
    } catch (error) { detachIfStale(error); }
  }

  function githubReleasePackage(link) {
    if (location.origin !== "https://github.com" || window.top !== window) return false;
    try { if (chrome.extension?.inIncognitoContext) return false; }
    catch (error) { detachIfStale(error); return false; }
    if (
        link.origin !== location.origin || link.search || link.hash ||
        (link.target && link.target !== "_self")) return false;
    const page = location.pathname.split("/");
    let asset;
    try { asset = link.pathname.split("/").map(decodeURIComponent); } catch (_) { return false; }
    if (asset.slice(1).some(x => !x || x.length > 240 || /[\/\\\u0000-\u001f\u007f]/.test(x))) return false;
    return page[3] === "releases" && asset.length === 7 &&
      page[1]?.toLowerCase() === asset[1]?.toLowerCase() &&
      page[2]?.toLowerCase() === asset[2]?.toLowerCase() &&
      asset[3] === "releases" && asset[4] === "download" && !!asset[5] &&
      /\.(?:zip|tgz|tar\.(?:gz|xz|bz2|zst)|dmg|pkg|exe|msi|7z|rar|AppImage|deb|rpm)$/i.test(asset[6]);
  }

  function showUncertainHandoff() {
    const note = document.createElement("div");
    note.setAttribute("role", "status");
    note.style.cssText = "position:fixed;bottom:22px;right:22px;z-index:2147483647;background:#24292f;color:white;border-radius:8px;padding:12px 16px;max-width:340px;font:14px system-ui;cursor:pointer";
    note.textContent = navigator.language.startsWith("zh")
      ? "未能确认 IDM 是否已接收。先看 IDM 任务，避免重复下载。"
      : "Could not confirm the handoff. Check IDM before downloading again.";
    note.addEventListener("click", () => note.remove(), { once: true });
    document.body?.appendChild(note);
    setTimeout(() => note.remove(), 6000);
  }

  function rememberDownloadClick(event) {
    if (!event.isTrusted || (event.type === "click" ? event.button !== 0 : event.button !== 1)) return;
    const now = Date.now();
    if (detached) return;
    const link = event.composedPath().find(node => node instanceof HTMLAnchorElement && node.hasAttribute("href"));
    if (link && event.type === "click" && !event.defaultPrevented && !event.metaKey &&
        !event.ctrlKey && !event.shiftKey && !event.altKey && githubReleasePackage(link)) {
      try {
        if (!chrome.runtime?.id) return detachIfStale();
        const receipt = chrome.runtime.sendMessage({ type: "githubReleasePackage", url: link.href, time: now });
        event.preventDefault();
        event.stopImmediatePropagation();
        receipt.then(result => { if (!result?.handled) showUncertainHandoff(); }).catch(error => { detachIfStale(error); showUncertainHandoff(); });
      } catch (error) {
        detachIfStale(error);
        if (event.defaultPrevented) showUncertainHandoff();
      }
      return;
    }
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
