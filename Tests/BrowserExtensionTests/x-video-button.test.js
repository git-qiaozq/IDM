const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const source = name => fs.readFileSync('browser-extension/' + name + '.js', 'utf8');
const background = source('background');
const feed = 'https://x.com/home';
const post = 'https://x.com/example/status/2128537845342130452';

// 运行前台按钮和后台消息处理，最后一步拦住发往本机的请求。
function setup(page = feed, resources = []) {
  let listener, move, observe;
  const requests = [], messages = [];
  const sender = { url: page, tab: { id: 12, url: page }, frameId: 0 };
  const send = msg => new Promise(resolve => listener(msg, sender, resolve));
  const chrome = { runtime: {
    id: 'test', onMessage: { addListener(fn) { listener = fn; } },
    sendMessage(msg) { messages.push(msg); return send(msg); }
  } };
  vm.runInNewContext(background.slice(background.indexOf('async function downloadXVideo('),
    background.indexOf('chrome.runtime.onInstalled.addListener(')), {
    chrome, URL, sendToApp: async (...args) => { requests.push(args); return true; }
  });

  const article = {
    matches: s => s.includes('article'), times: [], slots: [],
    querySelectorAll(s) {
      if (s.includes('time')) return this.times;
      if (s.includes('/analytics')) return this.slots.filter(el => el.href);
      return this.slots;
    }
  };
  function child(parentElement, href) {
    return {
      parentElement, isConnected: true, matches: () => false,
      closest(s) { return s === 'a[href]' && this.href ? this : null; }, href,
      contains(node) { return this === node || !!node.parentElement && this.contains(node.parentElement); },
      querySelectorAll: () => []
    };
  }
  const time = child(article, '/example/status/2128537845342130452?s=20');
  const slot = child(article);
  const video = Object.assign(child(slot), {
    paused: true, src: 'blob:https://x.com/fixture',
    getBoundingClientRect: () => ({ left: 50, right: 337, top: 50, bottom: 560, width: 287, height: 510 })
  });
  const other = { paused: false, src: 'https://media.example.org/neighbor.mp4',
    getBoundingClientRect: () => ({ left: 400, right: 1100, top: 10, bottom: 510, width: 700, height: 500 }) };
  article.times.push(time);
  article.slots.push(slot, video);
  const button = { dataset: {}, setAttribute() {}, addEventListener(type, fn) { this[type] = fn; } };
  const host = { style: {}, attachShadow: () => ({ querySelector: () => button }) };
  const location = new URL(page);
  const document = {
    createElement: () => host, documentElement: { appendChild(el) { el.parentNode = this; } },
    elementFromPoint: () => video, querySelectorAll: s => s === 'video' ? [other, video] : [],
    addEventListener(type, fn) { if (type === 'mousemove') move = fn; }
  };
  require('./button-dom.cjs')(document);
  vm.runInNewContext(source('video-button') + '\ninstallIDMVideoButton()', {
    chrome: { runtime: { ...chrome.runtime, onMessage: undefined } }, URL, location, document, AbortController,
    PerformanceObserver: class {
      constructor(fn) { observe = name => fn({getEntries: () => [{name}]}); }
      observe() {}
      disconnect() {}
    },
    getComputedStyle: node => node.style || {},
    performance: { getEntriesByType: () => resources.map(name => ({ name })) },
    innerWidth: 1200, innerHeight: 800, addEventListener() {}, clearTimeout, setTimeout() {}
  });
  return { host, observe, document, location, article, child, time, slot, video, button, requests, messages, sender, send,
    hover: () => move({ clientX: 90, clientY: 110, composedPath: () => [video] }),
    click: (isTrusted = true) => button.click({ isTrusted, preventDefault() {}, stopPropagation() {} })
  };
}

test('点击暂停的 X 视频只交接该帖，忽略另一条正在播放的大视频和重复点击', async () => {
  const h = setup();
  h.hover();
  await h.click(false);
  assert.equal(h.messages.length, 0);
  await Promise.all([h.click(), h.click()]);
  assert.equal(h.button.dataset.state, 'done');
  assert.deepEqual(h.requests, [[post + '/video/1', post + '/video/1', undefined, 12, 'xVideoButton']]);
});

test('混合媒体计入图片和未播放的占位卡片，同一播放器只计一次', async () => {
  const h = setup();
  h.article.slots.unshift(h.child(h.article, post + '/photo/1'), h.child(h.article));
  h.hover();
  await h.click();
  assert.equal(h.requests[0][0], post + '/video/3');
});

