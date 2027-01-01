# Wearables Kit

[Español](README.es.md) · [Capture protocol](web/README.md) · [iPhone setup](ios/README.md) · [Migration guide](migration/README.md) · [Security](SECURITY.md)

Give a journal one photo at a time. If the reader switches from a disassembly step to a different project before the photo arrives, the next draft stays empty. The kit supplies a small web adapter, an interactive glasses simulator, a shared iPhone host, and standalone Swift and Kotlin modules.

## Start the offline lab

On a Mac, run this from a checkout.

```sh
open web/demo.html
```

On other platforms open [web/demo.html](web/demo.html) in a modern browser. If your browser restricts file URLs, run `python3 -m http.server 4189 --bind 127.0.0.1 --directory web` and open [the local lab](http://127.0.0.1:4189/demo.html). No install, account, API key, SDK or device is needed for this lab. Use a test photo if you try the optional file picker.

1. Select **Workbench**, click **Simulate registration** and allow it. Open **Camera permission**, deny it and try **Simulate photo**. The draft stays empty.
2. Allow the camera and request another photo. Confirm the capture. You should see the synthetic chart below. Only this app has permission.
3. Set an 8 second delay. Start another capture, then try **Request second photo**, **Disconnect** or **Next step**. Reconnect and use **Replay previous reply**. Only a fresh request and confirmation may fill the new draft.
4. Switch to **Travel Companion**. Check the separate registration, permission, battery and draft. Set a low battery in the first app and try again. Reload to reset the entire lab.

```text
    Synthetic test chart               Journal state
┌─────────────────────────────┐
│      ■             ●        │    Step 1   confirmed → preview
│                             │    Step 2   late reply → empty
│    SYNTHETIC    /   A   B   │    Memory   camera permission unknown
└─────────────────────────────┘
```

The handheld lab emulates host state and message delivery. Its 10% reserve, independent virtual devices and selectable delay are test controls. They do not measure headset battery, network timing or Meta account behavior. The iPhone app uses actual DAT permission and session results. [See the side-by-side comparison](ios/DAT.md).

## Five uses

| Goal | Input | Result |
| --- | --- | --- |
| Keep a travel note private | One approved JPEG while writing | A draft preview to review or discard. No automatic journal write. |
| Resume a repair step | Change projects while a photo is in flight | Late and duplicate replies leave the new step intact. |
| Search an offline notebook | Spanish text from Memory | An on-device embedding with provider, model and dimensions, or an explicit unavailable result. |
| Reuse watch status across clients | A run status and a redacted widget summary | Swift model, badge and widget snapshot. Wear OS can import the Kotlin model types. |
| Read or export a whiteboard | A bounded BoardCore document | Validated geometry, editing history and SVG without an iPhone or glasses SDK. |

## Connect an editor

Load [web/bridge.js](web/bridge.js) before your application. Call `photo` from a user action, cancel when the editor changes and check the same draft again after decoding. This example runs in the lab console with Workbench selected and camera access granted. Confirm the request in the lab. Its only output is the media kind and source.

```js
const journal = window.WearablesBridge.create("workbench")
const shot = await journal.photo("step-7")
console.log(shot.kind, shot.source) // photo simulator
```

Production pages omit `simulator.js`. They can always offer a phone file picker when the host is unavailable. The adapter exposes no API that saves a journal entry, uploads an attachment or authorizes training.

## Architecture and privacy

```mermaid
flowchart LR
  A[One journal editor] -->|app + request + step| B[Web bridge v1]
  B -->|development only| S[Interactive simulator]
  B -->|local main frame| H[iPhone host]
  H -->|explicit grant and confirmation| D[Meta DAT camera]
  D --> H
  H -->|correlated result| B
  S -->|synthetic result| B
  B -->|live request only| A
  A -->|review and save| P[(App-owned local store)]
```

```mermaid
flowchart TD
  K[Root Swift package] --> W[AgentHubCore / WidgetModel / UI]
  K --> V[BoardCore]
  W -.-> A[Smart Agents Apple clients]
  T[WearModels.kt] -.-> G[Smart Agents Wear OS]
  V -.-> S[Spatial Whiteboard]
  I[Generated iOS project] --> M[Meta DAT 1.2.0]
```

Dashed edges show planned consumer migrations. The local rehearsals preserve package and protocol identities. The actual dependency needs a reachable commit and clean CI access before either consumer switches. [Source inventory and rollback](migration/README.md).

## Compatibility

| Component | Requirements |
| --- | --- |
| Web | A modern browser with secure UUIDs, promises, custom events and JPEG decoding. Use loopback or HTTPS for development. |
| SwiftPM | Swift 6, macOS 14+, iOS 17+, watchOS 10+ or visionOS 2+. The original nested package identities and deployment targets remain available. |
| Kotlin | Add `packages/wear-core/src/main/kotlin` to the Android consumer's main source set once. The kit contains data types only and no Gradle wrapper. |
| iPhone host | Xcode with iOS SDK, XcodeGen, iOS 17.2+, three fresh app HTML documents and a separate DAT download. See [the build guide](ios/README.md). |

The standalone Swift products do not resolve Meta DAT. A single clean macOS consumer exercises all four. An iPhone build still needs the SDK. No physical pairing, regional availability, system voice commands, display or background camera capability is assumed.

## Reproduce the checks

Python 3.11+, Git and Node 24+ run the same portable checks as [GitHub Actions](.github/workflows/checks.yml), with no npm or pip dependencies.

```sh
python3 -B -m unittest discover -s tests -v
python3 -B migration/migrate.py audit
node --test tests/bridge.test.cjs
```

On a Mac with Swift 6.4 and Command Line Tools, compile the request validator, build the packages and run the standalone consumer. Run `swift test` with full Xcode for the XCTest suites.

```sh
d="$(mktemp -d)"
swiftc ios/Sources/JournalRequest.swift tests/RequestChecks.swift -o "$d/requests"
"$d/requests"
swift build
swift build --package-path packages/apple-core
swift build --package-path packages/board-core
python3 -B tests/consumer.py
```

## Next milestones and limits

- **Native builds.** Compile all three schemes unsigned for generic iOS and the simulator. Compare the embedded HTML with each freshly built document. Verify the registration and permission flow using [Meta's own mocks](ios/DAT.md).
- **Field validation.** Pair each app separately on a supported iPhone. Check cancellation, disconnection, recovery, export and battery with synthetic inputs. Record device and firmware. Preserve manual phone capture as the fallback.
- **Shared packages.** Pin the reviewed commit, prove recursive checkout in each consumer's CI and compare the migrated apps against their current behavior before merging. Existing data and credentials stay with each consumer.

Read [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md) before sharing results. The source is available under [MIT](LICENSE) with [third-party notices](NOTICE.md). The external SDK and consumer applications retain their own terms.
