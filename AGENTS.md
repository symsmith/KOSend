# AGENTS.md

KOSend is a macOS app (Swift 6, SwiftUI) that impersonates Calibre's wireless server so KOReader on an e-reader can receive books over Wi‑Fi.

Read `docs/superpowers/specs/2026-12-14-kosend-design.md` before touching the protocol: it is the source of truth for message order, timeouts and payloads. The real client it mirrors is KOReader's `plugins/calibre.koplugin/wireless.lua`; Calibre's `src/calibre/devices/smart_device_app/driver.py` is the server reference. Reimplement from them, never copy (GPL/AGPL).

## Architecture

- `Sources/KOSendCore` holds everything testable. `SessionMachine` is pure: events in, commands out, no I/O, no clock (time arrives as `.tick`). Put new protocol behaviour there, with tests.
- `CalibreServer` is the only impure layer: Network.framework TCP on the main actor, plus `UDPDiscoveryResponder` on a BSD socket. Its `waiting` list is the source of truth for unsent books across sessions.
- `Sources/KOSend` is a thin SwiftUI shell over `AppModel`.

## Protocol gotchas

- KOReader waits 5 s for the first message, then only 1 s between handshake messages: send `GET_DEVICE_INFORMATION` straight after the init reply, and keep slow work (Keychain, disk) off that path.
- Between `SEND_BOOK` and the last byte of the file the stream is raw: send nothing else, keep-alive included.
- Any `NOOP` from the client means it is leaving; KOReader only ever answers requests with `OK` or `ERROR`.
- `NWConnection.cancel()` drops data still queued: send the final message, cancel in its completion.
- Never enable port reuse (`SO_REUSEPORT`, `allowLocalEndpointReuse`): a second server on 54982 must show up as a conflict.

## Strings and localization

English is the base language and every English string is its own localization key. In Core, wrap user-facing text in `String(localized:)`; in SwiftUI, use string literals. Interpolate `String` values only (`\(String(port))`) so keys stay `%@`. Add every new key to `Resources/fr.lproj/Localizable.strings`. Tests assert the English text.

Say "e-reader" in the UI and docs; "Kindle" appears only to describe compatibility (trademark).

## Working rules

- `swift test` before every commit; CI (`.github/workflows/ci.yml`) runs the same on `macos-26`. Integration tests talk to a fake KOReader over loopback: wait on events, never on fixed sleeps.
- Zero compiler warnings. Comments only for non-obvious behaviour.
- `scripts/build-app.sh` builds the universal, ad-hoc signed `build/KOSend.app`. Each new signature makes macOS ask for Local Network access again.
- The icon is drawn in code: edit `scripts/make-icon.swift`, regenerate `Resources/AppIcon.icns`, commit both.
- Release: push a `v*` tag; CI tests, builds, zips and publishes the GitHub release.
