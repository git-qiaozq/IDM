const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = require('node:fs').readFileSync('browser-extension/download-click.js', 'utf8');

test('扩展重载前后，可信点击及键盘事件均不向页面抛错', async () => {
  for (const mode of ['active', 'missing', 'throw', 'reject']) {
    const events = {}, sent = [];
    class HTMLAnchorElement {
      href = 'https://example.org/file.zip';
      hasAttribute(k) { return k === 'href'; }
    }
    const runtime = { id: mode === 'missing' ? undefined : 'fixture', sendMessage(msg) {
      sent.push(msg.type);
      if (mode === 'throw') throw Error('Extension context invalidated.');
      return mode === 'reject' ? Promise.reject(Error('disconnected')) : Promise.resolve();
    }};
    let now = 1000;
    vm.runInNewContext(source, { chrome: {runtime}, location: new URL("https://example.org/"), HTMLAnchorElement, Date: {now: () => now},
      document: {addEventListener(name, fn) { events[name] = fn; }} });
    events.click({isTrusted:true, type:'click', button:0, composedPath: () => [new HTMLAnchorElement()]});
    now += 500;
    events.keydown({isTrusted:true, key:'Enter'});
    assert.deepEqual(sent, mode === 'missing' ? [] : mode === 'throw' ? ['downloadLinkClick'] : ['downloadLinkClick','downloadUserAction','downloadUserAction']);
  }
  await new Promise(resolve => setImmediate(resolve));
});

test('旧脚本失效后撤除所有捕获监听器，避免继续干预网页', async () => {
  const events = new Map();
  const document = {
    addEventListener(name,fn){events.set(name,fn);},
    removeEventListener(name,fn,capture){assert.ok(capture);assert.equal(events.get(name),fn);events.delete(name);}
  };
  const chrome={runtime:{id:'fixture',sendMessage:async()=>{throw Error('Extension context invalidated.');}}};
  vm.runInNewContext(source,{chrome,document});
  events.get('keydown')({isTrusted:true,key:'Enter'});
  await new Promise(r=>setImmediate(r));
  assert.equal(events.size,0);
});

test('读取接管配置失败时保留浏览器下载',async()=>{
  const script = require('node:fs').readFileSync('browser-extension/background.js','utf8');
  const env={chrome:{storage:{local:{get:async()=>{throw Error('unavailable');}}}}};
  vm.runInNewContext(script.slice(script.indexOf('async function enabled()'),script.indexOf('async function setDetectionIcon(')),env);
  assert.equal(await env.enabled(),false);
});
