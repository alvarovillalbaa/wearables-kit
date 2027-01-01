// MIT © 2027 Alvaro Villalba and Wearables Kit contributors.
// Development host only. Never include it in production pages or the iOS app.
(function (w) {
  "use strict";
  const apps = ["travel", "memory", "workbench"];
  const messages = {
    registration: "Register this simulated app first.",
    denied: "Camera permission is missing.",
    disconnected: "Simulated glasses disconnected.",
    battery: "Simulated battery reserve reached.",
    busy: "This app already has a pending request.",
    expired: "The simulated request expired.",
    cancelled: "Simulated request cancelled.",
    unavailable: "The simulator was removed.",
  };
  const problem = code => Object.assign(new Error(messages[code]), { code });

  // One independent host session per app, like three iOS app sandboxes.
  // Interactive mode starts unregistered and requires explicit confirmations.
  function createProvider({ asset, delay = 1500, embed, error, automatic = false, onChange } = {}) {
    if (w.webkit?.messageHandlers?.wearables) throw new Error("Bridge already installed");
    const origin = w.location.protocol === "file:" ? "file://" : w.location.origin;
    const sessions = new Map(), embeddings = new Map();
    let disposed = false;

    function dispatch(channel, meta, payload) {
      w.dispatchEvent(new CustomEvent("wearables:" + channel, {
        detail: { ...payload, ...meta },
      }));
    }
    function fail(meta, code) {
      dispatch("error", meta, { code, message: messages[code] });
    }
    function validDelay(ms) {
      if (!Number.isInteger(ms) || ms < 0 || ms > 90000) throw new RangeError("Delay must be 0–90000 ms");
      return ms;
    }
    function fixture() {
      return {
        id: w.crypto.randomUUID(), source: "simulator", kind: "photo",
        occurredAt: new Date().toISOString(), asset,
      };
    }

    function journal(app) {
      if (!apps.includes(app)) throw new TypeError("Unknown app");
      if (sessions.has(app)) return sessions.get(app);
      let connected = true, battery = null, latency = validDelay(delay);
      let registered = automatic, permission = automatic ? "granted" : "unknown";
      let prompt = null, shot = null, last = null;

      function state() {
        return Object.freeze({
          app, connected, registered, permission, battery, delay: latency,
          prompt: prompt?.kind || null, token: prompt?.id || null,
          capture: shot ? (prompt ? "confirming" : "capturing") : "idle",
          request: shot?.meta.request || null, canReplay: !!last,
        });
      }
      function notify() { onChange?.(state()); }
      function cameraBlocker() {
        if (!connected) return "disconnected";
        if (!registered) return "registration";
        if (permission !== "granted") return "denied";
        // An illustrative lab policy only. The real host responds to typed DAT failures.
        if (battery !== null && battery <= 10) return "battery";
      }
      function clearPrompt() {
        clearTimeout(prompt?.timer);
        prompt = null;
      }
      function finish(code) {
        const job = shot;
        if (!job) return;
        clearTimeout(job.timer);
        clearPrompt();
        shot = null;
        last = job.meta; // Deliberate replay test. Never retain the image or embedding text.
        if (code) fail(last, code);
        else if (error) dispatch("error", last, error);
        else dispatch("capture", last, fixture());
        notify();
      }
      function interrupt(code) {
        clearPrompt();
        if (shot) finish(code);
        else notify();
      }
      function ask(kind) {
        if (disposed) throw problem("unavailable");
        if (!connected) throw problem("disconnected");
        if (prompt || (shot && kind !== "capture")) throw problem("busy");
        if (kind === "permission" && !registered) throw problem("registration");
        if (kind === "registration" && registered) throw problem("busy");
        const id = w.crypto.randomUUID();
        const ttl = kind === "capture" ? Math.min(30000, shot.meta.expiresAt - Date.now()) : 100000;
        prompt = { kind, id, deadline: Date.now() + ttl, timer: setTimeout(() => {
          if (prompt?.id === id) interrupt("expired");
        }, ttl) };
        notify();
        return id;
      }
      function start() {
        const job = shot;
        const remaining = job.meta.expiresAt - Date.now();
        if (remaining <= 0) return finish("expired");
        job.timer = setTimeout(() => {
          if (shot !== job) return;
          const expired = Date.now() >= job.meta.expiresAt || latency >= remaining;
          finish(expired ? "expired" : cameraBlocker());
        }, Math.min(latency, remaining));
        notify();
      }
      function respond(id, allow) {
        if (disposed || !prompt || prompt.id !== id || typeof allow !== "boolean") return false;
        // A suspended tab can resume with a pending click before its timeout runs.
        if (Date.now() >= prompt.deadline) {
          interrupt("expired");
          return false;
        }
        const { kind } = prompt;
        clearPrompt();
        if (kind === "registration") registered = allow;
        if (kind === "permission") permission = allow ? "granted" : "denied";
        if (kind === "capture") {
          if (allow) start();
          else finish("cancelled");
        } else notify();
        return true;
      }
      function receive(action, meta) {
        if (action === "cancel") {
          const active = shot?.meta;
          if (active && ["request", "context", "issuedAt", "expiresAt"].every(k => active[k] === meta[k])) {
            interrupt("cancelled");
          }
          return;
        }
        if (shot || prompt) return fail(meta, "busy");
        const code = cameraBlocker();
        if (code) return fail(meta, code);
        shot = { meta };
        if (automatic) start();
        else ask("capture");
      }

      const controls = Object.freeze({
        state, register: () => ask("registration"), requestPermission: () => ask("permission"),
        respond, cancel: () => interrupt("cancelled"),
        disconnect() { connected = false; interrupt("disconnected"); },
        reconnect() { connected = true; notify(); },
        revoke() { permission = "denied"; interrupt("denied"); },
        unregister() { registered = false; permission = "unknown"; interrupt("registration"); last = null; notify(); },
        setDelay(ms) {
          if (shot) throw problem("busy");
          latency = validDelay(ms);
          notify();
        },
        setBattery(level) {
          if (level !== null && (!Number.isInteger(level) || level < 0 || level > 100)) {
            throw new RangeError("Battery must be null or 0–100");
          }
          battery = level;
          if (shot && cameraBlocker()) finish("battery");
          else notify();
        },
        replay() {
          if (!last || disposed) return false;
          dispatch("capture", last, fixture());
          return true;
        },
      });
      const session = { controls, receive, dispose: () => interrupt("unavailable") };
      sessions.set(app, session);
      return session;
    }

    function postMessage(msg) {
      if (disposed) throw problem("unavailable");
      const { action, text, ...meta } = msg;
      if (meta.version !== 1 || meta.origin !== origin || !apps.includes(meta.app) ||
          !["photo", "embed", "cancel"].includes(action) || !meta.context || !meta.request ||
          !Number.isSafeInteger(meta.issuedAt) || !Number.isSafeInteger(meta.expiresAt) ||
          meta.issuedAt > Date.now() || meta.expiresAt - meta.issuedAt > (action === "embed" ? 10000 : 75000)) return;
      if (action !== "cancel" && Date.now() >= meta.expiresAt) return fail(meta, "expired");
      if (action !== "embed") return journal(meta.app).receive(action, meta);
      if (meta.app !== "memory" || typeof text !== "string" || text.length > 3200) return;
      if (embeddings.has(meta.request)) return;
      // Memory embeddings belong to the phone. Glasses availability has no effect on them.
      const ms = Math.min(journal(meta.app).controls.state().delay, meta.expiresAt - Date.now());
      const timer = setTimeout(() => {
        embeddings.delete(meta.request);
        if (Date.now() >= meta.expiresAt) return fail(meta, "expired");
        if (error) return dispatch("error", meta, error);
        try { dispatch("embedding", meta, embed?.(text) || { unavailable: true }); }
        catch { dispatch("embedding", meta, { unavailable: true }); }
      }, ms);
      embeddings.set(meta.request, { timer, meta });
    }

    const handler = { postMessage };
    w.webkit ??= {};
    w.webkit.messageHandlers ??= {};
    w.webkit.messageHandlers.wearables = handler;
    function cancelCamera() {
      for (const session of sessions.values()) session.controls.cancel();
    }
    function leave() {
      cancelCamera();
      // The client rejects its promises on pagehide. Drop the corresponding
      // host jobs too, so no provider processes their text after navigation.
      for (const { timer } of embeddings.values()) clearTimeout(timer);
      embeddings.clear();
    }
    function hidden() { if (w.document.hidden) cancelCamera(); }
    w.addEventListener("pagehide", leave);
    w.document.addEventListener("visibilitychange", hidden);
    function dispose() {
      if (disposed) return;
      disposed = true;
      w.removeEventListener("pagehide", leave);
      w.document.removeEventListener("visibilitychange", hidden);
      if (w.webkit.messageHandlers.wearables === handler) delete w.webkit.messageHandlers.wearables;
      for (const session of sessions.values()) session.dispose();
      for (const { timer, meta } of embeddings.values()) {
        clearTimeout(timer);
        fail(meta, "unavailable");
      }
      embeddings.clear();
    }
    return Object.freeze({ app: name => journal(name).controls, dispose });
  }

  // Retain the short, already-authorized fixture used by existing test suites.
  function install(options = {}) {
    return createProvider({ delay: 30, ...options, automatic: true }).dispose;
  }
  w.WearablesSimulator = Object.freeze({ install, createProvider });
})(window);
