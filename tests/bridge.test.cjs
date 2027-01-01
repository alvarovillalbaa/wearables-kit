"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const jpeg = "data:image/jpeg;base64,/9j/2Q=="; // Signature only. No decoder or physical camera here.
function browser(withSimulator = false) {
  const calls = [];
  let now = Date.now();
  const window = Object.assign(new EventTarget(), {
    crypto, location: new URL("file:///bundle/journal.html"), document: new EventTarget(),
  });
  const sandbox = vm.createContext({ window, clearTimeout, setTimeout, CustomEvent,
    Date: class extends Date { static now() { return now; } } });
  for (const script of ["bridge.js", "simulator.js"]) {
    vm.runInContext(fs.readFileSync(path.join(__dirname, "..", "web", script), "utf8"), sandbox);
  }
  if (!withSimulator) {
    window.webkit = { messageHandlers: { wearables: { postMessage: m => calls.push(m) } } };
  }
  return {
    calls, window,
    create: window.WearablesBridge.create,
    tick: ms => { now += ms; },
    send: (msg, changes = {}, type = "capture") => window.dispatchEvent(new CustomEvent("wearables:" + type, {
      detail: { ...msg, source: "fixture", kind: "photo", id: "valid", asset: jpeg,
        occurredAt: new Date(now).toISOString(), ...changes },
    })),
  };
}

test("all apps require the full correlation envelope and ignore duplicate results", async () => {
  const { calls, create, send } = browser();
  for (const app of ["memory", "travel", "workbench"]) {
    const bridge = create(app);
    assert.equal(bridge.available, true);
    assert.equal(bridge.capabilities.embed, app === "memory");
    const result = bridge.photo("step.7");
    const msg = calls.at(-1);
    assert.equal(msg.version, 1);
    assert.equal(msg.app, app);
    assert.equal(msg.origin, "file://");
    assert.equal(msg.expiresAt - msg.issuedAt, 75000);
    for (const change of [{ app: "other" }, { request: "other" }, { context: "step.8" },
      { origin: "https://example.test" }, { issuedAt: 1 }, { expiresAt: 2 }, { version: 2 }]) {
      send(msg, { ...change, id: "wrong" });
      send(msg, change, "error");
    }
    send(msg);
    send(msg, { id: "duplicate" });
    assert.equal((await result).id, "valid");
  }
});

test("cancel before issuing a second photo, even when reusing the same step", async () => {
  const { calls, create, send } = browser();
  const b = create("workbench");
  const first = b.photo("same");
  await assert.rejects(b.photo("other"), { code: "busy" });
  b.cancel();
  await assert.rejects(first, { code: "cancelled" });
  assert.equal(calls[1].request, calls[0].request);
  assert.equal(calls[1].action, "cancel");
  const next = b.photo("same");
  send(calls[0], { id: "stale" });
  send(calls[2]);
  assert.equal((await next).id, "valid");
});

test("foreground deadlines, page teardown and denials release the slot", async () => {
  const { calls, create, send, tick, window } = browser();
  const b = create("travel");
  let job = b.photo("a");
  tick(75000);
  send(calls[0]);
  await assert.rejects(job, { code: "expired" });
  job = b.photo("b");
  window.dispatchEvent(new Event("pagehide"));
  await assert.rejects(job, { code: "cancelled" });
  job = b.photo("c");
  send(calls.at(-1), { code: "unavailable", message: "Vincula las gafas." }, "error");
  await assert.rejects(job, { code: "unavailable" });
  job = b.photo("d");
  send(calls.at(-1), { asset: "https://example.test" });
  await assert.rejects(job, { code: "failed" });
});

test("two embeddings may finish out of order while a photo is active", async () => {
  const { calls, create, send } = browser();
  const b = create("memory");
  const p = b.photo("editor"), a = b.embed("one"), c = b.embed("two");
  const meta = { model: "fixture-v1", provider: "local", dimensions: 2 };
  send(calls[2], { ...meta, vector: [0, 1] }, "embedding");
  send(calls[1], { ...meta, vector: [1, 0] }, "embedding");
  send(calls[0]);
  assert.equal((await p).id, "valid");
  assert.deepEqual((await a).vector, [1, 0]);
  assert.deepEqual((await c).vector, [0, 1]);
  const invalid = b.embed("three");
  send(calls.at(-1), { ...meta, vector: [1] }, "embedding");
  await assert.rejects(invalid, { code: "failed" });
});

