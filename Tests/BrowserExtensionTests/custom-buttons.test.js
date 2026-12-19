const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { createHash, webcrypto } = require('node:crypto');
const js = name => fs.readFileSync('browser-extension/' + name + '.js', 'utf8');
const event = () => {
  const listeners = new Set();
  return { addListener: f => listeners.add(f), removeListener: f => listeners.delete(f),
    send: msg => { for (const f of listeners) f(msg); } };
};
const onMessage = event();
const tab = { active: true, id: 9, url: 'https://video.example.org/watch/42?private=demo' };
let installed = 0, lookups = 0, sent, removed = false, allowed = true;
let button, host, move, shadow, resetButton;
let calls = 0, accept = true;
const video = {
  isConnected: true,
  getBoundingClientRect: () => ({ left: 40, top: 20, width: 960, height: 540, right: 1000, bottom: 560 }),
};
const chrome = {
  runtime: { id: 'test', onMessage, onStartup: event(), onInstalled: event(),
    async sendMessage(msg) { calls++; sent = msg; return { ok: accept }; } },
  tabs: { onUpdated: event(), onActivated: event(), query: async () => [tab],
    sendMessage: async (id, msg) => { assert.equal(id, tab.id); onMessage.send(msg); } },
  windows: { onFocusChanged: event(), WINDOW_ID_NONE: -1 },
  scripting: { executeScript: async ({func, args, target}) => {
    assert.equal(target.tabId, tab.id);
    assert.deepEqual(Array.from(args), ['video.example.org', true]);
    // 模拟 Chrome 的独立执行环境，注入函数不能访问后台闭包。
    vm.runInContext('(' + func.toString() + ')(...' + JSON.stringify(args) + ')', page);
  } }
};
const page = vm.createContext({ chrome, AbortController, innerWidth: 1200, innerHeight: 800,
  location: new URL(tab.url), setTimeout: fn => { resetButton = fn; return 1; }, clearTimeout() {}, addEventListener() {},
  document: {
    createElement: () => {
      installed++;
      button = {
        dataset: {}, attributes: {}, textContent: '',
        setAttribute(key, value) { this.attributes[key] = value; },
        addEventListener(type, fn) { if (type === 'click') this.click = fn; }
      };
      shadow = { querySelector: () => button };
      host = { style: {}, attachShadow: () => shadow, remove: () => { removed = true; } };
      return host;
    },
    documentElement: { appendChild(v) { v.isConnected = true; } },
    elementFromPoint: () => video,
    querySelectorAll: s => s === 'video' ? [video] : [],
    addEventListener(type, fn) { if (type === 'mousemove') move = fn; }
  }
});
require('./button-dom.cjs')(page.document);
const worker = vm.createContext({ URL, AbortSignal, crypto: webcrypto, TextEncoder, btoa, chrome,
  fetch: async (url, options) => {
    assert.equal(url, 'http://127.0.0.1:6800/extension/custom-video-buttons');
    assert.equal(options.body, undefined);
    const hashes = allowed ? [createHash('sha256').update('example.org').digest('base64')] : [];
    return {ok: true, json: async () => ({ hashes })};
  },
  isCustomVideoPage: async url => { lookups++; return !url.endsWith('.mp4'); }
});
vm.runInContext(js('video-button'), worker);
const custom = vm.runInContext(js('custom-buttons') + '\ncustomButtons', worker);
(async () => {
  await custom.refresh({ ...tab, url: 'https://notexample.org/watch' });
  await custom.refresh({ ...tab, active: false });
  assert.equal(lookups, 0);
  assert.equal(installed, 0);
  await custom.refresh({ ...tab, url: 'https://video.example.org/file.mp4' });
  assert.equal(installed, 0);
  await custom.active();
  await custom.refresh(tab);
  assert.equal(installed, 1);
  move({ clientX: 500, clientY: 300, composedPath: () => [video] });
  assert.equal(host.style.display, 'block');
  assert.equal(host.style.left, '988px');
  assert.equal(host.style.top, '32px');
  const icon = fs.readFileSync('Resources/icon/icon.html', 'utf8');
  const arrow = icon.match(/<path d="([^"]+)"/)[1];
  assert.equal(button.icon.name, 'svg');
  const paths = button.icon.children.flatMap(node => node.children).filter(node => node.name === 'path');
  assert.ok(paths.some(node => node.attributes.d === arrow), '悬浮按钮使用应用图标的闪电箭头');
  assert.deepEqual(paths.slice(-3).map(node => node.attributes.class), ['feedback busy', 'feedback done', 'feedback fail']);
  function checkState(state) {
    assert.equal(button.dataset.state, state);
    assert.equal(button.disabled, state !== 'idle');
    assert.ok(button.attributes['aria-label']);
    assert.equal(button.textContent, '');
    assert.equal(button.attributes.title, undefined);
  }
  const click = () => button.click({ preventDefault() {}, stopPropagation() {} });
  checkState('idle');
  const first = click();
  checkState('busy');
  await click();
  await first;
  assert.equal(calls, 1);
  assert.equal(sent.type, 'downloadPage');
  assert.equal(sent.customPage, true);
  checkState('done');
  resetButton();
  checkState('idle');
  accept = false;
  await click();
  checkState('fail');
  resetButton();
  checkState('idle');
  allowed = false;
  await custom.active();
  assert.equal(removed, true);
  console.log('自定义网站悬浮按钮定位、整页下载、重复注入保护和移除测试通过');
})().catch(err => { console.error(err); process.exitCode = 1; });
