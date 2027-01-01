# Security and privacy

The current preview receives fixes on the active development branch. There is no supported production release yet.

## Reporting a problem

Use the repository's private vulnerability reporting option under **Security** if the owner has enabled it. Otherwise ask the maintainer to arrange a private channel using a minimal public issue with no technical details. Never upload real notes, photos, voice clips, keychain entries, team identifiers, API credentials or provisioning profiles. Include a synthetic reproduction, platform, SDK and commit, affected boundary, expected behavior and observed behavior in the private report.

## Trust boundaries

- Load the adapter in a trusted, bundled main document. App, origin, request, context and deadlines correlate asynchronous events. They cannot authenticate untrusted scripts already running inside the page. A file URL alone is insufficient. The iOS host checks the packaged file path, view, main frame and resource digest.
- The development simulator can fabricate events. Keep it out of production HTML. Never trust a simulator result as evidence of a real capture, permission grant or device state.
- Start captures only on request. Cancel work on navigation, hidden documents or context changes. Recheck context after asynchronous decoding and require a separate user action to save.
- Each iPhone target has a different bundle, callback scheme and app store. No shared keychain group, clipboard transport or server is required. Only Memory declares a microphone purpose and may request local sentence vectors. The glasses camera workflow does not request audio.
- A JPEG or exported JSON can contain sensitive data. The host checks a bounded, app-specific JSON header before offering the share sheet. User-saved copies remain outside its control. Erasing app data cannot erase those files.
- Keep generated projects, journal pages and signing assets out of version control. Review the external SDK terms before resolving the iOS dependency. The checks and lab require no device credentials.