test("explicit simulator is reusable and removable for each app", async () => {
  for (const app of ["travel", "memory", "workbench"]) {
    const { create, window } = browser(true);
    const bridge = create(app);
    assert.equal(bridge.available, false);
    await assert.rejects(bridge.photo("x"), { code: "unavailable" });
    const dispose = window.WearablesSimulator.install({ asset: jpeg, delay: 1 });
    assert.equal((await bridge.photo("x")).source, "simulator");
    assert.equal((await bridge.embed("test")).unavailable, true);
    dispose();
    assert.equal(bridge.available, false);
  }
});

function lab(options = {}) {
  const b = browser(true);
  const provider = b.window.WearablesSimulator.createProvider({ asset: jpeg, delay: 2, ...options });
  function ready(app) {
    const host = provider.app(app);
    assert.ok(host.respond(host.register(), true));
    assert.ok(host.respond(host.requestPermission(), true));
    return host;
  }
  return { ...b, provider, ready };
}

test("registration and camera consent are separate, scoped and revocable", async t => {
  const { provider, create } = lab();
  t.after(provider.dispose);
  const a = provider.app("travel"), b = provider.app("memory");
  const journal = create("travel");
  await assert.rejects(journal.photo("before"), { code: "registration" });
  assert.throws(() => a.requestPermission(), { code: "registration" });
  const deniedLink = a.register();
  assert.ok(a.respond(deniedLink, false));
  assert.equal(a.state().registered, false);
  const link = a.register();
  assert.equal(b.respond(link, true), false);
  assert.ok(a.respond(link, true));
  assert.equal(a.respond(link, true), false);
  assert.equal(a.state().permission, "unknown");
  assert.ok(a.respond(a.requestPermission(), false));
  await assert.rejects(journal.photo("denied"), { code: "denied" });
  assert.ok(a.respond(a.requestPermission(), true));
  const result = journal.photo("active");
  assert.equal(a.state().capture, "confirming");
  assert.ok(a.respond(a.state().token, true));
  assert.equal((await result).source, "simulator");
  assert.equal(b.state().registered, false);
  assert.equal(b.state().permission, "unknown");
  const revoked = journal.photo("new");
  a.revoke();
  await assert.rejects(revoked, { code: "denied" });
  a.unregister();
  assert.equal(a.state().permission, "unknown");
  await assert.rejects(journal.photo("removed"), { code: "registration" });
});

test("disconnection invalidates pending grants and never restarts capture on reconnect", async t => {
  const { provider, create } = lab();
  t.after(provider.dispose);
  const host = provider.app("workbench"), app = create("workbench");
  host.respond(host.register(), true);
  const pending = host.requestPermission();
  host.disconnect();
  assert.equal(host.respond(pending, true), false);
  assert.throws(() => host.requestPermission(), { code: "disconnected" });
  host.reconnect();
  assert.equal(host.state().permission, "unknown");
  host.respond(host.requestPermission(), true);
  const capture = app.photo("screws");
  host.respond(host.state().token, true);
  host.disconnect();
  await assert.rejects(capture, { code: "disconnected" });
  await assert.rejects(app.photo("offline"), { code: "disconnected" });
  host.reconnect();
  assert.equal(host.state().capture, "idle");
  const again = app.photo("board");
  assert.equal(host.replay(), true);
  assert.equal(host.state().capture, "confirming");
  host.respond(host.state().token, true);
  assert.equal((await again).context, "board");
});

