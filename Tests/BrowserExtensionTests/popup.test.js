const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync('browser-extension/popup.js', 'utf8');
async function run(url, reply, paused = false) {
  const element = () => ({
    textContent: '', style: {}, children: [],
    appendChild(child) { this.children.push(child); },
    replaceChildren() { this.children = []; }
  });
  const elements = Object.fromEntries(['title', 'dl', 'hint', 'takeover', 'scan', 'capture', 'capture-note', 'results', 'batch-actions', 'wechat', 'wechat-toggle', 'wechat-link', 'wechat-download', 'feishu-heading', 'feishu-rescan', 'feishu-selected', 'media-batch-actions', 'media-select-all', 'media-download-selected'].map(id => [id, element()]));
  elements['video-detection'] = element();
  elements['detection-note'] = element();
  let request;
  const chrome = { tabs: { query: async () => [{ id: 5, url, title: '页面标题' }] }, runtime: { sendMessage: async msg => {
    if (msg.type === 'videoDetectionStatus') return { paused: await paused };
    request = msg; return typeof reply === 'function' ? reply(msg) : reply;
  } }, storage: { local: { get: async () => ({}) } } };
  const page = { querySelector: key => elements[key.slice(1)] };
  const classes = new Set();
  const document = { getElementById: id => id === 'page' ? page : elements[id], createElement: element, body: { hidden: true, classList: {
    add(name) { classes.add(name); }, remove(name) { classes.delete(name); },
    toggle(name, on) { if (on) classes.add(name); else classes.delete(name); }
  } } };
  vm.runInNewContext(source, { chrome, document, URL, AbortController, setTimeout() {}, window: {} });
  await new Promise(resolve => setImmediate(resolve));
  return { elements, classes, body: document.body, click: async (id = 'dl') => { await elements[id].onclick(); return request; } };
}
(async () => {
  const html = fs.readFileSync('browser-extension/popup.html', 'utf8');
  assert.match(html, /<body\b[^>]*\bhidden\b[^>]*>/, '读取会话状态前不绘制弹窗');
  const input = html.match(/<input [^>]*id="video-detection"[^>]*>/)[0];
  assert.doesNotMatch(input, /\bchecked\b/, '状态未返回时不闪现已开启的开关');
  assert.match(html, /\.detection-active \.brand::after\s*\{[^}]*#34C759/i);
  assert.doesNotMatch(html, /detection-paused|重启浏览器后自动开启/);
  for (const paused of [false, true]) {
    let resolveState;
    const pending = new Promise(resolve => { resolveState = resolve; });
    const panel = await run('https://www.youtube.com/watch?v=example', {}, pending);
    assert.equal(panel.body.hidden, true, '延迟回复时不显示临时关闭状态');
    resolveState(paused);
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(panel.body.hidden, false);
    assert.equal(panel.elements['video-detection'].checked, !paused);
    assert.equal(panel.classes.has('detection-active'), !paused);
  }
  const traffic = [];
  const off = await run('https://video.example.org/watch/42', msg => {
    traffic.push(msg.type);
    if (msg.type === 'setVideoDetection') return {
      ok: true, paused: msg.paused,
      scan: msg.paused ? null : { items: [{ kind: '视频', url: 'https://cdn.example.org/fresh.mp4', ext: 'mp4' }] }
    };
    return {};
  }, true);
  const toggle = off.elements['video-detection'];
  assert.equal(toggle.checked, false);
  assert.equal(off.classes.has('detection-active'), false);
  assert.match(off.elements['detection-note'].textContent, /已关闭/);
  assert.equal(off.elements.capture.style.display, 'none');
  assert.deepEqual(traffic, [], '暂停时不自动扫描，不查询自定义网站');
  toggle.checked = true;
  await toggle.onchange();
  assert.equal(off.classes.has('detection-active'), true);
  assert.equal(off.elements['detection-note'].textContent, '');
  assert.equal(off.elements.results.children.length, 1, '恢复即显示本次扫描到的资源');
  assert.equal(traffic.includes('scanMedia'), false, '不重复扫描');
  toggle.checked = false;
  await toggle.onchange();
  assert.equal(off.classes.has('detection-active'), false);
  assert.equal(off.elements.results.children.length, 0);
  assert.equal(off.elements.takeover.checked, true);
  let p = await run('https://movie.douban.com/trailer/326598/#content', { ok: true });
  assert.equal((await p.click()).requireVideo, false);
  assert.match(p.elements.dl.textContent, /已交给/);
  p = await run('https://example.com/article', { ok: false, noVideo: true });
  assert.equal((await p.click()).requireVideo, true);
  assert.match(p.elements.hint.textContent, /没有找到/);
  assert.equal(p.elements.dl.disabled, false);
  p = await run('edge://settings', {});
  assert.equal(p.elements.dl.style.display, 'none');
  p = await run('https://yuanbao.tencent.com/', { ok: true });
  assert.equal(p.elements['wechat-toggle'].hidden, false);
  p.elements.wechat.hidden = true;
  p.elements['wechat-toggle'].onclick();
  assert.equal(p.elements.wechat.hidden, false);
  p.elements['wechat-toggle'].onclick();
  assert.equal(p.elements.wechat.hidden, true);
  p.elements['wechat-toggle'].onclick();
  p.elements['wechat-link'].value = 'https://weixin.qq.com/sph/AnYC9T2a4d';
  await p.elements['wechat-download'].onclick();
  assert.match(p.elements.hint.textContent, /已交给/);
  p.elements['wechat-link'].value = 'https://example.com/sph/test';
  await p.elements['wechat-download'].onclick();
  assert.match(p.elements.hint.textContent, /完整的/);
  const first = { url: 'https://example.com/first.mp4', title: '第一段', kind: '视频', ext: 'mp4' };
  const second = { url: 'https://example.com/second.mp4', title: '第二段', kind: '视频', ext: 'mp4' };
  const items = [first, second];
  const labels = popup => popup.elements.results.children.map(card => {
    const info = card.children[0].children.find(child => child.className === 'media-info');
    return info.children.map(child => child.textContent);
  });
  p = await run('https://example.com/article', ({ type }) => type === 'scanMedia' ? { items } : { ok: true });
  assert.deepEqual(labels(p).map(([name]) => name), ['第一段', '第二段']);
  assert.doesNotMatch(labels(p)[0][1], /最新/);
  assert.equal((await p.click()).item, first);
  p = await run('https://example.com/article', ({ type }) => type === 'captureStatus' ? { active: true, items } : type === 'scanMedia' ? { items } : { ok: true });
  assert.equal(p.elements.capture.textContent, '已捕获 2 条 · 停止');
  assert.deepEqual(labels(p).map(([name]) => name), ['第二段', '第一段']);
  assert.match(labels(p)[0][1], /最新/);
  assert.equal((await p.click()).item, second);
  await p.elements.scan.onclick();
  assert.deepEqual(labels(p).map(([name]) => name), ['第一段', '第二段']);
  assert.equal((await p.click()).item, first);
  let automaticScan = false;
  p = await run('https://watch.example.org/clip/123', ({ type }) => {
    if (type === 'customVideoSite') return { custom: true };
    if (type === 'scanMedia') { automaticScan = true; return { items }; }
    if (type === 'captureStatus') return { active: true, items };
    return { ok: true };
  });
  assert.equal(automaticScan, false);
  assert.equal(p.elements.results.children.length, 0);
  assert.equal(p.elements.dl.textContent, '下载这个视频');
  assert.match(p.elements.hint.textContent, /自定义网站/);
  await p.elements.scan.onclick();
  assert.equal(p.elements.results.children.length, 2);
  const customPage = await p.click();
  assert.equal(customPage.type, 'downloadPage');
  assert.equal(customPage.customPage, true);
  assert.equal(customPage.requireVideo, false);
  const feishu = 'https://example.feishu.cn/wiki/TestDoc';
  const files = Array.from({ length: 24 }, (_, i) => ({ id: String(i), name: `视频 ${i + 1}.mp4`, size: 1024 }));
  p = await run(feishu, ({ type }) => type === 'scanFeishuMedia'
    ? { ok: true, title: '飞书文档标题', items: files }
    : { ok: true });
  assert.equal(p.elements.title.textContent, '飞书文档标题');
  assert.equal(p.elements.dl.hidden, true);
  assert.equal(p.elements.results.children.length, 24);
  assert.equal(p.elements['feishu-selected'].textContent, '已选 24 / 24');
  assert.equal(p.elements['media-download-selected'].textContent, '下载到文件夹');
  const selectAll = p.elements['media-select-all'];
  selectAll.checked = false;
  selectAll.onchange();
  assert.equal(p.elements['media-download-selected'].disabled, true);
  assert.equal(p.elements['feishu-selected'].textContent, '已选 0 / 24');
  const checked = p.elements.results.children[23].children[0];
  checked.checked = true;
  checked.onchange();
  assert.equal(selectAll.indeterminate, true);
  await p.elements['feishu-rescan'].onclick();
  const lastRow = p.elements.results.children[23];
  assert.equal(lastRow.children[1].textContent, '视频 24.mp4');
  assert.equal(lastRow.children[2].textContent, '1 KB');
  assert.equal(p.elements['feishu-selected'].textContent, '已选 1 / 24');
  assert.equal(p.elements['media-download-selected'].textContent, '下载原文件');
  const download = await p.click('media-download-selected');
  assert.equal(download.type, 'downloadFeishuMedia');
  assert.equal(download.tabId, 5);
  assert.deepEqual(Array.from(download.ids), ['23']);
  assert.equal(p.elements['media-download-selected'].disabled, true);

  p = await run('https://pan.baidu.com/s/11sYM1cri4rjEHfW9SwKVKg?pwd=hpyr#list/path=%2F&vmode=list');
  assert.equal(p.elements.dl.textContent, '用 IDM 下载这个百度网盘分享');
  const baiduMsg = await p.click('dl');
  assert.equal(baiduMsg.type, 'downloadCloudShare');
  assert.equal(baiduMsg.url, 'https://pan.baidu.com/s/11sYM1cri4rjEHfW9SwKVKg?pwd=hpyr');

  p = await run('https://pan.xunlei.com/s/VOx5JWDWdgTCPIXSqUEPOlmkA1?pwd=wt54');
  assert.equal(p.elements.dl.style.display, 'none');
  assert.match(p.elements.hint.textContent + (p.elements['cloud-notice-title']?.textContent || ''), /暂不支持 IDM 直接下载/);

  p = await run('https://www.rrdynb.com/movie/2026/0510/59090.html', ({ type }) => {
    if (type === 'scanMedia') return { items: [] };
    if (type === 'scanLinks') {
      return {
        items: [
          { url: 'https://pan.baidu.com/s/11sYM1cri4rjEHfW9SwKVKg?pwd=hpyr', title: '百度网盘', kind: '百度网盘', cloud: 'baidu', passcode: 'hpyr' },
          { url: 'https://pan.quark.cn/s/ab12cd34ef56?pwd=9x8y', title: '夸克网盘', kind: '夸克网盘', cloud: 'quark', passcode: '9x8y' },
        ],
      };
    }
    return { ok: true };
  });
  assert.equal(p.elements.dl.style.display, 'none');
  assert.equal(p.elements.results.children.length, 2);
  assert.match(p.elements.hint.textContent, /发现 2 个下载资源/);

  console.log('扩展弹窗测试通过：豆瓣、普通网页无视频、浏览器内部页面、百度/迅雷网盘分享页、资源页自动识别');
})().catch(error => { console.error(error); process.exitCode = 1; });
