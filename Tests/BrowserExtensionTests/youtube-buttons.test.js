const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const script = name => fs.readFileSync('browser-extension/' + name + '.js', 'utf8');
const watch = 'https://www.youtube.com/watch?v=example';
const event = () => ({ addListener(fn) { this.fire = fn; } });

function setup() {
  const tab = { id: 7, url: watch, active: false };
  const other = { id: 8, url: 'chrome://extensions/', active: true };
  const events = {}, attempts = [], messages = [];
  let localRequests = 0;
  const elements = [];
  const video = {
    isConnected: true, contains: () => false,
    getBoundingClientRect: () => ({ top: 68, bottom: 658, left: 16, right: 1064, width: 1048, height: 590 }),
  };
  const document = {
    hidden: true, hovered: null,
    documentElement: { appendChild(el) { el.parentNode = this; el.isConnected = true; } },
    querySelectorAll: selector => selector === 'video' ? [video] : [],
    querySelector: selector => selector.includes('masthead')
      ? { getBoundingClientRect: () => ({ top: 0, left: 0, right: 1512, bottom: 56 }) }
      : document.hovered,
    elementFromPoint: () => video,
    addEventListener(type, fn) { (events[type] ??= []).push(fn); },
    createElement() {
      const button = {
        dataset: {}, setAttribute() {},
        addEventListener(type, fn) { if (type === 'click') this.click = fn; }
      };
      const el = {
        style: {}, button, attachShadow: () => ({ querySelector: () => button }),
        matches: () => false, remove() { this.isConnected = false; }
      };
      elements.push(el);
      return el;
    }
  };
  const chrome = {
    runtime: {
      id: 'test', onStartup: event(), onInstalled: event(),
      async sendMessage(m) { messages.push(m); return { ok: true }; }
    },
    tabs: {
      onUpdated: event(), onActivated: event(), get: async () => tab,
      query: async query => query.url ? [
        tab, { id: 9, active: false, url: 'https://notyoutube.com/' },
        { id: 10, active: false, url: watch, discarded: true }
      ] : [tab.active ? tab : other]
    },
    windows: { onFocusChanged: event(), WINDOW_ID_NONE: -1 },
    scripting: {
      async executeScript({ target, func, args }) {
        attempts.push({ tabId: target.tabId, args: Array.from(args) });
        // 与实际注入相同，页面脚本不能引用后台的闭包。
        return vm.runInContext('(' + func.toString() + ')(...' + JSON.stringify(args) + ')', page);
      }
    }
  };
  require('./button-dom.cjs')(document);
  const page = vm.createContext({
    chrome, URL, document, location: new URL(watch), innerWidth: 1512, innerHeight: 763,
    clearTimeout() {}, setTimeout() {}, addEventListener() {}, AbortController,
    Date: { now: () => 1000 }
  });
  const worker = vm.createContext({ chrome, URL, AbortSignal, fetch: async () => { localRequests++; throw Error('offline'); } });
  vm.runInContext(script('video-button'), worker);
  const buttons = vm.runInContext(script('custom-buttons') + '\ncustomButtons', worker);
  return {
    tab, chrome, page, elements, video, document, attempts, messages, buttons,
    requests: () => localRequests,
    emit(name, ev) { for (const fn of events[name] ?? []) fn(ev); },
    listenerCount(name) { return (events[name] ?? []).length; }
  };
}

test('扩展重载与启动时恢复后台 YouTube，跳过丢弃的页面和相似域名', async () => {
  const h = setup();
  await h.chrome.runtime.onInstalled.fire({ reason: 'update' });
  assert.deepEqual(h.attempts, [{ tabId: 7, args: ['www.youtube.com', false] }]);
  assert.equal(h.elements.length, 1);
  assert.equal(h.elements[0].style.display, 'none');
  h.tab.active = true;
  h.document.hidden = false;
  h.document.hovered = h.video;
  h.emit('visibilitychange');
  assert.equal(h.elements[0].style.display, 'block');
  await h.chrome.runtime.onStartup.fire();
  assert.equal(h.attempts.length, 2);
  assert.equal(h.elements.length, 1);
  assert.equal(h.listenerCount('mousemove'), 1);
  assert.equal(h.requests(), 0);
});

