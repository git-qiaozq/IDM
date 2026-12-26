const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const crypto = require('node:crypto').webcrypto;
const bgCode = fs.readFileSync('browser-extension/background.js', 'utf8');
const btnCode = fs.readFileSync('browser-extension/video-button.js', 'utf8');

function worker(post, modern = true) {
  const ctx = vm.createContext({
    APP: 'add', PING: 'ping', crypto, AbortSignal,
    headersFor: async () => ({}), loginCookies: async () => undefined,
    launchApp: async () => false, setTimeout: f => f(),
    fetch: async (url, { body, signal }) => {
      assert.ok(signal);
      if (url === 'ping') return { ok:true, json: async () => modern ?
        { manualRetryVersion:1, browserHandoffEpoch:'session' } : {} };
      return post(JSON.parse(body));
    }
  });
  vm.runInContext(bgCode.slice(bgCode.indexOf('async function sendToApp('), bgCode.indexOf('const SMALL =')), ctx);
  return (url='https://example.org/clip.mp4') => ctx.sendToApp(url,url,undefined,7);
}

test('请求回执丢失时原样重试一次，下一次点击另用新编号', async () => {
  const calls = [];
  const send = worker(async body => {
    calls.push(body);
    if (calls.length === 1) throw new TypeError('Failed to fetch');
    return {ok:true};
  });
  assert.equal(await send(),true);
  assert.deepEqual(calls[0], calls[1]);
  assert.equal(calls[0].browserHandoffEpoch,'session');
  assert.equal(await send(),true);
  assert.notEqual(calls[2].manualClickId,calls[0].manualClickId);
});

test('超时、拒绝、离线按请求独立返回，旧版和拒绝不重发', async () => {
  const count={};
  const send=worker(async ({url})=>{
    count[url]=(count[url]||0)+1;
    if(url==='reject') return {ok:false};
    if(url==='slow') throw new DOMException('Timed out','TimeoutError');
    throw new TypeError('Offline');
  });
  await Promise.all([['reject','rejected'],['slow','timeout'],['offline','offline']].map(
    ([url,reason])=>assert.rejects(send(url),{reason})));
  assert.deepEqual(count,{reject:1,slow:2,offline:2});
  let oldCalls=0;
  await assert.rejects(worker(async body=>{
    oldCalls++;
    assert.equal(body.manualClickId,undefined);
    throw new TypeError('Offline');
  },false)(),{reason:'offline'});
  assert.equal(oldCalls,1);
});

test('后台尚未接收时重试，切换页面、回执不明或上下文失效时停止',async()=>{
  const snippet=btnCode.slice(btnCode.indexOf('  async function sendWithRetry('),btnCode.indexOf('  button.addEventListener("click"'));
  for(const mode of ['wake','moved','closed','invalid']){
    let calls=0;
    const ctx=vm.createContext({isAlive:()=>true,video:{isConnected:true},location:{href:'page'},signal:{aborted:false},
      isYouTube:false,setTimeout(f){if(mode==='moved')ctx.location.href='other';f();},
      chrome:{runtime:{id:'mock',async sendMessage(){
        calls++;
        if(calls===1)throw Error(mode==='closed'?'The message port closed':mode==='invalid'?'Extension context invalidated':'Could not establish connection. Receiving end does not exist.');
        return {ok:true};
      }}}});
    vm.runInContext(snippet,ctx);
    const result=await ctx.sendWithRetry({type:'downloadPage'}).catch(()=>null);
    assert.equal(result?.ok===true,mode==='wake');
    assert.equal(calls,mode==='wake'?2:1);
  }
});
