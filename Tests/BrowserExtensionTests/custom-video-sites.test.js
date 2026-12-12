const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const script = fs.readFileSync("browser-extension/background.js", "utf8");
const section = script.slice(script.indexOf("async function isCustomVideoPage("), script.indexOf("async function appReady()"));
let sent, lookup;
const context = vm.createContext({
  URL, AbortSignal,
  fetch: async (url, options) => {
    assert.equal(url, "http://127.0.0.1:6800/extension/custom-video-site");
    lookup = JSON.parse(options.body);
    return { ok: true, json: async () => ({ custom: lookup.host === "watch.example.org" && !lookup.ext }) };
  },
  sendToApp: async (...args) => { sent = args; return true; },
  pickInTab: async () => ({ src: "https://static.example.net/preview.webm" })
});
vm.runInContext(section, context);
(async () => {
  const tab = { url: "https://watch.example.org/clip/123?private=1#part", id: 7 };
  assert.equal(await context.isCustomVideoPage(tab.url), true);
  assert.deepEqual(lookup, { host: "watch.example.org", ext: "" });
  assert.equal(await context.downloadVideoInTab(tab, false, true), true);
  assert.deepEqual(sent, [tab.url, tab.url, undefined, 7, "customPage"]);
  await context.downloadVideoInTab(tab, true, false);
  assert.equal(sent[0], "https://static.example.net/preview.webm");
  assert.equal(await context.isCustomVideoPage("https://watch.example.org/file.mp4?k=1"), false);
  assert.equal(await context.isCustomVideoPage("file:///example.html"), false);
  context.fetch = async () => { throw new Error("offline"); };
  assert.equal(await context.isCustomVideoPage(tab.url), false);
  console.log("自定义网站匹配、原网页优先、文件直链及离线回退通过");
})().catch(error => { console.error(error); process.exitCode = 1; });
