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