test('新版信息流使用外层帖子链接和纯文本时间链接，两者冲突时拒绝下载', async () => {
  for (const variant of ['both', 'time', 'card', 'conflict']) {
    const h = setup();
    const outer = {
      matches: s => s.includes('[role="article"]'),
      querySelectorAll(s) {
        if (s.includes('time')) {
          const links = [];
          if (s.includes('[id$="-time"]') && variant !== 'card') links.push(h.time);
          if (s.includes(':scope > a[href][aria-hidden="true"]') && variant !== 'time') {
            links.push(h.child(outer, variant === 'conflict' ? '/other/status/789' : post));
          }
          return links;
        }
        return s.includes('data-press-control') ? [h.child(h.article), h.slot, h.video] : [h.video];
      }
    };
    h.article.parentElement = outer;
    h.article.matches = s => s.includes('article[role="none"]');
    h.hover();
    await h.click();
    assert.deepEqual(h.requests.map(r => r[0]), variant === 'conflict' ? [] : [post + '/video/2'], variant);
  }
});

test('优先采用播放器自身的完整视频链接，保留序号并去掉分享参数', async () => {
  const h = setup();
  h.video.href = 'https://twitter.com/demo/status/123/video/2?s=46#t';
  h.hover();
  await h.click();
  assert.equal(h.requests[0][0], 'https://x.com/demo/status/123/video/2');
});

test('引用帖单独定位，不能借用外层帖子的时间或媒体序号', async () => {
  for (const identifiable of [true, false]) {
    const h = setup();
    const quote = { matches: s => s.includes('div[role="link"]'), querySelector: () => true,
      parentElement: h.article, querySelectorAll: s => h.article.querySelectorAll(s) };
    h.slot.parentElement = quote;
    h.article.slots.unshift(h.child(h.article));
    if (identifiable) h.article.times.push(h.child(quote, '/quoted/status/999'));
    h.hover();
    await h.click();
    assert.deepEqual(h.requests.map(args => args[0]), identifiable ? ['https://x.com/quoted/status/999/video/1'] : []);
  }
});

test('时间链接缺失、冲突或悬停后换帖、播放器移除时提示失败，不请求整页下载', async () => {
  for (const change of [
    h => { h.article.times = []; },
    h => { h.article.times.push(h.child(h.article, '/other/status/789')); },
    h => { h.time.href = '/another/status/456'; },
    h => { h.video.isConnected = false; }
  ]) {
    const h = setup();
    h.hover();
    change(h);
    await h.click();
    assert.equal(h.button.dataset.state, 'fail');
    assert.equal(h.messages.length, 0);
  }
});

test('确认下载入口拒绝非 X 页面、子框架、非帖子和未指定媒体的请求', async () => {
  const h = setup();
  const send = url => h.send({ type: 'downloadXVideo', url });
  for (const url of [post, feed, post + '/photo/2', post + '/video/0', post + '/video/2?x=1',
    'https://x.com.example.org/a/status/1/video/1']) assert.equal((await send(url)).ok, false);
  h.sender.frameId = 1;
  assert.equal((await send(post + '/video/1')).ok, false);
  h.sender.frameId = 0;
  h.sender.url = h.sender.tab.url = 'https://notx.com/';
  assert.equal((await send(post + '/video/1')).ok, false);
  assert.equal(h.requests.length, 0);
});

test('原帖的时间没有链接时沿用当前帖地址，保留混合媒体的序号', async () => {
  const h = setup(post + '?s=20');
  h.article.times = [];
  h.article.slots.unshift(h.child(h.article, post + '/photo/1'));
  h.hover();
  await h.click();
  assert.equal(h.requests[0]?.[0], post + '/video/2');
});

test('帖子详情只有未链接的主帖时可定位，页面切换后拒绝使用旧选择', async () => {
  for (const changed of [false, true]) {
    const h = setup(post);
    h.article.times = [];
    h.document.querySelectorAll = s => s === 'video' ? [h.video] : [h.article];
    h.hover();
    if (changed) h.location.pathname = '/someone/status/555';
    await h.click();
    assert.deepEqual(h.requests.map(x => x[0]), changed ? [] : [post + '/video/1']);
  }
});

