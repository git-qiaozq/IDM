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

test('内嵌播放器交接只接受来源框架的编号，开关关闭、页面变化或假域名时停止',async()=>{
  const tab={id:123,url:'https://example.org/course'};
  let current=tab;
  const sent=[];
  const env={URL,videoDetection:{paused:false},chrome:{tabs:{get:async()=>current}},
    sendToApp:async(...args)=>{sent.push(args);return true;}};
  vm.runInNewContext(source.slice(source.indexOf('async function downloadEmbed('),source.indexOf('// 弹出面板发来的请求')),env);
  const play=(url,path=new URL(url).pathname)=>env.downloadEmbed({url,tab,frameId:4},path);
  assert.ok(await play('https://player.vimeo.com/video/123?autoplay=1'));
  assert.ok(await play('https://www.youtube-nocookie.com/embed/abcdefghijk'));
  for(const url of ['https://player.vimeo.com.example.org/video/123','https://www.youtube.com/watch?v=abcdefghijk',
                     'https://player.vimeo.com/video/123more','https://evil.example.org/embed/abcdefghijk']) {
    assert.ok(!await play(url));
  }
  const player='https://player.vimeo.com/video/456';
  assert.ok(!await play(player,'/video/123'));
  env.videoDetection.paused=true;
  assert.ok(!await play(player));
  env.videoDetection.paused=false;
  current={...tab,url:'https://example.org/next'};
  assert.ok(!await play(player));
  assert.deepEqual(sent.map(a=>a[0]),['https://vimeo.com/123','https://www.youtube.com/watch?v=abcdefghijk']);
  assert.ok(sent.every(([url,ref])=>url===ref));
});

test('仅在指定播放器子框架加载角标，普通站点和豆瓣预告片只注入顶层', () => {
  const manifest = JSON.parse(require('node:fs').readFileSync('browser-extension/manifest.json'));
  const scripts = manifest.content_scripts.filter(s => s.js.includes('video-button.js'));
  const top = scripts.find(s => !s.all_frames);
  assert.ok(top.matches.includes('*://movie.douban.com/trailer/*'));
  const embeds = scripts.filter(s=>s.all_frames);
  assert.equal(embeds.length,1);
  assert.deepEqual(embeds[0].matches,['https://player.vimeo.com/video/*','https://*.youtube.com/embed/*','https://*.youtube-nocookie.com/embed/*']);
  assert.deepEqual(embeds[0].js,['video-button.js','video-init.js']);
});
