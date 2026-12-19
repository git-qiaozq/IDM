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
    assert.deepEqual(sent, mode === 'missing' ? [] : ['downloadLinkClick','downloadUserAction','downloadUserAction']);
  }
  await new Promise(resolve => setImmediate(resolve));
});
