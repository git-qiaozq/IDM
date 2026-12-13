const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const js = name => fs.readFileSync('browser-extension/' + name + '.js', 'utf8');
const manifest = JSON.parse(fs.readFileSync('browser-extension/manifest.json', 'utf8'));
const popup = 'chrome-extension://fixture/popup.html';
const tick = () => new Promise(resolve => setImmediate(resolve));

test('暂停时取消仍在等待本机名单的匹配，切换标签不再尝试注入', async () => {
  let finishRules, requests = 0, injections = 0;
  const sent = [];
  const tab = { id: 17, active: true, url: 'https://video.example.org/demo' };
  const event = { addListener() {} };
  const state = { ready: Promise.resolve(), paused: false };
  const ctx = vm.createContext({
    URL, AbortSignal, videoDetection: state,
    chrome: {
      runtime: { getManifest: () => manifest, onStartup: event, onInstalled: event },
      tabs: { onUpdated: event, onActivated: event, query: async () => [tab],
        sendMessage: async (id, msg) => sent.push([id, msg.type]) },
      windows: { onFocusChanged: event },
      scripting: { executeScript: async () => { injections++; } }
    },
    fetch: async () => {
      requests++;
      return { ok: true, json: () => new Promise(resolve => { finishRules = resolve; }) };
    }
  });
  const buttons = vm.runInContext(js('custom-buttons') + '\ncustomButtons', ctx);
  const pending = buttons.refresh(tab);
  await tick();
  state.paused = true;
  await buttons.detectionChanged(true, tab.id);
  finishRules({ hashes: [] });
  await pending;
  await buttons.refresh(tab);
  await buttons.refresh({ ...tab, url: 'https://www.youtube.com/watch?v=test' });
  assert.equal(requests, 1);
  assert.equal(injections, 0);
  assert.deepEqual(sent, [[17, 'pauseVideoDetection']]);
});

function worker(session, takeover) {
  const actions = {}, scans = [], events = [];
  let receive;
  const chrome = {
    runtime: { getManifest: () => manifest, getURL: path => new URL(path, popup).href,
      onMessage: { addListener(fn) { receive = fn; } } },
    storage: {
      local: { get: async () => ({ takeover }) },
      session: { get: async key => ({ [key]: session[key] }), set: async data => Object.assign(session, data) }
    },
    action: {
      async setIcon(icon) { actions.icon = icon; },
      async setTitle({ title }) { actions.title = title; },
      async setBadgeText({ text }) { actions.text = text; },
      async setBadgeBackgroundColor({ color }) { actions.color = color; }
    },
    tabs: { get: async id => ({ id, url: 'https://example.org/watch' }) }
  };
  const context = vm.createContext({
    chrome, T: s => s,
    fetch: async url => ({ blob: async () => url }),
    createImageBitmap: async url => ({ url, close() {} }),
    OffscreenCanvas: class {
      constructor(width, height) { this.width = width; this.height = height; }
      getContext() {
        const marks = [];
        let scale = 1, source;
        return {
          drawImage(bitmap) { source = bitmap.url; },
          scale(x, y) { assert.equal(x, y); scale = x; },
          beginPath() {}, fill() {},
          arc(x, y, r) { marks.push([x - r, y - r, 2 * r, 2 * r].map(v => v * scale)); },
          fillRect(...rect) { marks.push(rect.map(v => v * scale)); },
          getImageData: () => ({ source, width: this.width, height: this.height, marks })
        };
      }
    },
    customButtons: { async detectionChanged(paused, tabId) { events.push([paused, tabId]); } },
    async syncCaptureDetection() {},
    async scanPageMedia(id) { scans.push(id); return [{ url: 'fresh' }]; },
    async capturedForTab() { return { items: [{ url: 'fresh' }, { url: 'captured' }] }; },
    isQingqueAttachment: () => false
  });
  const bg = js('background');
  vm.runInContext(bg.slice(bg.indexOf('async function enabled()'), bg.indexOf('async function headersFor(')) +
    bg.slice(bg.indexOf('async function scanTabMedia('), bg.indexOf('chrome.runtime.onInstalled.addListener(')), context);
  vm.runInContext(js('video-detection'), context);
  function send(msg, url = popup) {
    return new Promise(resolve => { if (!receive(msg, { url }, resolve)) resolve(null); });
  }
  return { actions, events, scans, context, send,
    toggle: (paused, url) => send({ type: 'setVideoDetection', tabId: 17, paused }, url) };
}

test('暂停角标优先，休眠后保持暂停，恢复仅重扫当前页，接管关闭标记复原', async () => {
  const session = {};
  let w = worker(session, false);
  assert.equal((await w.send({ type: 'videoDetectionStatus' })).paused, false);
  assert.equal(await w.toggle(true, 'https://example.org/'), null);
  assert.equal((await w.toggle(true)).paused, true);
  assert.equal(w.actions.text, '', '停用浏览器自带的大文字角标');
  for (const size of [16, 32]) {
    const image = w.actions.icon.imageData[size];
    assert.equal(image.source, new URL(manifest.action.default_icon[size], popup).href);
    assert.equal(image.width, size);
    assert.equal(image.height, size);
    assert.equal(image.marks.length, 3);
    for (const [x, y, width, height] of image.marks) {
      assert.ok(x >= size * 11 / 16 && y >= size * 11 / 16);
      assert.ok(width > 0 && height > 0 && x + width <= size && y + height <= size);
    }
  }
  assert.match(w.actions.title, /暂停.*接管下载已关闭/);
  await w.context.scanTabMedia(17);
  assert.equal(w.scans.length, 0);
  assert.deepEqual(w.events, [[true, 17]]);
  w = worker(session, false);
  assert.equal((await w.send({ type: 'videoDetectionStatus' })).paused, true);
  const result = await w.toggle(false);
  assert.deepEqual(Array.from(result.scan.items, x => x.url), ['fresh', 'captured']);
  assert.deepEqual(w.scans, [17]);
  assert.equal(w.actions.text, '关');
  assert.deepEqual(w.actions.icon.path, manifest.action.default_icon);
  assert.deepEqual(w.events, [[false, 17]]);
  await w.toggle(true);
  assert.equal((await worker({}, true).send({ type: 'videoDetectionStatus' })).paused, false);
});

test('已暂停时打开的页面不装按钮，恢复可立即挂载，迟到的状态回复不会重新显示按钮', async () => {
  const entry = manifest.content_scripts.find(row => row.js.includes('video-button.js'));
  assert.ok(entry.js.includes('video-init.js'));
  const requests = [];
  let message, mounted = 0;
  const ctx = vm.createContext({
    chrome: { runtime: { id: 'fixture', onMessage: { addListener(fn) { message = fn; } },
      sendMessage: () => new Promise(resolve => requests.push(resolve)) } },
    document: { readyState: 'complete' }, location: new URL('https://www.youtube.com/watch?v=demo'),
    addEventListener() {},
    installIDMVideoButton() { mounted++; ctx.__shandianVideoButton = { remove() { mounted--; delete ctx.__shandianVideoButton; } }; }
  });
  vm.runInContext(js('video-init'), ctx);
  message({ type: 'pauseVideoDetection' });
  requests.shift()({ paused: false });
  await tick();
  assert.equal(mounted, 0);
  message({ type: 'resumeVideoDetection' });
  requests.shift()({ paused: false });
  await tick();
  assert.equal(mounted, 1);
  message({ type: 'pauseVideoDetection' });
  assert.equal(mounted, 0);
});
