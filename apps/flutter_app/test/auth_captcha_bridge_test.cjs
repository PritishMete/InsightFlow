const assert = require("node:assert/strict");
const { test } = require("node:test");
const vm = require("node:vm");
const fs = require("node:fs");
const path = require("node:path");
const source = fs.readFileSync(path.join(__dirname, "../web/auth_captcha.js"), "utf8");
const flush = () => new Promise(resolve => setImmediate(resolve));

function setup({width = 1440, preload = true, renderThrows = false, synchronousToken} = {}) {
  let callbacks;
  let removed = 0;
  let renders = 0;
  let focused = 0;
  let currentDialog;
  let nextTimer = 0;
  const timers = new Map();
  class Element {
    constructor(tag) {
      this.tag = tag; this.style = {}; this.listeners = {};
      this.children = []; this.open = false; this.removed = false;
    }
    setAttribute() {}
    append(...children) { this.children.push(...children); }
    appendChild(child) { this.children.push(child); }
    remove() { this.removed = true; }
    addEventListener(type, listener) { this.listeners[type] = listener; }
    show() { this.open = true; currentDialog = this; }
    close() { this.open = false; }
    focus() { focused++; }
  }
  const document = {
    activeElement: new Element("input"),
    createElement: tag => new Element(tag),
    body: new Element("body"), head: new Element("head"),
  };
  const provider = {
    render: (_, options) => {
      renders++;
      callbacks = options;
      if (renderThrows) throw new Error("render failed");
      if (synchronousToken !== undefined) options.callback(synchronousToken);
      return "widget";
    },
    remove: () => { removed++; },
  };
  const window = {
    __insightFlowReport: arguments[0]?.report === true,
    innerWidth: width,
    setTimeout: (fn, delay) => {
      const id = ++nextTimer;
      timers.set(id, {fn, delay});
      return id;
    },
    clearTimeout: id => timers.delete(id),
    hcaptcha: preload ? provider : undefined,
  };
  vm.runInNewContext(source, { window, document, Promise, Error, Object, URL });
  return {
    request: window.InsightFlowAuthCaptcha.request,
    requestOutcome: window.InsightFlowAuthCaptcha.requestOutcome,
    preload: window.InsightFlowAuthCaptcha.preload,
    renders: () => renders,
    options: () => callbacks,
    dialog: () => currentDialog,
    removed: () => removed,
    focused: () => focused,
    timers: () => timers.size,
    scripts: () => document.head.children,
    installProvider: () => { window.hcaptcha = provider; },
    ready: () => window.insightFlowHCaptchaReady,
    overlay: () => document.body.children.at(-2),
    expire: delay => {
      for (const [id, timer] of [...timers]) {
        if (timer.delay === delay) {
          timers.delete(id);
          timer.fn();
        }
      }
    },
  };
}

test("successful challenge returns a fresh token and restores focus", async () => {
  const env = setup();
  const request = env.request("configured-site-key", "password_sign_in");
  await flush();
  assert.equal(env.dialog().open, true);
  assert.equal(env.options().sitekey, "configured-site-key");
  assert.equal(env.overlay().removed, false);
  assert.equal(env.options().size, "normal");
  env.options().callback("fresh-token");
  assert.equal(await request, "fresh-token");
  assert.equal(env.dialog().open, false);
  assert.equal(env.dialog().removed, true);
  assert.equal(env.overlay().removed, true);
  assert.equal(env.removed(), 1);
  assert.equal(env.focused(), 1);
  assert.equal(env.timers(), 0);
});

test("cancel, close and provider failure never return a usable token", async () => {
  const env = setup();
  const cancelled = env.request("configured-site-key", "sign_up");
  await flush();
  const stale = env.options();
  env.dialog().listeners.cancel({ preventDefault() {} });
  assert.equal(await cancelled, "");
  const closed = env.request("configured-site-key", "sign_up");
  await flush();
  stale.callback("old-token");
  assert.equal(env.dialog().open, true);
  env.dialog().listeners.close();
  assert.equal(await closed, "");
  const failed = env.request("configured-site-key", "google_sign_in");
  const rejection = assert.rejects(failed, /CAPTCHA verification unavailable/);
  await flush();
  env.options()["error-callback"]();
  await rejection;
  assert.equal(env.dialog().open, false);
  assert.equal(env.timers(), 0);
});

test("expired tokens and expired challenges fail closed, including compact mode", async () => {
  for (const [event, error] of [["expired-callback", "challenge_expired"], ["chalexpired-callback", "interactive_timeout"]]) {
    const env = setup({width: 375});
    const result = env.requestOutcome("configured-site-key", "sign_up");
    await flush();
    assert.equal(env.options().size, "compact");
    env.options()[event]();
    env.options().callback("stale");
    assert.deepEqual(JSON.parse(await result), {error});
    assert.equal(env.removed(), 1);
    assert.equal(env.timers(), 0);
  }
});

