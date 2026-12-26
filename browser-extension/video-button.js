// 视频上悬停出现 IDM 图标：只在支持的视频站、只对足够大的视频显示，点了走工具栏面板同一条「下载这个视频」。
// 按钮放在独立的 Shadow DOM 里叠在页面上方，不改页面自己的元素和脚本（抖音会检查脚本被改动，见 douyin-hook.js）。
// 不引用 i18n.js：它加载时会翻译整页文字，只能给扩展自己的面板用。
// 声明式加载和后台补载共用同一函数。再次核对主机，防止执行前标签页已经跳转。
function installIDMVideoButton(expectedHost = "", customPage = false) {
  if (expectedHost && location.hostname !== expectedHost) return false;
  function isAlive() {
    try { return Boolean(chrome.runtime?.id); } catch (_) { return false; }
  }
  if (!isAlive()) return false;
  const existing = globalThis.__shandianVideoButton;
  if (existing) {
    if (existing.customPage === customPage) {
      existing.refresh?.();
      return true;
    }
    if (!customPage) return false;
    existing.remove();
  }
  const zh = (chrome.i18n?.getUILanguage?.() || "zh").toLowerCase().startsWith("zh");
  const words = {
    idle: zh ? "用 IDM 下载这个视频" : "Download this video with IDM",
    busy: zh ? "正在交给 IDM…" : "Sending…",
    done: zh ? "已交给 IDM" : "Sent to IDM",
    fail: zh ? "未能添加，请刷新页面或使用工具栏图标" : "Refresh the page or use the toolbar icon",
    stale: zh ? "扩展已更新，请刷新网页后重试" : "Extension updated. Refresh this page",
    offline: zh ? "未连上 IDM，请检查应用是否已启动" : "Cannot reach IDM. Check that the app is running",
    timeout: zh ? "连接超时，请先检查 IDM 任务列表" : "Connection timed out. Check your IDM tasks first",
    rejected: zh ? "IDM 未接受请求，请检查链接或设置" : "IDM declined the request. Check the link or settings",
    uncertain: zh ? "未收到回执，请先检查 IDM 任务列表" : "No response. Check your IDM tasks first",
    worker: zh ? "扩展未响应，请稍后重试" : "The extension is waking up. Please retry",
    noVideo: zh ? "未找到可下载视频，请先播放或打开详情页" : "Play the video or open its details and retry",
  };
  const hostName = location.hostname.toLowerCase();
  const isYouTube = !customPage && /(^|\.)youtube\.com$/.test(hostName);
  const isEmbed = !customPage && (
    (hostName === "player.vimeo.com" && /^\/video\/\d+\/?$/.test(location.pathname)) ||
    (/^(www\.)?youtube(-nocookie)?\.com$/.test(hostName) && /^\/embed\/[\w-]{11}\/?$/.test(location.pathname))
  );
  const playerPath = isEmbed ? location.pathname : null;
  const isFacebook = !customPage && /(^|\.)facebook\.com$/.test(hostName);
  const isX = !customPage && /(^|\.)(x|twitter)\.com$/.test(hostName);
  const isBilibiliLiveHome = /(^|\.)live\.bilibili\.com$/.test(hostName) && !/^\/(?:blanc\/)?\d+(?:\/|$)/.test(location.pathname);
  if (isBilibiliLiveHome) return false;
  const isStockSite = !customPage && /(^|\.)(vjshi|pixabay)\.com$/.test(hostName);
  const isPixabay = !customPage && /(^|\.)pixabay\.com$/.test(hostName);
  // 按长短边过滤信息流小预览，横竖屏共用门槛。素材站仍按卡片宽高判断。
  function isLargeEnough({ width, height }) {
    if (isEmbed) return width >= 240 && height >= 135;
    if (isStockSite) return width >= 180 && height >= 100;
    return Math.max(width, height) >= 400 && Math.min(width, height) >= 225;
  }

  const host = document.createElement("div");
  host.style.cssText = "all: initial; position: fixed; z-index: 2147483647; top: 0; left: 0; display: none; transform: translateX(-100%);";
  const root = host.attachShadow({ mode: "closed" });
  // 沿用 Resources/icon/icon.html 的图形，去掉图标画布的外边距。
  // 自定义站点只注入本函数，内联 SVG 无需向网页公开扩展资源。
  const size = 32;
  // 兼容限制 HTML 字符串注入的页面，保留原图形和各状态的反馈。
  const style = document.createElement("style");
  style.textContent = `
    button { display: block; width: ${size}px; height: ${size}px; padding: 0; border: 0;
      border-radius: 22.45%; background: transparent; cursor: pointer; box-shadow: 0 2px 8px #0005; }
    button:hover:enabled { filter: brightness(1.08); }
    button:active:enabled { filter: brightness(.92); }
    button:focus-visible { outline: 2px solid white; outline-offset: 2px; }
    button:disabled { cursor: default; }
    svg { display: block; width: 100%; height: 100%; pointer-events: none; }
    button:disabled .mark, .feedback { display: none; }
    button[data-x-error]::after {
      content: attr(aria-label); position: absolute; right: 0; top: 38px; width: max-content; max-width: 200px;
      padding: 6px 10px; border-radius: 6px; background: #171717ed; color: white; font: 13px/1.4 system-ui;
      pointer-events: none;
    }
    button[data-state="busy"] .busy, button[data-state="done"] .done,
    button[data-state="fail"] .fail { display: inline; }
    @media (prefers-reduced-motion: no-preference) {
      .busy { transform-origin: center; animation: spin .85s linear infinite; }
      @keyframes spin { to { transform: rotate(360deg); } }
    }
  `;
  function svgNode(name, attributes, ...children) {
    const node = document.createElementNS("http://www.w3.org/2000/svg", name);
    for (const [key, value] of Object.entries(attributes)) node.setAttribute(key, value);
    node.append(...children);
    return node;
  }
  const button = document.createElement("button");
  button.type = "button";
  if (/(^|\.)xinpianchang\.com$/i.test(hostName)) {
    button.title = zh ? "优先下载当前画质，可先在播放器切换清晰度" : "Choose the quality in the player before downloading.";
  }
  button.setAttribute("aria-live", "polite");
  button.append(
    svgNode("svg", {"viewBox": "100 100 824 824", "aria-hidden": "true"},
      svgNode("defs", {},
        svgNode("linearGradient", {"id": "bg", "x1": "0", "y1": "0", "x2": "0", "y2": "1"},
          svgNode("stop", {"offset": "0", "stop-color": "#ff8f2a"}),
          svgNode("stop", {"offset": "1", "stop-color": "#d9480f"})
        ),
        svgNode("radialGradient", {"id": "top", "cx": "512", "cy": "120", "r": "620", "gradientUnits": "userSpaceOnUse"},
          svgNode("stop", {"offset": "0", "stop-color": "#fff", "stop-opacity": ".28"}),
          svgNode("stop", {"offset": "1", "stop-color": "#fff", "stop-opacity": "0"})
        ),
        svgNode("linearGradient", {"id": "white", "x1": "0", "y1": "0", "x2": "0", "y2": "1"},
          svgNode("stop", {"offset": "0", "stop-color": "#fff"}),
          svgNode("stop", {"offset": "1", "stop-color": "#fff1e4"})
        ),
        svgNode("filter", {"id": "ash", "x": "-30%", "y": "-30%", "width": "160%", "height": "160%"},
          svgNode("feDropShadow", {"dx": "0", "dy": "16", "stdDeviation": "16", "flood-color": "#7a2500", "flood-opacity": ".4"})
        )
      ),
      svgNode("rect", {"x": "100", "y": "100", "width": "824", "height": "824", "rx": "185", "fill": "url(#bg)"}),
      svgNode("rect", {"x": "100", "y": "100", "width": "824", "height": "824", "rx": "185", "fill": "url(#top)"}),
      svgNode("g", {"class": "mark", "filter": "url(#ash)"},
        svgNode("path", {"d": "M560 196 L410 470 H520 L452 610 H330 L512 806 L694 610 H566 L640 452 H534 L652 196 Z", "fill": "url(#white)"}),
        svgNode("rect", {"x": "300", "y": "842", "width": "424", "height": "34", "rx": "17", "fill": "#fff"})
      ),
      svgNode("rect", {"x": "101", "y": "101", "width": "822", "height": "822", "rx": "184", "fill": "none", "stroke": "#fff", "stroke-opacity": ".22", "stroke-width": "2"}),
      svgNode("g", {"fill": "none", "stroke": "white", "stroke-width": "76", "stroke-linecap": "round", "stroke-linejoin": "round"},
        svgNode("path", {"class": "feedback busy", "d": "M512 285 A227 227 0 1 1 285 512"}),
        svgNode("path", {"class": "feedback done", "d": "M296 518 L449 666 L737 360"}),
        svgNode("path", {"class": "feedback fail", "d": "M512 285 V555 M512 725 V728"})
      )
    )
  );
  root.append(style, button);
  function setState(state, xError = "") {
    button.dataset.state = state;
    if (xError) button.dataset.xError = "true"; else delete button.dataset.xError;
    button.setAttribute("aria-label", xError || words[state]);
    button.disabled = state !== "idle";
  }
  setState("idle");
  let video = null, xTarget = null, hideTimer = 0, lastMove = 0;
  const controller = new AbortController();
  const signal = controller.signal;
  function remove() {
    if (signal.aborted) return;
    clearTimeout(hideTimer);
    controller.abort();
    host.remove();
    if (globalThis.__shandianVideoButton?.remove === remove) delete globalThis.__shandianVideoButton;
    // 扩展被重新加载后，旧脚本仍需移除页面图标，此时浏览器接口可能已经失效。
    if (isAlive()) chrome.runtime.onMessage?.removeListener?.(onMessage);
  }
  function onMessage(message) {
    if (message.type === "pauseVideoDetection" || (customPage && message.type === "removeCustomVideoButton")) remove();
  }
  chrome.runtime.onMessage?.addListener(onMessage);
  globalThis.__shandianVideoButton = { customPage, remove, refresh: refreshPlayer };

  function isHeroBackgroundVideo(v, r) {
    if (!isStockSite) return false;
    if (v.closest && v.closest("header, [class*='hero'], [class*='banner'], [class*='bg-video'], [class*='background-video']")) return true;
    return v.autoplay && v.muted && v.loop && !v.controls && r.top < 120 && r.width > innerWidth * 0.72;
  }

  function stockCardInfo(v) {
    const srcs = [v.currentSrc, v.src, ...[...v.querySelectorAll("source")].map((s) => s.src)];
    const src = srcs.find((x) => x && /^https?:/i.test(x));
    if (!src) return null;
    const card = v.closest("article, figure, li, [class*='card'], [class*='item'], [class*='cell'], [class*='video']") || v.parentElement;
    const titleEl = card?.querySelector?.("[title], h1, h2, h3, [class*='title'], img[alt], a[aria-label]");
    const rawTitle = (titleEl?.getAttribute?.("title") || titleEl?.getAttribute?.("alt") || titleEl?.getAttribute?.("aria-label") || titleEl?.textContent || document.title || "")
      .replace(/\s+/g, " ").trim().slice(0, 80);
    return { src, title: rawTitle };
  }

  // 优先采用播放器或所属帖子的链接。详情页的时间可能只有文字，没有链接。
  function xVideoURL(v) {
    if (!v?.isConnected || !v.closest) return null;
    function parse(href) {
      if (!href) return null;
      let u;
      try { u = new URL(href, location.href); } catch { return null; }
      if (u.protocol !== "https:" || u.username || u.password || u.port || !/(^|\.)(x|twitter)\.com$/i.test(u.hostname)) return null;
      const m = u.pathname.match(/^\/([a-z0-9_]{1,15}|i\/web)\/status(?:es)?\/([1-9]\d{0,19})(?:\/(video|photo)\/([1-9]\d{0,2}))?\/?$/i);
      if (!m) return null;
      const handle = m[1] === "i/web" ? "i" : m[1];
      return { url: "https://x.com/" + handle + "/status/" + m[2], handle: handle.toLowerCase(), id: m[2], kind: m[3]?.toLowerCase(), index: Number(m[4]) };
    }
    function postOf(node) {
      for (let el = node; el; el = el.parentElement) {
        // 新版的正文 article 只负责布局，帖子链接在它外面的同级位置。
        if (el.matches('article[role="none"]') && el.parentElement?.matches('[role="article"]')) return el.parentElement;
        if (el.matches('article, [role="article"], [data-testid="tweet"], [data-testid="quoteTweet"]')) return el;
        // 引用帖有时是独立的可点击卡片，没有嵌套 article。
        if (el.matches('div[role="link"]') && el.querySelector('time, [id$="-time"], [data-testid="User-Name"], [data-testid="tweetText"]')) return el;
      }
      return null;
    }
    const direct = parse(v.closest("a[href]")?.href);
    if (direct?.kind === "video") return direct.url + "/video/" + direct.index;
    const opened = parse(location.href);
    const dialog = v.closest('[role="dialog"]');
    const owner = postOf(v);
    // 详情页外链卡片的播放器可能是 article 的同级节点，先限定在当前单元或主栏。
    const column = opened && (v.closest('[data-testid="primaryColumn"], main, [role="main"]') || document.body);
    // 媒体轮播本身也可能是 listitem，不能用它截断所属文章，丢掉前面的图片序号。
    const cellSelector = '[data-testid="cellInnerDiv"], [role="listitem"]';
    const cell = !owner && opened ? v.closest(cellSelector) : null;
    const post = owner || cell || dialog || column;
    if (!post || (!owner && dialog && opened?.kind === "video")) {
      const players = (dialog || document).querySelectorAll("video");
      return opened?.kind === "video" && players.length === 1 && players[0] === v
        ? opened.url + "/video/" + opened.index : null;
    }
    const belongs = el => postOf(el) === owner && (owner !== null || el.closest(cellSelector) === cell);
    const isMetadata = el => belongs(el) && !el.closest('[data-testid="tweetText"], [id$="-text"]');
    const links = post.querySelectorAll('a[href] time, a[href][id$="-time"], :scope > a[href][aria-hidden="true"]');
    const statuses = [...links].filter(isMetadata).map(el => parse(el.closest("a[href]")?.href)).filter(Boolean);
    let status = statuses[0];
    if (statuses.some(s => s.id !== status.id)) return null;

    if (!status) {
      if (v.closest('[data-testid="sidebarColumn"], [data-testid="placementTracking"], aside, [role="complementary"]')) return null;
      if (!opened || opened.kind === "photo" || postOf(post.parentElement) ||
          post.matches('[data-testid="quoteTweet"], div[role="link"]')) return null;
      // 详情页主帖常用不带链接的时间；浏览量和媒体链接也能验证帖子编号。
      const evidence = [...post.querySelectorAll('a[href*="/analytics"], a[href*="/photo/"], a[href*="/video/"]')]
        .filter(el => el.href && isMetadata(el))
        .map(el => parse(el.href.replace(/\/analytics\/?(?:[?#].*)?$/, ""))).filter(Boolean);
      if (evidence.some(link => link.id !== opened.id)) return null;
      const standaloneTime = [...post.querySelectorAll('time, [id$="-time"]')]
        .some(el => isMetadata(el) && !el.closest("a[href]"));
      const openedPlayer = opened.kind === "video" && dialog && dialog.querySelectorAll("video").length === 1;
      if (!evidence.length && !standaloneTime && !openedPlayer) {
        // 有些详情页只显示作者和纯文本日期。只看作者区，不采用正文提及、外链或引用的作者。
        const authorLinks = post.querySelectorAll('[data-testid="User-Name"] a[href], a[href][aria-label^="@"]');
        const handles = [...authorLinks].filter(el => el.href && isMetadata(el)).flatMap(el => {
          try {
            const url = new URL(el.href, location.href);
            const handle = url.pathname.match(/^\/([a-z0-9_]{1,15})\/?$/i);
            return url.origin === location.origin && handle ? [handle[1].toLowerCase()] : [];
          } catch { return []; }
        });
        const author = opened.handle;
        if (handles.length && author !== "i") {
          if (handles.some(handle => handle !== author)) return null;
        } else if (!owner) {
          // 只剩主栏时不能把回复、广告或其他播放器当成主帖。
          const players = [...(dialog || column || post).querySelectorAll("video")].filter(el => !postOf(el));
          if (players.length !== 1 || players[0] !== v) return null;
        } else {
          const articles = [...(column || document).querySelectorAll('article, [role="article"], [data-testid="tweet"]')];
          const roots = new Set(articles.map(postOf).filter(Boolean));
          if (roots.size !== 1 || !roots.has(owner)) return null;
        }
      }
      status = opened;
    }

    // X 与下载组件都按全部媒体从 1 编号，图片和未播放的占位卡片也占一个序号。
    const slots = [];
    const mediaSelector = 'video, [data-testid="videoComponent"], [data-testid="videoPlayer"], [data-testid="tweetPhoto"], '
      + '[id$="-attachments"] [role="group"][data-press-control][aria-label], a[href*="/photo/"] img';
    for (const el of post.querySelectorAll(mediaSelector)) {
      // 外链卡片本身可以嵌在正文里。只排除无关的正文图片，不排除所选视频。
      if (!belongs(el) || (!el.contains(v) && !isMetadata(el)) || slots.some(slot => slot.contains(el))) continue;
      slots.push(el);
    }
    const index = slots.findIndex(el => el.contains(v));
    if (index < 0 || slots[index].querySelectorAll("video").length > 1) return null;
    for (const [i, slot] of slots.entries()) {
      const media = parse(slot.closest("a[href]")?.href);
      if (media?.kind && (media.id !== status.id || media.index !== i + 1)) return null;
    }
    if (opened?.kind === "video" && opened.id === status.id && slots.length === 1) {
      return status.url + "/video/" + opened.index;
    }
    return status.url + "/video/" + (index + 1);
  }

  // 有些外链卡片不是帖子里的第 N 个媒体。只传当前播放器的完整视频或同编号主清单。
  function trustedXURL(raw, host) {
    if (!raw || raw.length > 8192) return null;
    try {
      const u = new URL(raw);
      return u.origin === "https://" + host && !u.username && !u.password && !u.hash ? u : null;
    } catch { return null; }
  }
  function xSource(raw) {
    const u = trustedXURL(raw, "video.twimg.com");
    if (!u || /[?&](?:range|start|end)=/i.test(u.search)) return null;
    const m = u.pathname.match(/^\/(ext_tw_video|amplify_video)\/(\d{1,24})\/(?:pu\/)?(?:pl\/[\w.-]+\.m3u8|vid\/(?:avc1\/)?\d+x\d+\/[\w.-]+\.mp4)$/);
    return m && { id: m[1] + "/" + m[2], url: u.href };
  }
  // 信息流滚动后，浏览器资源列表可能已满。只在本页内存中保留最近 64 条有媒体编号的主清单。
  const xMasters = new Map();
  function rememberMasters(entries) {
    for (const { name } of entries) {
      if (!name.startsWith("https://video.twimg.com/") || !name.split("?")[0].endsWith(".m3u8")) continue;
      const media = xSource(name);
      if (!media) continue;
      xMasters.delete(media.id);
      xMasters.set(media.id, media.url);
      if (xMasters.size > 64) xMasters.delete(xMasters.keys().next().value);
    }
  }
  if (isX && typeof PerformanceObserver === "function") {
    const observer = new PerformanceObserver(list => rememberMasters(list.getEntries()));
    observer.observe({ type: "resource", buffered: true });
    signal.addEventListener("abort", () => { observer.disconnect(); xMasters.clear(); });
  }

  function xPlaybackSource(player) {
    const direct = xSource(player.currentSrc || player.src);
    const ids = new Set();
    function thumbnail(raw) {
      const u = trustedXURL(raw, "pbs.twimg.com");
      const m = u?.pathname.match(/^\/(ext_tw_video|amplify_video)_thumb\/(\d{1,24})\//);
      if (m) ids.add(m[1] + "/" + m[2]);
    }
    thumbnail(player.poster);
    // 封面有时与播放器同级，逐层查找到当前卡片为止。
    for (const testID of ["videoPlayer", "videoComponent", "card.wrapper"]) {
      if (ids.size) break;
      const box = player.closest('[data-testid="' + testID + '"]');
      if (!box || box.querySelectorAll("video").length !== 1) continue;
      for (const img of box.querySelectorAll("img[src]")) thumbnail(img.currentSrc || img.src);
      for (const el of box.querySelectorAll('[style*="background-image"]')) {
        thumbnail(el.style.backgroundImage.match(/^url\(["']?([^"')]+)["']?\)$/)?.[1]);
      }
    }
    if (direct) return !ids.size || (ids.size === 1 && ids.has(direct.id)) ? direct.url : null;
    if (ids.size !== 1) return null;
    const [id] = ids;
    if (!xMasters.has(id)) rememberMasters(globalThis.performance?.getEntriesByType?.("resource") || []);
    return xMasters.get(id) || null;
  }

  function rememberXVideo(player) {
    xTarget = { url: xVideoURL(player), path: location.pathname, poster: player.poster, src: player.currentSrc || player.src };
  }

  function selectedXVideo(player) {
    if (!xTarget || !player?.isConnected) return null;
    const url = xVideoURL(player);
    if (!url) return null;
    if (xTarget.poster && player.poster && xTarget.poster.split("?")[0] !== player.poster.split("?")[0]) return null;
    if (xTarget.url) {
      // 站内切换时，用户名和 /i/status/ 两种地址可以指向同一个帖子。
      return url.split("/status/")[1] === xTarget.url.split("/status/")[1] ? url : null;
    }
    // 首次悬停时 DOM 尚未完整，点击时只允许同一详情页、同一播放器补齐证据。
    if (xTarget.path !== location.pathname || !/\/status(?:es)?\/\d+/.test(location.pathname)) return null;
    return xTarget.src && xTarget.src === (player.currentSrc || player.src) ? url : null;
  }

  // 预览卡片须能唯一确定视频。普通播放页继续由原有整页解析处理。
  let previewID = null;
  function youtubeTarget(player) {
    if (!player?.isConnected) return null;
    const card = player.closest?.("ytd-video-preview, #video-preview, ytd-rich-item-renderer, ytd-video-renderer, ytd-grid-video-renderer, ytd-compact-video-renderer, yt-lockup-view-model");
    if (!card) {
      return (location.pathname === "/watch" && new URL(location.href).searchParams.get("v")) ||
        /^\/(shorts|live|embed)\/[^/]+/.test(location.pathname) ? "" : null;
    }
    const ids = new Set();
    for (const a of card.querySelectorAll("a[href]")) {
      try {
        const u = new URL(a.href, location.href);
        if (u.protocol !== "https:" || u.port || u.username || u.password || !/(^|\.)youtube\.com$/i.test(u.hostname)) continue;
        const id = u.pathname === "/watch" ? u.searchParams.get("v") : u.pathname.match(/^\/(?:shorts|live)\/([\w-]+)\/?$/)?.[1];
        if (id && /^[\w-]{11}$/.test(id)) ids.add(id);
      } catch {}
    }
    return ids.size === 1 ? [...ids][0] : null;
  }

  // X 横向轮播会将宽播放器裁在卡片内。命中和定位使用同一可见区域。
  function visibleRect(el, base) {
    if (!isX) return base;
    let left = base.left, top = base.top, right = base.right, bottom = base.bottom;
    let cur = el.parentElement;
    for (let i = 0; cur && i < 12; i++, cur = cur.parentElement) {
      if (cur === document.body || cur === document.documentElement) break;
      const st = getComputedStyle(cur);
      const clipX = /^(hidden|clip|scroll|auto)$/.test(st.overflowX);
      const clipY = /^(hidden|clip|scroll|auto)$/.test(st.overflowY);
      const isArticle = cur.tagName === "ARTICLE";
      if (!clipX && !clipY && !isArticle) continue;
      const cr = cur.getBoundingClientRect();
      if (clipX || isArticle) { left = Math.max(left, cr.left); right = Math.min(right, cr.right); }
      if (clipY || isArticle) { top = Math.max(top, cr.top); bottom = Math.min(bottom, cr.bottom); }
    }
    left = Math.max(left, 0);
    top = Math.max(top, 0);
    right = Math.min(right, innerWidth);
    bottom = Math.min(bottom, innerHeight);
    return { left, top, right, bottom, width: Math.max(0, right - left), height: Math.max(0, bottom - top) };
  }

  function largeVideoAt(x, y) {
    // 放大播放器盖在信息流上方时，不能选到后面的原页面视频。
    const dialog = isX && document.elementFromPoint(x, y)?.closest?.('[role="dialog"]');
    const selector = isEmbed ? "video, #player, #movie_player, .player, .html5-video-player" : "video";
    for (const v of (dialog || document).querySelectorAll(selector)) {
      const base = v.getBoundingClientRect();
      if (isHeroBackgroundVideo(v, base)) continue;
      if (x < base.left || x > base.right || y < base.top || y > base.bottom) continue;
      const r = visibleRect(v, base);
      if (isX && (r.width < size + 24 || r.height < size + 12)) continue;
      if (x < r.left || x > r.right || y < r.top || y > r.bottom) continue;
      if (isYouTube && !isEmbed) {
        const id = youtubeTarget(v);
        if (id === null) continue;
        if (id && r.width >= 240 && r.height >= 135) return v;
      }
      if (isLargeEnough(base)) return v;
    }
    return null;
  }

  function isCoveredByHeader(x, y) {
    const prevDisplay = host.style.display;
    host.style.display = "none";
    const el = document.elementFromPoint(x, y);
    host.style.display = prevDisplay;
    if (!el || el === video || video.contains(el)) return false;
    if (el.closest && el.closest("ytd-masthead, #masthead-container, header, nav")) return true;
    let cur = el;
    for (let i = 0; cur && i < 6; i++, cur = cur.parentElement) {
      if (cur === document.body || cur === document.documentElement) break;
      const pos = getComputedStyle(cur).position;
      if ((pos === "fixed" || pos === "sticky") && !cur.contains(video)) return true;
    }
    return false;
  }

  function place() {
    if (!isAlive()) { remove(); return; }
    if (!video?.isConnected) return hide(true);
    const base = video.getBoundingClientRect();
    const r = visibleRect(video, base);
    if (isX && r.width < size + 24) return hide(true);
    if (isEmbed && location.pathname !== playerPath) return hide(true);
    if (isYouTube && !isEmbed && (previewID === null || previewID !== youtubeTarget(video))) return hide(true);
    const preview = isYouTube && previewID && r.width >= 240 && r.height >= 135;
    const clip = customPage || isYouTube || isX || isEmbed;
    const useLeft = isPixabay && r.width < 560;
    const anchorX = useLeft ? r.left + 12 : (clip ? Math.min(innerWidth, r.right) : r.right) - 12;
    let top = (clip ? Math.max(r.top, 0) : r.top) + 12;
    if (isX && !document.fullscreenElement) top = Math.max(top, 64);
    // YouTube 顶栏固定在窗口上方，滚动后将按钮放在顶栏以下的可见画面内。
    if (isYouTube && !isEmbed && !document.fullscreenElement) {
      const bar = document.querySelector("#masthead-container, ytd-masthead")?.getBoundingClientRect();
      if (bar && bar.left <= anchorX && bar.right >= anchorX && bar.top <= top && bar.bottom > 0) {
        top = Math.max(top, bar.bottom + 12);
      }
    }
    if ((!preview && !isLargeEnough(base)) || (!clip && r.top < 0) || top > innerHeight - 48 || r.bottom < top + size || anchorX < 0 || anchorX > innerWidth) {
      return hide(true);
    }
    const left = useLeft ? anchorX : anchorX - size;
    if (left < 0 || left + size > innerWidth || isCoveredByHeader(left + size / 2, top + size / 2)) return hide(true);
    host.style.transform = useLeft ? "none" : "translateX(-100%)";
    host.style.top = top + "px";
    host.style.left = anchorX + "px";
    const full = isYouTube ? document.fullscreenElement : null;
    const parent = full && full !== video && full.contains(video) ? full : document.documentElement;
    if (host.parentNode !== parent) parent.appendChild(host);
    host.style.display = "block";
  }

  function hide(now) {
    if (button.disabled) return;
    clearTimeout(hideTimer);
    const go = () => { host.style.display = "none"; video = null; };
    if (now) go(); else hideTimer = setTimeout(go, 500);
  }

  // 站内切换可能替换整个播放器。鼠标停在原位时，等新视频就绪后也要恢复图标。
  function refreshPlayer() {
    if (!isAlive()) { remove(); return; }
    if (document.hidden) { hide(true); return; }
    if (video?.isConnected && host.matches(":hover")) { place(); return; }
    const current = document.querySelector?.(isYouTube ? "#movie_player:hover video.html5-main-video, video:hover" : "video:hover");
    if (!current) { hide(true); return; }
    clearTimeout(hideTimer);
    if (isYouTube) previewID = youtubeTarget(current);
    video = current;
    if (isX) rememberXVideo(current);
    place();
  }

  if (isYouTube) {
    for (const type of ["yt-navigate-finish", "loadedmetadata", "fullscreenchange", "visibilitychange"]) {
      document.addEventListener(type, refreshPlayer, { capture: true, signal });
    }
    addEventListener("pageshow", refreshPlayer, { signal });
  }
  refreshPlayer();

  document.addEventListener("mousemove", (e) => {
    if (!isAlive()) { remove(); return; }
    if (e.composedPath().includes(host)) { clearTimeout(hideTimer); return; }
    const now = Date.now();
    // 快速移入后停住时，不能把首次进入播放器的移动事件过滤掉。
    const enteringPlayer = isYouTube && !video && e.target?.closest?.("#movie_player");
    if (!enteringPlayer && now - lastMove < 120) return;
    lastMove = now;
    const found = largeVideoAt(e.clientX, e.clientY);
    if (found) {
      clearTimeout(hideTimer);
      if (isX && (found !== video || !xTarget?.url || xTarget.path !== location.pathname)) rememberXVideo(found);
      if (isYouTube) previewID = youtubeTarget(found);
      video = found;
      place();
    } else if (video) hide(false);
  }, { capture: true, passive: true, signal });
  addEventListener("scroll", () => { if (video) place(); }, { capture: true, passive: true, signal });
  addEventListener("resize", () => { if (video) place(); }, { passive: true, signal });

  document.addEventListener("mouseleave", () => { if (video) hide(false); }, { signal });

  async function sendWithRetry(payload) {
    const page = location.href, player = video;
    for (let attempt = 0; ; attempt++) {
      if (signal.aborted || !isAlive()) throw new Error("Extension context invalidated");
      try {
        return await chrome.runtime.sendMessage(payload);
      } catch (error) {
        // 仅在后台尚未接收时重试。通道在发送后关闭时，任务可能已被接收。
        if (attempt || !/Receiving end does not exist|Could not establish connection/i.test(error?.message)) throw error;
        await new Promise(resolve => setTimeout(resolve, 180));
        if (page !== location.href || player !== video || !player?.isConnected ||
            (payload.type === "downloadXVideo" && selectedXVideo(player) !== payload.url) ||
            (isYouTube && !isEmbed && youtubeTarget(player) !== previewID)) return { ok: false };
      }
    }
  }

  button.addEventListener("click", async (e) => {
    e.preventDefault(); e.stopPropagation();
    if (button.disabled || ((isX || isEmbed) && !e.isTrusted)) return;
    setState("busy");
    let ok = false;
    let xError = "";
    async function send(payload) {
      const response = await sendWithRetry(payload);
      if (response?.ok === true) return true;
      if (response?.noVideo) xError = words.noVideo;
      else if (["timeout", "offline", "rejected"].includes(response?.reason)) xError = words[response.reason];
      return false;
    }
    try {
      const card = isStockSite && video ? stockCardInfo(video) : null;
      if (isEmbed) {
        if (video?.isConnected && playerPath === location.pathname) {
          ok = await send({type: "downloadEmbed", playerPath});
        }
      } else if (isFacebook) {
        const match = typeof facebookVideoSelection === "function" && facebookVideoSelection(location.href, document, video);
        if (!match?.url) {
          xError = zh ? "无法确定视频，请打开详情页重试" : "Open the video details and try again";
        } else {
          ok = await send({ type: "downloadFacebookVideo", url: match.url,
            title: match.title, author: match.author });
        }
      } else if (isX && !location.pathname.startsWith("/i/broadcasts/")) {
        // 点击时再核对一次，避免滚动后复用的播放器已经换帖。失败时绝不退回整页抓取。
        const url = selectedXVideo(video);
        if (!url) {
          xError = /\/status(?:es)?\/\d+/.test(location.pathname)
            ? (zh ? "无法确认视频，请刷新页面或复制视频链接到 IDM" : "Refresh the page or paste the video link into IDM.")
            : (zh ? "无法确定这条视频，请打开原帖重试" : "Couldn’t identify this video. Try opening the original post.");
          xTarget = null;
        } else {
          const playback = xPlaybackSource(video);
          ok = await send({ type: "downloadXVideo", url, playback });
        }
      } else if (isYouTube) {
        const id = youtubeTarget(video);
        if (id !== null && id === previewID) {
          const message = { type: "downloadPage", requireVideo: false, customPage: false };
          if (id) message.youtubeVideoID = id;
          ok = await send(message);
        }
      } else if (card) {
        ok = await send({
          type: "downloadMedia",
          item: { url: card.src, kind: "视频", ext: "mp4", title: card.title, referrer: location.href }
        });
      } else {
        ok = await send({ type: "downloadPage", requireVideo: false, customPage });
      }
    } catch (error) {
      if (/Extension context invalidated/i.test(error?.message)) xError = words.stale;
      else if (/port closed|channel closed/i.test(error?.message)) xError = words.uncertain;
      else if (/Receiving end does not exist|Could not establish connection/i.test(error?.message)) xError = words.worker;
    }
    if (signal.aborted) return;
    if (!ok && !xError) xError = words.fail;
    setState(ok ? "done" : "fail", xError);
    setTimeout(() => {
      if (signal.aborted) return;
      if (xError === words.stale) { remove(); return; }
      setState("idle");
      if (!video) hide(true);
    }, ok ? 2500 : 5000);
  });
  return true;
}