test('详情页的回复和引用视频不得套用主帖地址', async () => {
  const reply = setup(post);
  reply.time.href = '/another/status/987';
  reply.hover();
  await reply.click();
  assert.equal(reply.requests[0]?.[0], 'https://x.com/another/status/987/video/1');
  const quote = setup(post);
  quote.article.times = [];
  quote.slot.parentElement = { matches: s => s.includes('div[role="link"]'), querySelector: () => true,
    parentElement: quote.article, querySelectorAll: s => quote.article.querySelectorAll(s) };
  quote.hover();
  await quote.click();
  assert.equal(quote.requests.length, 0);
});

test('独立视频详情没有 article 也能保留地址中的媒体序号', async () => {
  const h = setup(post + '/video/3?ref=share');
  h.slot.parentElement = null;
  h.document.querySelectorAll = s => s === 'video' ? [h.video] : [];
  h.hover();
  await h.click();
  assert.equal(h.requests[0]?.[0], post + '/video/3');
});

test('详情页中多个帖子同时出现时，只用主帖自己的时间或媒体证据', async () => {
  for (const kind of ['time', 'analytics', 'another', 'none']) {
    const h = setup(post);
    h.article.times = kind === 'time' ? [h.child(h.article)] : [];
    h.document.querySelectorAll = s => s === 'video' ? [h.video] : [h.article, {matches: () => true}];
    if (kind === 'analytics' || kind === 'another') {
      const link = h.child(h.article, (kind === 'analytics' ? post : '/example/status/999') + '/analytics');
      const query = h.article.querySelectorAll.bind(h.article);
      h.article.querySelectorAll = s => s.includes('/analytics') ? [link] : query(s);
    }
    h.hover();
    await h.click();
    assert.deepEqual(h.requests.map(r => r[0]), ['time','analytics'].includes(kind) ? [post + '/video/1'] : [], kind);
  }
});

test('详情弹层覆盖信息流时选弹层视频，不取下层播放器', async () => {
  const h = setup(post + '/video/2');
  h.slot.parentElement = null;
  const dialog = {querySelectorAll: () => [h.video]};
  h.video.closest = s => s.includes('dialog') ? dialog : null;
  const underneath = h.child(h.article, '/neighbor/status/999/video/1');
  underneath.getBoundingClientRect = h.video.getBoundingClientRect;
  h.document.querySelectorAll = () => [underneath, h.video];
  h.hover();
  await h.click();
  assert.equal(h.requests[0]?.[0], post + '/video/2');
});

test('外链卡片位于详情主栏但没有 article，仍按当前帖定位，不提交外链', async () => {
  const h = setup(post + '?s=46');
  const main = h.child(null);
  main.querySelectorAll = s => s === 'video' ? [h.video] : s.startsWith('video,') ? [h.slot,h.video] : [];
  h.slot.parentElement = main;
  h.video.closest = s => s === 'a[href]' ? h.child(main, 'https://example.org/out')
    : s.includes('primaryColumn') ? main : null;
  h.hover();
  await h.click();
  assert.deepEqual(h.requests.map(r => r[0]), [post + '/video/1']);
});

test('外链卡片内的播放器可归属主帖，正文里的其他帖子链接不能作证', async () => {
  const h = setup(post);
  h.article.times = [];
  h.document.querySelectorAll = s => s === 'video' ? [h.video] : [h.article];
  h.video.closest = s => s.includes('tweetText') ? h.slot : null;
  h.article.slots = [h.video];
  h.hover();
  await h.click();
  assert.equal(h.requests[0]?.[0], post + '/video/1');
});

test('详情页使用普通文字时间和作者链接，回复同时存在也能选到主帖', async () => {
  for (const sameAuthor of [true, false]) {
    const h = setup(post);
    const author = h.child(h.article, sameAuthor ? '/example' : '/other');
    const query = h.article.querySelectorAll.bind(h.article);
    h.article.times = [];
    h.article.querySelectorAll = s => s.includes('User-Name') ? [author] : query(s);
    h.document.querySelectorAll = s => s === 'video' ? [h.video] : [h.article,{matches:()=>true}];
    h.hover();
    await h.click();
    assert.deepEqual(h.requests.map(r => r[0]), sameAuthor ? [post + '/video/1'] : []);
  }
});