test("provider errors never return raw payloads or switch providers", async () => {
  const env = setup();
  const result = env.requestOutcome("configured-site-key", "google_sign_in");
  await flush();
  env.options()["error-callback"]("untrusted provider payload");
  assert.deepEqual(JSON.parse(await result), {error: "provider_unavailable"});
  assert.equal(env.renders(), 1);
  assert.equal(env.timers(), 0);
});

test("closing the puzzle or pressing Escape cancels Google without a provider tag", async () => {
  for (const close of [e => e.options()["close-callback"](), e => e.dialog().listeners.keydown({key:"Escape", preventDefault() {}})]) {
    const env = setup();
    const result = env.requestOutcome("configured-site-key", "google_sign_in");
    await flush();
    close(env);
    assert.deepEqual(JSON.parse(await result), {token: ""});
    assert.equal(env.overlay().removed, true);
  }
});

test("an open puzzle never logs a provider stall or reuses proof", async () => {
  const env = setup();
  const warnings = [];
  const request = env.requestOutcome("configured-site-key", "password_sign_in",
    code => warnings.push(code), "https://auth.example.org/ignored?test=1");
  await flush();
  assert.equal(env.scripts().length, 0);
  const opened = env.options()["open-callback"];
  opened();
  opened();
  assert.equal(env.scripts().length, 1);
  const link = env.scripts()[0];
  assert.equal(link.rel, "preconnect");
  assert.equal(link.href, "https://auth.example.org");
  assert.equal(link.crossOrigin, "anonymous");
  env.expire(30000);
  assert.deepEqual(warnings, []);
  assert.equal(env.timers(), 1);
  env.options().callback("fresh-proof");
  assert.deepEqual(JSON.parse(await request), {token: "fresh-proof"});
  assert.equal(link.removed, true);
  opened();
  assert.equal(env.scripts().length, 1);
  assert.equal(env.timers(), 0);
});

test("an invalid preconnect hint cannot bypass verification or the deadline", async () => {
  for (const origin of ["http://invalid.example", "not a URL", "https://name@example.org"]) {
    const env = setup();
    const result = env.requestOutcome("configured-site-key", "google_sign_in", null, origin);
    await flush();
    env.options()["open-callback"]();
    assert.equal(env.scripts().length, 0);
    env.expire(180000);
    assert.deepEqual(JSON.parse(await result), {error: "challenge_timeout"});
    assert.equal(env.removed(), 1);
  }
});

test("slow verification reports progress without interrupting the provider", async () => {
  const env = setup();
  const events = [];
  const request = env.requestOutcome("configured-site-key", "google_sign_in", code => events.push(code));
  await flush();
  env.expire(25000);
  env.expire(30000);
  env.expire(25000);
  assert.equal(env.dialog().open, true);
  assert.equal(env.renders(), 1);
  assert.equal(env.removed(), 0);
  assert.deepEqual(events, ["challenge_slow"]);
  env.expire(180000);
  assert.deepEqual(JSON.parse(await request), {error: "challenge_timeout"});
  assert.equal(env.dialog().open, false);
  assert.equal(env.timers(), 0);
});

test("hCaptcha script ready callback requires an actual provider", async () => {
  const env = setup({preload: false});
  const result = env.requestOutcome("configured-site-key", "google_sign_in");
  env.ready()();
  assert.deepEqual(JSON.parse(await result), {error: "script_load_failed"});
  assert.equal(env.dialog().open, false);
});

test("preload shares a single script and never creates a challenge", async () => {
  const env = setup({preload: false});
  const prewarm = env.preload();
  assert.ok(env.scripts()[0].src.startsWith("https://js.hcaptcha.com/1/api.js?render=explicit"));
  assert.equal(env.scripts().length, 1);
  assert.equal(env.dialog(), undefined);
  assert.equal(env.renders(), 0);
  const request = env.request("configured-site-key", "google_sign_in");
  assert.equal(env.scripts().length, 1);
  env.installProvider();
  env.ready()();
  assert.equal(await prewarm, true);
  await flush();
  assert.equal(env.renders(), 1);
  env.options().callback("fresh-token");
  assert.equal(await request, "fresh-token");
  assert.equal(env.timers(), 0);
});

test("a failed preload allows a fresh explicit script load", async () => {
  const env = setup({preload: false});
  const preload = env.preload();
  env.expire(15000);
  assert.equal(await preload, false);
  assert.equal(env.dialog(), undefined);
  const request = env.request("configured-site-key", "google_sign_in");
  assert.equal(env.scripts().length, 2);
  env.installProvider();
  env.ready()();
  await flush();
  env.options().callback("fresh-token");
  assert.equal(await request, "fresh-token");
});

test("watchdog timeout and duplicate requests cannot continue authentication", async () => {
  const env = setup();
  const first = env.request("configured-site-key", "sign_up");
  const rejection = assert.rejects(first, /CAPTCHA verification unavailable/);
  await flush();
  await assert.rejects(env.request("configured-site-key", "google_sign_in"), /CAPTCHA request unavailable/);
  env.expire(180000);
  await rejection;
  assert.equal(env.timers(), 0);
  const retry = env.request("configured-site-key", "sign_up");
  await flush();
  env.options().callback("fresh-token");
  assert.equal(await retry, "fresh-token");
});

