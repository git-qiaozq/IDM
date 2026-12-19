const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const script = new vm.Script(fs.readFileSync('browser-extension/video-button.js', 'utf8') + '\ninstallIDMVideoButton()');

function player(hostname, width, height) {
  const events = {};
  const listen = (type, fn) => { events[type] = fn; };
  let top = 0;
  const video = {
    isConnected: true,
    getBoundingClientRect: () => ({ left: 0, top, width, height, right: width, bottom: top + height })
  };
  const button = { dataset: {}, setAttribute() {}, addEventListener() {} };
  const host = { style: {}, attachShadow: () => ({ querySelector: () => button }) };
  const document = {
    createElement: () => host,
    documentElement: { appendChild(el) { el.parentNode = this; } },
    querySelectorAll: selector => selector === 'video' ? [video] : [],
    elementFromPoint: () => video,
    addEventListener: listen
  };
  require('./button-dom.cjs')(document);
  script.runInNewContext({
    chrome: { runtime: { id: 'test' } }, location: { hostname }, document,
    innerWidth: 1200, innerHeight: 900, addEventListener: listen, AbortController, clearTimeout
  });
  events.mousemove({ clientX: 50, clientY: 50, composedPath: () => [video] });
  return {
    scroll(y) { top = y; events.scroll(); return host.style.top; },
    visible: () => host.style.display === 'block',
    resize(w, h) { width = w; height = h; events.resize(); }
  };
}

test('X 信息流横竖屏共用长短边门槛，调整尺寸时也会重新判断', () => {
  const p = player('x.com', 287, 510);
  assert.ok(p.visible());
  p.resize(510, 287);
  assert.ok(p.visible());
  p.resize(225, 400);
  assert.ok(p.visible());
  p.resize(224, 510);
  assert.equal(p.visible(), false);
  for (const [w, h] of [[400, 225], [225, 400], [510, 287]]) {
    assert.ok(player('x.com', w, h).visible(), `${w}×${h}`);
  }
  for (const [w, h] of [[399, 225], [225, 399], [510, 224], [224, 510], [300, 300]]) {
    assert.equal(player('x.com', w, h).visible(), false, `${w}×${h}`);
  }
});

test('素材站保留原有的最小宽度和高度', () => {
  for (const domain of ['www.vjshi.com', 'pixabay.com']) {
    assert.ok(player(domain, 180, 100).visible());
    assert.equal(player(domain, 100, 180).visible(), false);
    assert.equal(player(domain, 180, 99).visible(), false);
  }
});

test('X 竖屏视频滚动后按钮留在可见区域，空间不足时隐藏', () => {
  const p = player('x.com', 287, 510);
  assert.equal(p.scroll(-120), '64px');
  assert.ok(p.visible());
  p.scroll(-420);
  assert.ok(!p.visible());
});
