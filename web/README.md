# Capture protocol v1

Load `bridge.js` as a classic script or side-effect import. Use one client per journal from `window.WearablesBridge.create(app)`. Each app owns its draft and supplies a non-personal, opaque context of 1–256 UTF-16 code units. The kit writes no draft.

| Call | Behavior |
| --- | --- |
| `client.available` | A message handler exists. Registration and camera authorization must still succeed. |
| `client.capabilities` | Version, photo transport and Memory-only embedding transport. The local model can still be unavailable. |
| `await client.photo(context)` | A single current request. Rejects a second one as busy. Only a matching JPEG reaches the caller. |
| `client.cancel()` | Settles the pending photo as cancelled before requesting host cancellation. Safe to repeat. |
| `await client.embed(text)` | Up to 3,200 UTF-16 units. Returns provider, model, dimensions and finite vector, or unavailable. Never compare incompatible models. |
| `window.WearablesSimulator.install({asset, delay})` | Demo and tests only. Install before checking availability. Returns an uninstall function. |

The host receives an action of photo, cancel or embed, plus version 1, app (travel, memory or workbench), origin, request UUID, context, issuedAt and expiresAt in Unix milliseconds. The iPhone host also enforces the exact packaged file URL, web view identity and main frame. File pages label their origin `file://`. This label is for correlation. It cannot authenticate scripts within the same document. Bundle only trusted code.

Responses echo every correlation field, without input text. The adapter rejects incomplete and foreign envelopes, late events, mismatched channels and repeated replies. Update older hosts and pages together. The original event names remain available on window.

- `wearables:capture` adds kind photo, unique id, source, occurredAt in ISO 8601 and a JPEG data URL in asset. Decode locally and check the draft identity again after any asynchronous conversion.
- `wearables:error` adds message and a code such as cancelled, expired, busy, unavailable or failed.
- `wearables:embedding` adds provider, model, dimensions and vector, or unavailable set to true.

A photo expires at 75 seconds. Confirmation expires after 30 seconds and DAT capture is bounded to 35 seconds. Embedding replies expire at 10 seconds. An app change, step change or editor close must call cancel. Hiding the document cancels the photo, and leaving it clears every pending operation. Backgrounding also stops native capture. After an interruption or a system permission dialog, request another photo explicitly.

## Interactive host

[Open the lab](demo.html) to exercise registration, revocation and interrupted captures. Or load `bridge.js` and `simulator.js` in a separate test page and run the example below. The lab installs its own host, so trying to install a second one there will fail.

```js
const canvas = document.createElement("canvas")
canvas.getContext("2d").fillRect(20, 20, 50, 50)
const provider = WearablesSimulator.createProvider({
  asset: canvas.toDataURL("image/jpeg"), delay: 50,
})
const device = provider.app("travel")
device.respond(device.register(), true)
device.respond(device.requestPermission(), true)
const client = WearablesBridge.create("travel")
const photo = client.photo("stop-01")
device.respond(device.state().token, true)
console.log((await photo).source) // simulator
provider.dispose()
```

The provider keeps one session per app, in memory. The registration and camera dialogs use separate opaque tokens. A response to an old dialog or another app returns false. Denial, revocation and disconnection invalidate pending operations. Reconnecting retains existing grants without taking a photo. Unregistering clears them. The lab does not model a global Meta account or contention for one physical radio.

| Control | Purpose |
| --- | --- |
| `device.state()` | Snapshot of registration, connection, permission, current prompt, capture, battery and delay. No image or previously submitted embedding text. |
| `register()`, `requestPermission()`, `respond(token, boolean)` | Manually drive registration, permission and per-photo approval. |
| `revoke()`, `unregister()`, `disconnect()`, `reconnect()`, `cancel()` | Tear down or resume one app. No operation restarts automatically. |
| `setDelay(ms)`, `replay()` | Choose 0–90,000 ms and send a synthetic response with the previous envelope to check stale-event rejection. |
| `setBattery(percent)` | Set an integer from 0 to 100 or null for unknown. Only this simulator blocks or interrupts at 10% or below. |
| `provider.dispose()` | Settle pending work, detach listeners and remove the simulated handler. |

The old `install({asset, delay})` convenience function still returns a disposer and starts in a preauthorized fixture. Use `createProvider` for lifecycle tests. Local Memory vectors do not depend on simulated glasses power. All event names and v1 envelopes are unchanged.
