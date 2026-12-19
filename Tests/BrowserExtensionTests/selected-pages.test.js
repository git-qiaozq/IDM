const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = require('node:fs').readFileSync('browser-extension/background.js', 'utf8');

test('作品、预告片和整帖保留原页面，避免误用页面上的预览流', async () => {
  const env = { URL, sendToApp: async url => url, pickInTab: async () => ({src:'https://example.org/preview.mp4',title:'test'}) };
  vm.runInNewContext(source.slice(source.indexOf('async function downloadVideoInTab('),source.indexOf('function videoPageURL(')),env);
  for (const url of ['https://vimeo.com/123456', 'https://movie.douban.com/trailer/123/#content',
                     'https://www.instagram.com/p/abc_123/', 'https://x.com/example/status/123']) {
    assert.equal(await env.downloadVideoInTab({url,id:1}),url);
  }
  assert.equal(await env.downloadVideoInTab({url:'https://notvimeo.com/123',id:1}),'https://example.org/preview.mp4');
});
