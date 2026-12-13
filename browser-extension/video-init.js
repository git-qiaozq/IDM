// 会话状态只由后台读取，网页脚本不需要访问扩展的临时媒体记录。
(() => {
  let revision = 0;
  const douyin = /(^|\.)douyin\.com$/i.test(location.hostname);
  function apply(paused) {
    // 抖音在网页主环境解析播放信息，只传递开关，不传递网址或媒体数据。
    if (douyin) document.dispatchEvent(new CustomEvent("idm-video-detection", { detail: !paused }));
    if (paused) globalThis.__shandianVideoButton?.remove();
    else if (document.readyState !== "loading") installIDMVideoButton();
  }
  function sync() {
    const request = ++revision;
    if (!chrome.runtime?.id) return;
    chrome.runtime.sendMessage({ type: "videoDetectionStatus" }).then(state => {
      if (request !== revision) return;
      apply(state?.paused !== false);
    }).catch(() => {});
  }
  chrome.runtime.onMessage.addListener(message => {
    if (message.type === "pauseVideoDetection") { revision++; apply(true); }
    if (message.type === "resumeVideoDetection") sync();
  });
  addEventListener("pageshow", event => { if (event.persisted) sync(); });
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", sync, { once: true });
    if (douyin) sync();
  } else sync();
})();
