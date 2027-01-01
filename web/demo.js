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
const simulator = window.WearablesSimulator.install({ asset: synthetic, delay: 1500 });
let step = 1, generation = 0, bridge = window.WearablesBridge.create(app.value);

function idle() {
  byId("take").disabled = false;
  byId("cancel").disabled = true;
}
function stop() {
  generation++;
  bridge.cancel();
  idle();
  statusLine.textContent = "Cancelled. Draft unchanged.";
}
function next() {
  stop();
  bridge = window.WearablesBridge.create(app.value);
  draft.hidden = true;
  draft.removeAttribute("src");
  byId("local").value = "";
  byId("step").textContent = "Step " + ++step;
  statusLine.textContent = "No photo yet";
}

async function preview(request, label) {
  const turn = ++generation;
  byId("take").disabled = true;
  byId("cancel").disabled = false;
  statusLine.textContent = "Waiting for a photo…";
  try {
    const { asset } = await request;
    const image = new Image();
    image.src = asset;
    await image.decode();
    if (generation !== turn) return;
    draft.src = asset;
    draft.hidden = false;
    statusLine.textContent = label + " · Draft only";
  } catch {
    if (generation === turn) statusLine.textContent = "Unable to load photo. Draft unchanged.";
  } finally {
    if (generation === turn) idle();
  }
}
byId("take").onclick = () => preview(bridge.photo("step-" + step), "Synthetic photo");
byId("cancel").onclick = stop;
byId("next").onclick = next;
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
