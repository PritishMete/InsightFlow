const fs=require("fs"), vm=require("vm"), assert=require("node:assert/strict");
const html=fs.readFileSync(__dirname+"/../web/powerbi.html","utf8");
const scripts=[...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(x=>x[1]);
const url='https://insightflow-3e8.pages.dev/powerbi.html';
function boot(href,origin,ancestorOrigins=["null","https://ms-pbi.pbi.microsoft.com"]) {
 let launches=0,messages=[],events={},indicator={remove(){}};
 const w={origin,parent:{postMessage:(m,origin,ports)=>{messages.push(m);ports?.[0].postMessage("local answer")}},addEventListener:(k,f)=>events[k]=f};
 const context={MessageChannel,setTimeout,clearTimeout,window:w,location:{href,ancestorOrigins},document:{getElementById:()=>indicator,baseURI:'https://insightflow-3e8.pages.dev/'},history:{pushState(){},replaceState(){}},_flutter:{loader:{load:()=>{launches++;return Promise.resolve()}}}};
 for(const k of ['localStorage','sessionStorage']) Object.defineProperty(w,k,{configurable:true,get(){throw {name:'SecurityError'}}});
 vm.createContext(context);for(const s of scripts)vm.runInContext(s,context);
 events["flutter-first-frame"]?.();
 return {launches,messages,w};
}
assert.equal(boot(url,"null",["null","https://example.org"]).launches,0);
assert.equal(boot(url,"null",[]).launches,0);
assert.equal(boot(url+"?unexpected=1","null").launches,0);
const result=boot(url,"null");
assert.equal(result.launches,1);
assert.equal(result.w.__insightFlowReport,true);
assert.equal(boot(url,"null",[]).w.__insightFlowReport,undefined);
const dart=fs.readFileSync(__dirname+"/../lib/core/auth/powerbi_mode_web.dart","utf8");
assert.ok(!dart.includes("web.window.top"));
assert.equal(boot(url.slice(0,-5),"null").launches,1);
assert.deepEqual(result.messages,['insightflow:powerbi:rendered:v1']);
result.w.sessionStorage.setItem("test","1");assert.equal(boot(url,"null").w.sessionStorage.length,0);
assert.equal(boot(url,"https://insightflow-3e8.pages.dev").launches,0);
assert.equal(boot("about:srcdoc","null").launches,0);
console.log("Simulated sandbox startup, route isolation, ephemeral storage, readiness checks passed");

(async()=>{
  assert.equal(await result.w.__askPowerBi("highest revenue"), "local answer");
  assert.equal(result.messages.at(-1),"insightflow:query:v1:highest revenue");
  assert.equal(boot(url,"null",[]).w.__askPowerBi,undefined);
})().catch(error=>{console.error(error);process.exitCode=1});
