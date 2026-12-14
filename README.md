<p align="center"><img src="docs/images/icon.png" width="128" alt="KOSend icon"></p>

# KOSend

[![CI](https://github.com/symsmith/KOSend/actions/workflows/ci.yml/badge.svg)](https://github.com/symsmith/KOSend/actions/workflows/ci.yml)

A macOS app that sends books over Wi‑Fi to [KOReader](https://koreader.rocks) on an e-reader (Kindle, Kobo, PocketBook…). It acts as Calibre's wireless server: KOReader connects to it with its Calibre plugin and receives the books you drop into the window. Files are sent as they are, without conversion.

The interface is in English, with a French localization.

<p align="center"><img src="docs/images/screenshot.png" width="460" alt="KOSend window with books sent, one rejected, one sending and one waiting"></p>

## Requirements

- macOS 14 or later.
- KOReader with the Calibre plugin on the e-reader.
- The Mac and the e-reader on the same network.

## Installation

Download `KOSend-vX.Y.Z.zip` from the [Releases](https://github.com/symsmith/KOSend/releases) page, unzip it, and move `KOSend.app` to `Applications`.

The app is ad-hoc signed, not signed with an Apple developer account. On first launch, macOS blocks it: open System Settings › Privacy & Security, then click "Open Anyway". macOS also asks for local network access: allow it, otherwise the e-reader cannot find the app by itself.

## Usage

1. Open KOSend and drop one or more books into the window (or press ⌘O).
2. In KOReader: main menu › `Calibre › Connect`. KOReader finds the app on the network and receives the books. If `Connect` is greyed out, enable `Calibre › Wireless settings › Enable wireless client`.

If the e-reader cannot find the app, enter the address shown in KOSend in `Calibre › Wireless settings › Server address`, and check in System Settings › Privacy & Security › Local Network that KOSend is allowed.

Password: if you set one, it must be the same on both sides. In KOSend: Settings (⌘,). In KOReader: `Calibre › Wireless settings › Set password`.

## Limitations

- Do not run Calibre's own wireless connection on the same Mac at the same time: the two servers conflict.
- Older KOReader versions may not report a rejected book correctly.

## Development

Requirements: Xcode 26 (Swift 6.2 or later).

```sh
swift test
```

```sh
scripts/build-app.sh
```

The script builds `build/KOSend.app` (universal arm64 + x86_64 binary, ad-hoc signed). The icon is generated with `swift scripts/make-icon.swift Resources/AppIcon.icns`. French strings live in `Resources/fr.lproj`.

To publish a version, push a `v*` tag. CI runs the tests, builds the app and creates the GitHub release with the zip.

```sh
git tag v0.1.0
git push origin v0.1.0
```

## License and trademarks

Code under the MIT license (see `LICENSE`).

KOSend is not affiliated with Amazon, Calibre or KOReader. Kindle is a trademark of Amazon.com, Inc. or its affiliates. The names Kindle, Kobo, PocketBook, Calibre and KOReader are used only to describe compatibility.