test('更新后直接补载已打开的 X 信息流，无需刷新标签页或读取本地名单', async () => {
  const h = setup();
  h.tab.url = 'https://x.com/home';
  h.page.location = new URL(h.tab.url);
  h.chrome.tabs.query = async query => query.url?.includes('*://*.x.com/*') ? [h.tab] : [];
  await h.chrome.runtime.onInstalled.fire({ reason: 'update' });
  assert.deepEqual(h.attempts, [{ tabId: 7, args: ['x.com', false] }]);
  assert.equal(h.listenerCount('mousemove'), 1);
  assert.equal(h.requests(), 0);
});

test('切换视频后恢复图标，播放器换源和重复注入不需要再移动鼠标', async () => {
  const h = setup();
  h.tab.active = true;
  h.document.hidden = false;
  h.document.hovered = h.video;
  h.chrome.tabs.onUpdated.fire(7, { url: watch }, h.tab);
  await new Promise(resolve => setImmediate(resolve));
  const host = h.elements[0];
  assert.equal(host.style.top, '80px');
  assert.equal(host.style.left, '1052px');
  h.document.hovered = null;
  h.video.isConnected = false;
  h.emit('yt-navigate-finish');
  assert.equal(host.style.display, 'none');
  const next = {
    isConnected: true, contains: () => false,
    getBoundingClientRect: () => ({top: -50, left: 0, right: 960, bottom: 490, width: 960, height: 540})
  };
  h.document.hovered = next;
  h.document.elementFromPoint = () => next;
  h.emit('loadedmetadata');
  assert.equal(host.style.display, 'block');
  assert.equal(host.style.top, '68px');
  assert.equal(host.style.left, '948px');
  h.chrome.tabs.onActivated.fire({tabId: 7});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.elements.length, 1);
  assert.equal(h.listenerCount('yt-navigate-finish'), 1);
  assert.equal(h.messages.length, 0);
  await host.button.click({preventDefault() {}, stopPropagation() {}});
  assert.equal(h.messages.length, 1);
  assert.equal(h.messages[0].type, 'downloadPage');
  assert.equal(h.messages[0].customPage, false);
});

test('补载执行前若标签页已跳出 YouTube，不在新站点创建按钮', async () => {
  const h = setup();
  h.tab.active = true;
  h.page.location = new URL('https://example.org/');
  await h.buttons.refresh(h.tab);
  assert.equal(h.attempts.length, 1);
  assert.equal(h.elements.length, 0);
  assert.equal(h.requests(), 0);
});

test('快速移入 YouTube 播放器时可显示，过小的播放器仍隐藏', async () => {
  const h = setup();
  h.document.hidden = false;
  vm.runInContext(script('video-button') + '\ninstallIDMVideoButton()', h.page);
  const host = h.elements[0];
  const move = (x, y, player) => h.emit('mousemove', {
    clientX: x, clientY: y, composedPath: () => [], target: { closest: () => player }
  });
  move(10, 5, null);
  move(415, 200, true);
  assert.equal(host.style.display, 'block');
  h.document.hovered = h.video;
  h.video.getBoundingClientRect = () => ({left: 0, top: 0, right: 240, bottom: 135, width: 240, height: 135});
  h.emit('yt-navigate-finish');
  assert.equal(host.style.display, 'none');
});

test('YouTube 首页只交接预览卡片的唯一视频，换源和不明确的卡片不提交', async () => {
  const id = 'abc12345_-Z';
  for (const kind of ['watch', 'shorts', 'live', 'changed', 'conflict', 'foreign', 'empty']) {
    const h = setup();
    h.page.location = new URL('https://www.youtube.com/');
    h.document.hidden = false;
    h.document.hovered = h.video;
    h.video.getBoundingClientRect = () => ({left: 20, top: 90, width: 320, height: 180, right:340, bottom:270});
    const link = kind === 'shorts' || kind === 'live' ? '/' + kind + '/' + id : '/watch?list=x&v=' + id;
    const links = [{href:link}, {href:'/watch?v='+id+'&t=10'}];
    if (kind === 'conflict') links.push({href:'/watch?v=abcdefghijk'});
    if (kind === 'foreign') links.splice(0,2,{href:'https://notyoutube.com/watch?v='+id});
    h.video.closest = () => kind === 'empty' ? null : {querySelectorAll: () => links};
    vm.runInContext(script('video-button') + '\ninstallIDMVideoButton()', h.page);
    const host = h.elements[0];
    if (['conflict','foreign','empty'].includes(kind)) {
      assert.equal(host.style.display, 'none');
      continue;
    }
    assert.equal(host.style.display, 'block');
    if (kind === 'changed') links.splice(0,2,{href:'/watch?v=abcdefghijk'});
    await host.button.click({preventDefault() {}, stopPropagation() {}});
    assert.deepEqual(h.messages.map(m => m.youtubeVideoID), kind === 'changed' ? [] : [id]);
  }
});

