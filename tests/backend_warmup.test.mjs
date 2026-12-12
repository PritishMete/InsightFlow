import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const script = readFileSync(new URL('../apps/flutter_app/web/backend_warmup.js', import.meta.url), 'utf8');
test('production only, foreground only, throttled across tabs and restores', async () => {
  const events = {};
  const calls = [];
  let now = 1000000;
  const target = {addEventListener(name, fn) {events[name] = fn;}};
  const store = new Map();
  const ctx = {
    document: {...target, visibilityState:'visible'}, window:target,
    navigator:{onLine:true}, Date:{now:()=>now}, location:{origin:'http://localhost'},
    localStorage:{getItem:k=>store.get(k), setItem:(k,v)=>store.set(k,v)},
    fetch:async (...args)=>{calls.push(args); throw Error('offline');},
  };
  vm.runInNewContext(script,ctx);
  assert.equal(calls.length,0);
  ctx.location.origin='https://insightflow-3e8.pages.dev';
  vm.runInNewContext(script,ctx);
  vm.runInNewContext(script,ctx);
  await events.pageshow();
  assert.equal(calls.length,1);
  assert.equal(calls[0][0],'https://insightflow-api.jaiphotoshoot.workers.dev/health');
  assert.equal(calls[0][1].credentials,'omit');
  assert.equal(calls[0][1].referrerPolicy,'no-referrer');
  ctx.document.visibilityState='hidden';
  now+=310000;
  await events.visibilitychange();
  assert.equal(calls.length,1);
  ctx.document.visibilityState='visible';
  ctx.navigator.onLine=false;
  await events.visibilitychange();
  assert.equal(calls.length,1);
  ctx.navigator.onLine=true;
  await events.online();
  await events.visibilitychange();
  assert.equal(calls.length,2);
  now+=310000;
  await events.visibilitychange();
  assert.equal(calls.length,3);
});
