"use strict";
const byId = id => document.getElementById(id);
const app = byId("app"), statusLine = byId("status"), draft = byId("draft");
const canvas = document.createElement("canvas");
canvas.width = 720;
canvas.height = 360;
const paint = canvas.getContext("2d");
paint.fillStyle = "#123c38";
paint.fillRect(0, 0, canvas.width, canvas.height);
paint.fillStyle = "#ffd083";
paint.fillRect(100, 70, 165, 165);
paint.beginPath();
paint.arc(520, 152, 83, 0, 2 * Math.PI);
paint.fill();
paint.fillStyle = "white";
paint.font = "26px monospace";
paint.fillText("SYNTHETIC    /    A     B", 140, 300);
const synthetic = canvas.toDataURL("image/jpeg");
const simulator = window.WearablesSimulator.createProvider({
  asset: synthetic,
  onChange: state => { if (state.app === app.value) render(); },
});
let step = 1, generation = 0, decoding = false;
let bridge = window.WearablesBridge.create(app.value), host = simulator.app(app.value);
const log = byId("events");
function eventLine(text) {
  const item = document.createElement("li");
  item.textContent = app.value + " · " + text;
  log.prepend(item);
  while (log.children.length > 8) log.lastChild.remove();
}
function render() {
  const s = host.state();
  const busy = !!s.prompt || s.capture !== "idle" || decoding;
  byId("device").textContent = [
    s.connected ? "Connected" : "Disconnected",
    s.registered ? "Registered" : "Unregistered",
    "Camera " + s.permission, s.capture,
  ].join(" · ");
  byId("register").disabled = !!s.prompt || (!s.connected && !s.registered);
  byId("register").textContent = s.registered ? "Unregister" : "Simulate registration";
  byId("permission").disabled = !s.registered || !!s.prompt || (!s.connected && s.permission !== "granted");
  byId("permission").textContent = s.permission === "granted" ? "Revoke camera" : "Camera permission";
  byId("connection").textContent = s.connected ? "Disconnect" : "Reconnect";
  byId("take").disabled = busy;
  byId("cancel").disabled = !busy;
  byId("parallel").disabled = s.capture === "idle";
  byId("late").disabled = !s.canReplay;
  byId("delay").disabled = s.capture !== "idle";
  byId("delay").value = String(s.delay);
  byId("battery").value = s.battery === null ? "unknown" : String(s.battery);
  byId("prompt").hidden = !s.prompt;
  if (s.prompt) {
    byId("question").textContent = {
      registration: "Simulate registering this journal?",
      permission: "Allow this journal to use the simulated camera?",
      capture: "Capture one synthetic photo into this draft?",
    }[s.prompt];
    for (const allow of [true, false]) {
      byId(allow ? "allow" : "deny").onclick = () => {
        if (!host.respond(s.token, allow)) return;
        eventLine(s.prompt + (allow ? " accepted" : " denied"));
        statusLine.textContent = s.prompt === "capture" && allow
          ? "Waiting for a synthetic photo…" : "Draft unchanged.";
      };
    }
  }
}

function stop() {
  generation++;
  bridge.cancel();
  host.cancel();
  decoding = false;
  render();
  statusLine.textContent = "Cancelled. Draft unchanged.";
}
function next() {
  stop();
  bridge = window.WearablesBridge.create(app.value);
  host = simulator.app(app.value);
  draft.hidden = true;
  byId("empty").hidden = false;
  draft.removeAttribute("src");
  byId("local").value = "";
  byId("step").textContent = "Step " + ++step;
  statusLine.textContent = "No photo yet";
  log.replaceChildren();
  eventLine("Opened step " + step);
  render();
}

async function preview(request, label) {
  const turn = ++generation;
  decoding = true;
  render();
  statusLine.textContent = host.state().prompt ? "Confirm the simulated photo." : "Reading photo…";
  try {
    const { asset } = await request;
    const image = new Image();
    image.src = asset;
    await image.decode();
    if (generation !== turn) return;
    draft.src = asset;
    draft.hidden = false;
    byId("empty").hidden = true;
    statusLine.textContent = label + " · Draft only";
    eventLine(label + " received at step " + step);
  } catch (error) {
    if (generation !== turn) return;
    const reason = error?.code ? error.message : "Unable to load photo.";
    statusLine.textContent = reason + " Draft unchanged.";
    eventLine(error?.code || "preview failed");
  } finally {
    if (generation === turn) { decoding = false; render(); }
  }
}

byId("register").onclick = () => {
  if (host.state().registered) { host.unregister(); eventLine("Registration removed"); }
  else host.register();
};
byId("permission").onclick = () => {
  if (host.state().permission === "granted") { host.revoke(); eventLine("Permission revoked"); }
  else host.requestPermission();
};
byId("connection").onclick = () => {
  if (host.state().connected) { host.disconnect(); eventLine("Disconnected"); }
  else { host.reconnect(); eventLine("Reconnected. Request a new photo."); }
};
byId("battery").onchange = e => {
  host.setBattery(e.target.value === "unknown" ? null : Number(e.target.value));
  eventLine("Battery " + e.target.value);
};
byId("delay").onchange = e => host.setDelay(Number(e.target.value));
byId("take").onclick = () => preview(bridge.photo("step-" + step), "Synthetic photo");
byId("cancel").onclick = () => { stop(); eventLine("Cancelled"); };
byId("next").onclick = next;
byId("parallel").onclick = async () => {
  const turn = generation;
  try { await bridge.photo("parallel-" + step); }
  catch (e) { if (generation === turn) eventLine("Second request rejected · " + e.code); }
};
byId("late").onclick = () => {
  if (host.replay()) eventLine("Replayed previous request. Check that the draft did not change.");
};
app.onchange = next;
byId("local").onchange = e => {
  const file = e.target.files[0];
  e.target.value = "";
  if (!file) return;
  stop();
  if (file.type !== "image/jpeg" || file.size > 10 * 1024 * 1024) {
    statusLine.textContent = "Choose a JPEG up to 10 MiB.";
    return;
  }
  preview(new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve({ asset: reader.result });
    reader.onerror = reject;
    reader.readAsDataURL(file);
  }), "Local photo");
};
render();
document.addEventListener("visibilitychange", () => { if (document.hidden && decoding) stop(); });
window.addEventListener("pagehide", stop);