test('后台只允许 YouTube 当前顶层页面交接预览，拒绝跨站、旧标签页和伪造编号', async () => {
  const src = script('background');
  const part = src.slice(src.indexOf('  if (msg.type === "downloadPage")'),src.indexOf('  if (msg.type === "startCapture")'));
  const url = 'https://www.youtube.com/';
  const sender = {tab:{id:7,url},url,frameId:0};
  const sent = [];
  let current = url;
  const handle = vm.runInNewContext('((msg,_sender,reply)=>{'+part+'})', {
    chrome:{tabs:{get:async()=>({url:current})}},
    sendToApp:async (...args)=>{sent.push(args);return true;}
  });
  const send = (from, id='abc12345_-Z') => new Promise(reply=>handle({type:'downloadPage',youtubeVideoID:id},from,reply));
  assert.ok((await send(sender)).ok);
  assert.ok(!(await send(sender,'abc12345_-Z&x=1')).ok);
  assert.ok(!(await send({...sender,frameId:2})).ok);
  const other='https://www.youtube.com.example.org/';
  assert.ok(!(await send({tab:{id:7,url:other},url:other,frameId:0})).ok);
  current = other;
  assert.ok(!(await send(sender)).ok);
  const exact = url+'watch?v=abc12345_-Z';
  assert.deepEqual(sent,[[exact,exact,undefined,7]]);
});

test('内嵌播放器未开始播放时，悬浮按钮也能交接当前框架的作品', async () => {
  for (const url of ['https://player.vimeo.com/video/123','https://www.youtube-nocookie.com/embed/abcdefghijk',
                      'https://www.youtube.com/embed/abcdefghijk']) {
    const h = setup();
    h.page.location = new URL(url);
    h.document.hidden = false;
    h.document.querySelectorAll = s => s.includes('#player') ? [h.video] : [];
    vm.runInContext(script('video-button') + '\ninstallIDMVideoButton()', h.page);
    h.emit('mousemove',{clientX:200,clientY:130,composedPath:()=>[]});
    const host = h.elements[0];
    assert.equal(host.style.display,'block');
    const click=isTrusted=>host.button.click({isTrusted,preventDefault(){},stopPropagation(){}});
    await click(false);
    assert.equal(h.messages.length,0);
    await click(true);
    assert.equal(h.messages[0].type,'downloadEmbed');
    assert.equal(h.messages[0].playerPath,new URL(url).pathname);
  }
});

test('后台恢复和浏览器版本更新不重复注入，失效的旧按钮可安全卸载', async () => {
  const h = setup();
  assert.equal(h.attempts.length,0);
  await h.chrome.runtime.onInstalled.fire({reason:'chrome_update'});
  assert.equal(h.attempts.length,0);
  await h.chrome.runtime.onInstalled.fire({reason:'update'});
  assert.equal(h.attempts.length,1);
  h.document.hidden=false;
  h.emit('mousemove',{clientX:200,clientY:130,composedPath:()=>[]});
  const host=h.elements[0];
  assert.equal(host.isConnected,true);
  Object.defineProperty(h.chrome.runtime,'id',{get(){throw Error('Extension context invalidated');}});
  h.emit('mousemove',{clientX:200,clientY:130,composedPath:()=>[]});
  assert.equal(host.isConnected,false);
  assert.equal(vm.runInContext(script('video-button')+';installIDMVideoButton()',h.page),false);
});
