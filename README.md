# Wearables Kit

[Español](README.es.md) · [Capture protocol](web/README.md) · [iPhone setup](ios/README.md) · [Migration guide](migration/README.md)

Take a photo into the active journal draft, or use the Swift and Kotlin modules independently. The applications own the draft, its attachments and the decision to save. A capture never creates a training record.

## Try it locally

Open [web/demo.html](web/demo.html) from a checkout. Choose Workbench, click **Simulate photo**, then **Next step** before the 1.5 second delay ends. The new draft stays empty. Try again and let the request complete. The test chart appears for review. **Try a local photo** previews a JPEG you choose in the same tab. This demo needs no account, glasses or network. If your browser restricts scripts under file URLs, serve just the demo directory with Python 3.11+.

```sh
python3 -m http.server 4189 --bind 127.0.0.1 --directory web
# Open http://127.0.0.1:4189/demo.html
```

| Input | Observable result |
| --- | --- |
| Simulated camera and active step | Synthetic chart with a square and a circle, marked as a draft |
| Cancel, leave the page or change steps | No late write into the next draft |
| Your test JPEG under 10 MiB | Local preview only, cleared when switching journals |
| Real iPhone with compatible glasses | Explicit registration, camera permission and confirmation required. Device validation pending |

Production pages include [bridge.js](web/bridge.js) only. Try this in the demo console while idle. The result is a JPEG data URL delivered with the request ID. Keep the image out of logs.

```js
const journal = window.WearablesBridge.create("workbench")
const shot = await journal.photo("step-7")
console.log(shot.kind, shot.source) // photo simulator
```

## Architecture

| Layer | Reuse | Application boundary |
| --- | --- | --- |
| Web | Correlated events, cancellation, optional simulator | Editors, study steps, searches and durable storage stay in each app |
| iOS | Same Swift host in three targets, Core and Camera from Meta DAT 1.2.0 | Separate bundles, return schemes, permissions, exports and WebKit stores |
| SwiftPM | AgentHubCore, AgentHubWidgetModel, AgentHubUI, BoardCore | Signing, enrollment, document UI and approval decisions stay in consumers |
| Wear OS | Kotlin Run and DailyCount models | AndroidKeyStore and network client stay in the app |

Use the root Swift 6 manifest with macOS 14+, iOS 17+, watchOS 10+ or visionOS 2+. The original nested package identities and deployment targets remain available. A fresh consumer of all four Swift products runs with `python3 -B tests/consumer.py` on macOS, with no Meta SDK. For Kotlin add `packages/wear-core/src/main/kotlin` to the consumer's main source set once. The kit has no Android app or Gradle wrapper.

The iPhone targets require iOS 17.2+, Xcode, XcodeGen, compatible app HTML and a separate DAT download. See [the iOS checklist](ios/README.md) for unsigned builds. A successful package build gives no evidence about glasses compatibility, registration, camera or regional availability. A simulator can validate routing before physical pairing.

## Check a checkout

Portable tests use Python 3.11+, Git and Node 24+ with no downloaded JavaScript or Python dependencies.

```sh
python3 -B -m unittest discover -s tests -v
python3 -B migration/migrate.py audit
node --test tests/bridge.test.cjs
```

Run `swift test` with full Xcode. Test the same native request validation without Xcode's XCTest framework on a Mac with Swift 6.4 and Command Line Tools.

```sh
d="$(mktemp -d)"
swiftc ios/Sources/JournalRequest.swift tests/RequestChecks.swift -o "$d/requests"
"$d/requests"
```

Read [CONTRIBUTING.md](CONTRIBUTING.md) before changing contracts or copies. Keep source, simulator, native compilation and device results distinct.

## Distribution

The kit is [MIT licensed](LICENSE). Keep the [Apple](packages/apple-core/LICENSE), [Wear OS](packages/wear-core/LICENSE) and [Board](packages/board-core/LICENSE) notices with their code, including migration patches. Meta DAT is an external binary dependency subject to [Meta's own terms](https://github.com/meta/meta-wearables-dat-ios/blob/1.2.0/LICENSE). No DAT binaries, signing credentials or app HTML are distributed here. The publication and access decision is separate from the license.