test('悬停后才补齐帖子证据时重新核对，复用播放器换源时拒绝交接', async () => {
  for (const changed of [true, false]) {
    const h = setup(post);
    h.article.times = [];
    h.hover();
    h.article.times.push(h.time);
    if (changed) h.video.src = 'blob:https://x.com/other';
    await h.click();
    assert.deepEqual(h.requests.map(r => r[0]), changed ? [] : [post + '/video/1']);
  }
});

test('只交接封面编号一致的 X 主清单，忽略最近播放的邻帖和分片', async () => {
  const url = 'https://video.twimg.com/amplify_video/123/pl/selected.m3u8?tag=14';
  const h = setup(post, [url, url.replace('/123/', '/124/'), url.replace('/pl/', '/pl/avc1/720x1280/'),
    url.replace('amplify_video','ext_tw_video'), url.replace('selected.m3u8','seg.m4s')]);
  h.video.poster = 'https://pbs.twimg.com/amplify_video_thumb/123/img/cover.jpg?name=small';
  h.hover();
  await h.click();
  assert.equal(h.requests.length, 1);
  assert.equal(h.requests[0][0], post + '/video/1');
  assert.equal(h.requests[0][6], url);
});

test('X 卡片不猜测 blob 对应资源，不提交分段、外链或冒充媒体域名的地址', async () => {
  const mp4 = 'https://video.twimg.com/ext_tw_video/345/vid/avc1/720x1280/file.mp4?tag=1';
  for (const input of [mp4, 'blob:https://x.com/id', 'https://example.org/link',
      mp4.replace('twimg.com','twimg.com.example.org'), mp4 + '&range=1', mp4.replace('.mp4','.m4s')]) {
    const h = setup(post, ['https://video.twimg.com/amplify_video/123/pl/master.m3u8']);
    h.video.currentSrc = input;
    h.hover();
    await h.click();
    assert.equal(h.requests[0][6], input === mp4 ? mp4 : undefined);
  }
});

test('滚动后资源列表已满仍可匹配播放器，复用时封面变更则停止交接', async () => {
  const master = 'https://video.twimg.com/ext_tw_video/345/pu/pl/main.m3u8?tag=1';
  for (const changed of [false, true]) {
    const h = setup(post);
    h.observe(master);
    h.observe(master.replace('345', '678'));
    h.video.poster = 'https://pbs.twimg.com/ext_tw_video_thumb/345/pu/img/demo.jpg';
    h.hover();
    if (changed) h.video.poster = h.video.poster.replace('345', '678');
    await h.click();
    assert.deepEqual(h.requests.map(r => r[6]), changed ? [] : [master]);
  }
});

test('外层卡片封面须唯一，播放器直接地址与封面矛盾时不交接备用地址', async () => {
  const master = 'https://video.twimg.com/amplify_video/345/pl/main.m3u8';
  for (const kind of ['one', 'multiple', 'conflict']) {
    const h = setup(post, [master]);
    const img = {src: 'https://pbs.twimg.com/amplify_video_thumb/345/img/demo.jpg'};
    const card = { querySelectorAll: s => s === 'video' ? [h.video] : s === 'img[src]'
      ? (kind === 'multiple' ? [img, {src: img.src.replace('345', '678')}] : [img]) : [] };
    h.video.closest = selector => selector.includes('card.wrapper') ? card : null;
    if (kind === 'conflict') h.video.currentSrc = master.replace('345', '678');
    h.hover();
    await h.click();
    assert.equal(h.requests.length, 1);
    assert.equal(h.requests[0][6], kind === 'one' ? master : undefined);
  }
});

test('X 横向轮播用文章和裁剪容器的交集定位，裁掉的播放器不响应', () => {
  for (const right of [250, 75, 1100]) {
    const h = setup();
    h.slot.style = {overflowX:'hidden'};
    h.slot.getBoundingClientRect = () => ({left:40,right,top:0,bottom:650});
    h.article.tagName = 'ARTICLE';
    h.article.getBoundingClientRect = () => ({left:40,right:310,top:90,bottom:600});
    h.video.getBoundingClientRect = () => ({left:10,right:1050,top:55,bottom:640,width:1040,height:585});
    h.hover();
    if (right === 75) {
      assert.notEqual(h.host.style.display, 'block');
    } else {
      assert.equal(h.host.style.display, 'block');
      assert.equal(h.host.style.left, Math.min(right,310) - 12 + 'px');
      assert.equal(h.host.style.top, '102px');
    }
  }
});
