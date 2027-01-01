// Test/demo only. Never include in a production build.
(function (w) {
  "use strict";
  function install({ asset, delay = 30, embed, error } = {}) {
    if (w.webkit?.messageHandlers?.wearables) throw new Error("Bridge already installed");
    const timers = new Map();
    function postMessage(msg) {
      const { action, text, ...meta } = msg;
      if (action === "cancel") {
        clearTimeout(timers.get(meta.request));
        timers.delete(meta.request);
        return;
      }
      timers.set(meta.request, setTimeout(() => {
        timers.delete(meta.request);
        const photo = action === "photo";
        const event = error ? "error" : photo ? "capture" : "embedding";
        const payload = error || (photo ? {
          id: w.crypto.randomUUID(), source: "simulator", kind: "photo",
          occurredAt: new Date().toISOString(), asset,
        } : embed?.(text) || { unavailable: true });
        w.dispatchEvent(new CustomEvent("wearables:" + event, { detail: { ...meta, ...payload } }));
      }, delay));
    }
    w.webkit ??= {};
    w.webkit.messageHandlers ??= {};
    w.webkit.messageHandlers.wearables = { postMessage };
    return () => {
      for (const t of timers.values()) clearTimeout(t);
      timers.clear();
      delete w.webkit.messageHandlers.wearables;
    };
  }
  w.WearablesSimulator = Object.freeze({ install });
})(window);
