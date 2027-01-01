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
