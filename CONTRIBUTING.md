# Contributing

Start from an isolated checkout. Run the portable checks in the README and `git diff --check`. Include a failing example for a changed behavior. Use only synthetic fixtures. Do not commit generated projects, personal paths, photos, exports, credentials, developer teams or provisioning data.

- Change the web adapter once. Test rejected and out-of-order replies, then update each consumer's vendored copy and MIT notice. Compare all copies byte for byte and rebuild the three standalone pages.
- Preserve the exact Swift and Kotlin extraction recorded in `migration/origins.json`. If an upstream file changes, compare it with the original and the kit, audit rights, refresh both patches and rehearse applying and reversing both variants. A new hash by itself is insufficient.
- For native changes run the Swift consumer, XCTest and the unsigned builds in the iOS guide where supported. Report the SDK versions and whether the result came from a simulation or device.
- A public consumer must be able to fetch its pinned submodule in a clean clone and CI. A local sibling link is for rehearsal only. Keep the consumer's storage and CI restrictions in force.

A useful review describes the change, impact on older data and permissions, reproducible tests, known gaps and rollback. Never attach a real journal to a report.