test("cross-app concurrency has separate permissions, cancellation, and late responses", async t => {
  const { provider, create, ready } = lab({ delay: 8 });
  t.after(provider.dispose);
  const first = ready("workbench"), second = ready("travel");
  const workbench = create("workbench"), travel = create("travel");
  const a = workbench.photo("step.1"), b = travel.photo("step.1");
  const token = first.state().token;
  assert.equal(second.respond(token, true), false);
  assert.ok(first.respond(token, true));
  assert.ok(second.respond(second.state().token, true));
  assert.notEqual(first.state().request, second.state().request);
  await assert.rejects(workbench.photo("other"), { code: "busy" });
  workbench.cancel();
  await assert.rejects(a, { code: "cancelled" });
  assert.equal(first.state().capture, "idle");
  assert.equal(first.replay(), true);
  assert.equal((await b).app, "travel");
  const c = workbench.photo("step.2");
  first.replay();
  first.respond(first.state().token, false);
  await assert.rejects(c, { code: "cancelled" });
  const d = workbench.photo("step.3");
  first.replay();
  first.respond(first.state().token, true);
  assert.equal((await d).context, "step.3");
});

test("battery reserve safely blocks or interrupts the camera, never local embeddings", async t => {
  const { provider, create, ready } = lab({ embed: () => ({
    provider: "fixture", model: "synthetic", dimensions: 2, vector: [1, 0],
  }) });
  t.after(provider.dispose);
  const host = ready("memory"), app = create("memory");
  host.setBattery(10);
  await assert.rejects(app.photo("low"), { code: "battery" });
  assert.throws(() => host.setBattery(101), /Battery/);
  host.setBattery(11);
  const pending = app.photo("last");
  host.respond(host.state().token, true);
  host.setBattery(0);
  await assert.rejects(pending, { code: "battery" });
  host.disconnect();
  assert.equal((await app.embed("local")).model, "synthetic");
  host.reconnect();
  host.setBattery(null);
  const request = app.photo("unknown");
  host.respond(host.state().token, true);
  assert.equal((await request).kind, "photo");
  assert.equal(provider.app("travel").state().battery, null);
});

test("late confirmation, hidden pages and disposal cannot leak work to the next lab", async () => {
  const { provider, create, ready, tick, window } = lab();
  const host = ready("memory"), app = create("memory");
  assert.throws(() => host.setDelay(-1), /Delay/);
  const first = app.photo("a");
  tick(75001);
  host.respond(host.state().token, true);
  await assert.rejects(first, { code: "expired" });
  const hidden = app.photo("b");
  window.document.hidden = true;
  window.document.dispatchEvent(new Event("visibilitychange"));
  await assert.rejects(hidden, { code: "cancelled" });
  window.document.hidden = false;
  const last = app.photo("c"), vector = app.embed("nothing");
  provider.dispose();
  await assert.rejects(last, { code: "unavailable" });
  await assert.rejects(vector, { code: "unavailable" });
  assert.equal(app.available, false);
  const other = window.WearablesSimulator.createProvider({ asset: jpeg });
  assert.equal(other.app("memory").state().registered, false);
  other.dispose();
});

test("a delayed timer cannot extend a camera or permission confirmation", async t => {
  const { provider, create, ready, tick } = lab();
  t.after(provider.dispose);
  const device = ready("workbench");
  const shot = create("workbench").photo("bench");
  const token = device.state().token;
  tick(30001);
  const accepted = device.respond(token, true);
  await assert.rejects(shot, { code: "expired" });
  assert.equal(accepted, false);
  assert.equal(device.state().capture, "idle");
  device.revoke();
  const grant = device.requestPermission();
  tick(100001);
  assert.equal(device.respond(grant, true), false);
  assert.equal(device.state().permission, "denied");
});

test("leaving the page discards queued embedding text before provider execution", async t => {
  let calls = 0;
  const { provider, window, create } = lab({ embed: () => { calls++; } });
  t.after(provider.dispose);
  const pending = create("memory").embed("synthetic note");
  window.dispatchEvent(new Event("pagehide"));
  await assert.rejects(pending, { code: "cancelled" });
  await new Promise(resolve => setTimeout(resolve, 15));
  assert.equal(calls, 0);
});
