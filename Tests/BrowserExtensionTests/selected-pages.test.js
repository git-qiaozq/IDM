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

test('新片场优先当前播放器清晰度，缺少直链时选同一作品可用的最高画质', () => {
  const high='https://cdn.example.org/high.mp4', low='https://cdn.example.org/low.mp4';
  const detail={id:123, title:'示例', video:{content:{progressive:[
    {url:low,height:480}, {url:high,quality:'1080p'}, {url:'blob:bad',height:2160}]}}};
  const video={currentSrc:low,querySelectorAll:()=>[],getBoundingClientRect:()=>({top:0,left:0,right:500,bottom:300})};
  const env={URL,location:new URL('https://www.xinpianchang.com/a123'),innerWidth:700,innerHeight:600,
    window:{__NEXT_DATA__:{props:{pageProps:{detail}}}},document:{title:'test',querySelectorAll:s=>s==='video'?[video]:[]}};
  vm.runInNewContext(source.slice(source.indexOf('function pickPlayingVideo('),source.indexOf('async function pickInTab(')),env);
  assert.equal(env.pickPlayingVideo().src,low);
  video.currentSrc='blob:preview';
  assert.equal(env.pickPlayingVideo().src,high);
  assert.equal(env.pickPlayingVideo().title,'示例');
  detail.id=456;
  assert.equal(env.pickPlayingVideo(),null);
});

test('嵌入视频优先于字幕，嵌套网页去重且不接受相似域名和参数污染', async () => {
  const urls = ['https://player.vimeo.com/video/123?autoplay=1','https://player.vimeo.com/video/123',
    'https://www.youtube-nocookie.com/embed/abcdefghijk?rel=0','https://www.youtube.com/embed/abcdefghijk',
    'https://www.youtube.com.example.org/embed/abcdefghijk','https://player.vimeo.com/video/123bad'];
  const frames = urls.map((url,i)=>({tagName:'IFRAME',getAttribute:k=>k===(i%2?'src':'data-src')?url:null}));
  const env={URL,location:new URL('https://example.org/'),document:{title:'demo',querySelectorAll:s=>s.includes('iframe')?frames:[]},
    performance:{getEntriesByType:()=>[]}};
  vm.runInNewContext(source.slice(source.indexOf('function collectPageMedia()'),source.indexOf('// 只在用户点击时读取')),env);
  const results=env.collectPageMedia();
  env.chrome={scripting:{executeScript: async()=>[{result:[{url:'https://example.org/s.vtt',ext:'vtt'}]},{result:results},{result:results}]}};
  const items=await env.scanPageMedia(1);
  assert.deepEqual(Array.from(items,i=>i.url),['https://vimeo.com/123','https://www.youtube.com/watch?v=abcdefghijk','https://example.org/s.vtt']);
  assert.ok(items[0].stream && items[1].stream);
});
