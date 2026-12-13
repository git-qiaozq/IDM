// 会话开关仅由扩展面板修改。后台休眠后从 session 恢复，不把媒体记录开放给内容脚本。
var videoDetection = (() => {
  const key = "videoDetectionPaused";
  let paused = true;  // 默认关闭侦测
  const ready = chrome.storage.session.get(key).then(data => {
    // session 中有明确值时使用该值，否则保持默认关闭
    if (data[key] !== undefined) paused = data[key] === true;
  });
  let changes = ready;

  async function setPaused(value, tabId) {
    await chrome.storage.session.set({ [key]: value });
    paused = value;
    const [scan] = await Promise.all([
      !paused && Number.isInteger(tabId) ? scanTabMedia(tabId).catch(() => ({ items: [] })) : null,
      refreshBadge(),
      syncCaptureDetection(),
      customButtons.detectionChanged(value, tabId)
    ]);
    return { ok: true, paused, scan };
  }

  chrome.runtime.onMessage.addListener((msg, sender, reply) => {
    if (msg.type === "videoDetectionStatus") {
      ready.then(() => reply({ paused }), () => reply({ paused: true }));
      return true;
    }
    if (msg.type !== "setVideoDetection" || sender.url !== chrome.runtime.getURL("popup.html") ||
        typeof msg.paused !== "boolean") return;
    // 快速切换时先完成前一次清理，再恢复按钮和侦测。
    changes = changes.then(() => setPaused(msg.paused, msg.tabId));
    changes.then(reply, () => reply({ ok: false, paused }));
    changes = changes.catch(() => {});
    return true;
  });
  return { ready, get paused() { return paused; } };
})();
