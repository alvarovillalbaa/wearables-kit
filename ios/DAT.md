# Meta DAT compatibility review

Reviewed on 1 January 2027 against Meta's [current changelog](https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/CHANGELOG.md). Its newest documented entry was 1.2.0, dated 17 December 2026. The kit keeps that exact version. The [tagged source](https://github.com/meta/meta-wearables-dat-ios/tree/e632f79513909cfd4e250f050fbccf0bf6392ea1) exposes separate Core and Camera binary targets. The [Core](https://github.com/meta/meta-wearables-dat-ios/blob/1.2.0/MWDATCore.xcframework/ios-arm64/MWDATCore.framework/Modules/MWDATCore.swiftmodule/arm64-apple-ios.swiftinterface) and [Camera](https://github.com/meta/meta-wearables-dat-ios/blob/1.2.0/MWDATCamera.xcframework/ios-arm64/MWDATCamera.framework/Modules/MWDATCamera.swiftmodule/arm64-apple-ios.swiftinterface) interfaces target iOS 17.2 and were emitted by Swift 6.4. They include simulator variants. This is a source comparison. No SDK call or physical compatibility claim follows from it.

## Minimum setup

- **Offline lab.** A modern browser suffices. The web implementation uses no DAT library. Python 3.11+ can serve the lab if the browser blocks local files.
- **Core packages.** macOS with a Swift 6 toolchain and SDK can build the root and nested products. Full Xcode supplies XCTest on this Mac. The watchOS and visionOS SDKs are separate platform checks. The two Kotlin types need a Kotlin compiler and JDK to compile. Android Studio, a Wear OS emulator and Gradle are unnecessary for a source-only review.
- **iPhone.** Meta's [setup guide](https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/plugins/mwdat-ios/skills/getting-started/SKILL.md) lists Xcode 26.4+, Swift 6.3+ and iOS 17.2+. Prefer a full Xcode that ships Swift 6.4 to match these interfaces. Install XcodeGen locally, the iOS SDK and the exact DAT package when approved. A generic unsigned device build needs neither a simulator runtime nor signing credentials. Launching a simulator requires its own compatible runtime.
- **Physical validation.** Verify the exact glasses model, firmware, developer mode, Meta AI account and country before field use. No specific regional support or physical behavior was established.

Use a shell-local developer directory to avoid changing other projects. Skip the export if the correct Xcode is already active. The test scripts use isolated build directories and never provision a device.

```sh
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
xcodebuild -version
xcodebuild -showsdks
xcrun simctl list devices available
xcodegen --version
python3 -B ios/check.py
python3 -B ios/check.py --simulator
```

## Actual integration and simulation boundary

| Concern | Current iPhone implementation | Web lab |
| --- | --- | --- |
| [Registration and permissions](https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/plugins/mwdat-ios/skills/permissions-registration/SKILL.md) | Explicit Meta AI handoff, per-target return scheme, registration state from DAT, camera grant checked again before each photo. Development app ID 0, optional analytics disabled. | Independent in-memory registration and camera approvals per virtual app. Tokens expire and become invalid across disconnects. No Meta account. |
| [Camera](https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/plugins/mwdat-ios/skills/camera-streaming/SKILL.md) | Starts one session, attaches one camera after start, requests a JPEG while streaming and releases both. Uses Local Network, Bonjour and hotspot configuration. No DAT audio, standalone experimental photo or Wi-Fi Aware integration. | A geometric test image from a canvas. A separate local file picker bypasses the simulated camera. |
| [Session lifetime](https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/plugins/mwdat-ios/skills/session-lifecycle/SKILL.md) | One pending operation. Backgrounding, interruption, cancellation and authorization loss end capture. Another attempt requires another tap. The native confirmation and operation have separate 30 s and 35 s budgets. | Manual disconnection, reconnection, rejection, cancellation, delayed responses and stale replay. A shared 75 s bridge deadline bounds the request. |
| Power | Core exposes optional battery data and typed session failures. DAT can reject streaming for battery, thermal or power reasons. The host surfaces failures and tears down the session. It neither polls the battery nor estimates remaining shots. | An illustrative 10% reserve blocks or interrupts a simulated shot. Unknown battery permits a request. No measured drain or claimed hardware threshold. |
| Isolation | Separate bundle identifiers, callback schemes and default WebKit stores. Exact packaged document, main frame and request validation. Account-specific behavior needs device checks. | Separate sessions and rendered draft reset on app changes. Concurrent operations across independent hosts test message routing only. |

Meta also supplies [MockDeviceKit](https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/plugins/mwdat-ios/skills/mockdevice-testing/SKILL.md). Its SDK-specific lifecycle and networking requirements need a compatible Xcode environment. Our JavaScript lab does not run that SDK. A future native mock run should record registration, denial, permission recovery, backgrounding and disconnection separately from physical device behavior.

## Validation order

1. Build each scheme without signing, first for generic iOS, then for the simulator SDK where installed. Confirm the HTML digest in each app. Keep device launches and build reports separate.
2. On one authorized test iPhone, register only one app and deny its camera permission once. Open the other apps and check that no draft, grant or registration state was copied.
3. Grant access, cancel a photo, then take another. Interrupt the connection, reconnect and check for a stale delivery. Export only a synthetic test entry.
4. Record firmware, model, region, duration and starting and ending battery if available. Report missing readings as unavailable. Carry a phone-only fallback.