test("long hCaptcha proofs stay intact and the routing tag is outside the limit", async () => {
  const env = setup();
  for (const action of ["password_sign_in", "google_sign_in"]) {
    for (const length of [2049, 16384]) {
      const proof = "x".repeat(length);
      const result = env.requestOutcome("public-site-key", action);
      await flush();
      env.options().callback(proof);
      assert.deepEqual(JSON.parse(await result), {
        token: action === "google_sign_in" ? "hcaptcha:" + proof : proof,
      });
    }
  }
  for (const [value, error] of [[null, "invalid_token"], ["x".repeat(16385), "token_too_long"]]) {
    const result = env.requestOutcome("public-site-key", "google_sign_in");
    await flush();
    env.options().callback(value);
    assert.deepEqual(JSON.parse(await result), {error});
  }
});

test("malformed tokens and action inputs fail closed", async () => {
  const env = setup();
  await assert.rejects(env.request("", "sign_up"), /CAPTCHA request unavailable/);
  await assert.rejects(env.request("configured-site-key", ["sign_up"]), /CAPTCHA request unavailable/);
  await assert.rejects(env.request("configured-site-key", "bad action"), /CAPTCHA request unavailable/);
  for (const token of ["", "   ", null, "x".repeat(16385)]) {
    const request = env.request("configured-site-key", "sign_up");
    const rejection = assert.rejects(request, /CAPTCHA verification unavailable/);
    await flush();
    env.options().callback(token);
    await rejection;
  }
});

test("provider render exceptions fail closed and release pending state", async () => {
  const env = setup({renderThrows: true});
  await assert.rejects(env.request("configured-site-key", "sign_up"), /CAPTCHA verification unavailable/);
  await assert.rejects(env.request("configured-site-key", "sign_up"), /CAPTCHA verification unavailable/);
  assert.equal(env.dialog().open, false);
  assert.equal(env.timers(), 0);
});

test("synchronous success cleans up returned widget exactly once", async () => {
  const env = setup({synchronousToken: "instant-token"});
  assert.equal(await env.request("configured-site-key", "sign_up"), "instant-token");
  assert.equal(env.removed(), 1);
  assert.equal(env.timers(), 0);
});

test("provider load timeout cannot invalidate a later attempt", async () => {
  const env = setup({preload: false});
  const first = env.request("configured-site-key", "sign_up");
  const rejection = assert.rejects(first, /CAPTCHA verification unavailable/);
  const oldScript = env.scripts()[0];
  const lateError = oldScript.onerror;
  const lateLoad = env.ready();
  env.expire(15000);
  await rejection;
  assert.equal(oldScript.removed, true);
  const retry = env.request("configured-site-key", "sign_up");
  const newScript = env.scripts()[1];
  lateError();
  lateLoad();
  assert.equal(newScript.removed, false);
  env.installProvider();
  env.ready()();
  await flush();
  env.options().callback("new-token");
  assert.equal(await retry, "new-token");
  assert.equal(env.timers(), 0);
  const next = env.request("configured-site-key", "sign_up");
  await flush();
  assert.equal(env.scripts().length, 2);
  env.options().callback("next-token");
  assert.equal(await next, "next-token");
});

test("cancel while provider is loading does not reopen an old dialog", async () => {
  const env = setup({preload: false});
  const first = env.request("configured-site-key", "sign_up");
  env.dialog().listeners.cancel({preventDefault() {}});
  assert.equal(await first, "");
  const retry = env.request("configured-site-key", "google_sign_in");
  assert.equal(env.scripts().length, 1);
  env.installProvider();
  env.ready()();
  await flush();
  assert.equal(env.renders(), 1);
  env.options().callback("fresh-google-token");
  assert.equal(await retry, "fresh-google-token");
  assert.equal(env.removed(), 1);
  assert.equal(env.timers(), 0);
});

test("Google uses the backend tag while Supabase receives the unmodified token", async () => {
  const env = setup();
  for (const action of ["google_sign_in", "password_sign_in", "sign_up", "magic_link"]) {
    const result = env.requestOutcome("public-site-key", action);
    await flush();
    assert.equal(env.options().sitekey, "public-site-key");
    env.options().callback("verified");
    assert.deepEqual(JSON.parse(await result), {token: action === "google_sign_in" ? "hcaptcha:verified" : "verified"});
  }
  assert.equal(env.removed(), 4);
});

test("Power BI sends only fixed error labels", async () => {
  for (const [input, expected] of [["network-error","hc_network_error"], ["challenge-error","hc_challenge_error"], ["private text","provider_unavailable"]]) {
    const env = setup({report:true});
    const outcome = env.requestOutcome("site", "password_sign_in");
    await flush();
    env.options()["error-callback"](input);
    assert.deepEqual(JSON.parse(await outcome), {error:expected});
  }
});
