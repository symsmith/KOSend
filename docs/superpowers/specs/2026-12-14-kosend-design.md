# KOSend — design

Date: 2026-12-14

## Intent

Send a book from the Mac to an e-reader (e.g. Kindle) running KOReader, over Wi‑Fi, in one gesture.

Today the user does this with Calibre ("Connect to a smart device app") and KOReader's `Calibre › Connect` menu. It works, but the flow is heavy: open Calibre, add the book to the library, start the wireless connection, then send. The user needs no other Calibre feature.

KOSend replaces Calibre for this single use. On the e-reader side, nothing changes: KOReader believes it is talking to Calibre.

## Goals

- Drag one or more files onto the app (window or Dock icon), and they land in KOReader's reception folder.
- No configuration on the e-reader beyond what already exists for Calibre.
- If the e-reader is not connected when the book is dropped, the book waits in a queue. It leaves as soon as KOReader connects.
- Show the state clearly: e-reader connected or not, book waiting, in progress, sent, failed (with the reason).

## Non-goals

- Library, catalog, search, metadata editing.
- Format conversion. The file is sent as is.
- Fetching books from the e-reader, deleting books on the e-reader, collections.
- Several e-readers connected at the same time.
- App Store distribution, sandbox, notarization.
- Bonjour discovery (KOReader does not use it).

## Anti-goals

- Going through Amazon ("Send to Kindle"): Amazon converts EPUBs to a format that KOReader reads poorly.
- Modifying the content of the sent file.
- Requiring an extra step on the e-reader compared to the current Calibre flow.

## Constraints

- macOS 14 (Sonoma) or later. Xcode 26, Swift 6.2, strict concurrency mode.
- Calibre's "smart device app" protocol has no official documentation. The references are the source code of Calibre (`src/calibre/devices/smart_device_app/driver.py`, GPL) and of KOReader (`plugins/calibre.koplugin/wireless.lua` and `metadata.lua`, AGPL). The protocol is reimplemented from reading them. No code is copied.
- If Calibre is also running on the Mac with its wireless connection active, the two apps fight over the ports. Calibre does not crash: it takes the first free discovery port. KOReader stops at the first reply, so the app that holds `54982` wins. The app considers there is a conflict if it does not get `54982`, or if `9090` is taken. It displays it. It does not enable port reuse (`SO_REUSEPORT` / `allowLocalEndpointReuse`).
- Targeted KOReader version: a recent one (2025 or later), the one that returns `ERROR` when it refuses a book. *Author's choice.* On an older version, a book refused by the e-reader (no space left, invalid name) may appear as "Sent" in the app, because KOReader replies `OK` then discards the bytes.

## Approaches considered

1. **Impersonate Calibre (chosen).** The app implements the server side of Calibre's wireless protocol. KOReader keeps its `Calibre › Connect` menu. Advantage: no change on the e-reader, the book lands in the folder that is already configured. Cost: undocumented protocol, to be rebuilt from the source code.
2. **SSH.** KOReader has an SSH server. The app copies with `scp`. Advantage: standard protocol, simple code. Cost: the SSH server must be started on the e-reader every time and a key must be managed. More steps per send, which goes against the intent.
3. **OPDS catalog served by the Mac.** Rejected: the e-reader is the one that fetches the book. The app sends nothing.

The user chose approach 1.

## The protocol (what the app must do)

Roles: the Mac app is the **server**. KOReader is the **client**. Once the TCP connection is open, the server sends the requests and the client answers.

### Discovery (UDP)

- The app listens on UDP on the first free port among `54982, 48123, 39001, 44044, 59678` (same order as Calibre).
- KOReader broadcasts the datagram `hello` on each of these ports, from its port `8134`.
- The app replies to the sender: `calibre wireless device client (on <hostname>);<content port>,<TCP port>`.
  KOReader reads the **last** number as the TCP port. The content port is not used: send `0`.
- KOReader also allows entering the address by hand. The app therefore displays its IP address and its TCP port.

### Connection (TCP)

- The app listens on TCP on `9090`. If that port is taken, it takes a free port. The actual port goes into the discovery reply.
- One session at a time. A new connection **replaces** the current session: the old socket is closed, the book in progress goes back to waiting. *Author's choice.* Reason: the e-reader often disappears without cleanly closing the connection (sleep, Wi‑Fi drop). Refusing the new connection would block the queue for long minutes.

### Message format

- Each JSON message is preceded by its length in bytes, as ASCII digits: `34[0, {"key0":value, ...}]`.
- The JSON is an array `[opcode, object]`.
- Useful opcodes: `OK=0`, `SET_CALIBRE_DEVICE_INFO=1`, `GET_DEVICE_INFORMATION=3`, `FREE_SPACE=5`, `SEND_BOOK=8`, `GET_INITIALIZATION_INFO=9`, `NOOP=12`, `DISPLAY_MESSAGE=17`, `ERROR=20`.
- While a book is being sent, the stream switches to raw binary for exactly `length` bytes, then goes back to JSON.
- The decoder must handle a message split across several reads and several messages in a single read.

### Session flow

1. The server sends `GET_INITIALIZATION_INFO` with: `serverProtocolVersion: 1`, `validExtensions`, `passwordChallenge` (empty string without a password), `currentLibraryName: "KOSend"`, `currentLibraryUUID` (fixed UUID specific to the app), `calibre_version` (array of three integers, at least `[4, 18, 0]` so that KOReader answers with `ERROR` on refusal), `canSupportLpathChanges: true`.
2. The client answers `OK` with its info: `versionOK`, `passwordHash`, `acceptedExtensions`, `maxBookContentPacketLen`, `canSendOkToSendbook`, `deviceName`, etc. The server keeps these values.
   - If `versionOK` is false: close.
   - If a password is set and `passwordHash` is not `sha1_hex(password + challenge)`: send `DISPLAY_MESSAGE` with `messageKind: 1`, then close. KOReader then displays "invalid password".
3. The server sends `GET_DEVICE_INFORMATION`. The client answers `OK`.
4. KOReader timeouts: it waits for the first message for up to 5 seconds, then **only 1 second** for the next one. Each received message restarts the wait. So `GET_DEVICE_INFORMATION` (or the password `DISPLAY_MESSAGE`) must leave less than one second after the reply to `GET_INITIALIZATION_INFO`. The password is read from the keychain when the app launches and when it changes, never during the handshake (a keychain authorization prompt would break the timeout).
5. Session open. The server sends `NOOP {}` every 60 seconds. KOReader drops the session after 5 minutes without a message. If the `OK` to a `NOOP` does not arrive within 15 seconds, the session is considered dead and closed. *Author's choice.* Exception: the `NOOP` that confirms a book (step 6) waits 15 seconds plus 1 second per 256 KiB of the book (`15 + length / 262144`). The last chunk leaves the app as soon as it enters the local send buffer, and KOReader still rewrites its `.metadata.calibre` after the last byte: on a large file or a slow e-reader, 15 seconds are not enough.
6. For each book in the queue: send `SEND_BOOK`, wait for `OK` (or `ERROR`), then send the file's bytes in chunks of `maxBookContentPacketLen`. KOReader does not send a `BOOK_DONE`. After the last byte, the server sends a `NOOP {}`. The book is marked "Sent" when the `OK` to that `NOOP` comes back: KOReader reads in order, so it has read the whole file. *Author's choice.*
7. Disconnection: send `NOOP {"ejecting": true}`, wait for `OK`, close. The app does this on "Disconnect" **and when it quits**. KOReader does not react to a plain TCP close on the server side.

Sequencing rules:

- Only one request in flight at a time. The server sends nothing else while it waits for a reply. Each received `OK` is attached to the request in flight, never guessed.
- No `NOOP` between `SEND_BOOK` and the last byte of the file: KOReader would take the `NOOP` for book bytes. The NOOP timer is suspended during a send.
- Unsolicited client message: when KOReader disconnects by itself (menu, sleep, network loss, idle timeout, handshake failure), it sends an unsolicited `NOOP {}`. KOReader never answers a server request with `NOOP` (it answers `OK` or `ERROR`). So any received `NOOP` ends the session, without a reply.
- "Disconnect" while waiting for a reply: the eject leaves as soon as the reply arrives. During the sending of a book's bytes: the connection is closed immediately and the book goes back to waiting.

`SET_CALIBRE_DEVICE_INFO`, `FREE_SPACE` and `GET_BOOK_COUNT` are not needed to send a book. The builder adds them only if testing on a real e-reader shows that KOReader needs them.

### Contents of `SEND_BOOK`

```json
{
  "lpath": "My book.epub",
  "length": 123456,
  "metadata": {
    "title": "My book",
    "authors": [],
    "uuid": "<random UUID>",
    "lpath": "My book.epub",
    "size": 123456,
    "last_modified": "<ISO 8601 date>"
  },
  "thisBook": 0,
  "totalBooks": 1,
  "willStreamBooks": true,
  "willStreamBinary": true,
  "wantsSendOkToSendbook": true,
  "canSupportLpathChanges": true
}
```

- `lpath`: file name only, no folder. The Kindle's storage is FAT: the characters `/ \ : ? " * < > |` and control characters are replaced by `_`. Trailing spaces and dots are removed. KOReader refuses any absolute path or one containing `..`. *Author's choice.* Consequence: two files whose names differ only by these characters overwrite the same file on the e-reader.
- `metadata` must be an object, otherwise KOReader refuses. The title comes from the file name without its extension. KOReader reads the real title from the file for its own display. This metadata is only used for its local Calibre index (`.metadata.calibre`).
- `thisBook` / `totalBooks` describe the current batch. KOReader displays them ("Received file 1/3").
- A file with the same name on the e-reader is overwritten. This is Calibre's behavior too.
- If the extension is not in the client's `acceptedExtensions` (case-insensitive comparison), the book fails without being sent.

## The application

### Interface

A single window:

```
┌──────────────────────────────────────────────┐
│ ● E-reader connected — KOReader (Kindle PW5) │
│   [Disconnect]                               │
├──────────────────────────────────────────────┤
│                                              │
│     Drop books here                          │
│     or [Choose Files…]                       │
│                                              │
├──────────────────────────────────────────────┤
│ Dune.epub            ✓ Sent                  │
│ Foundation.epub      ▓▓▓▓▓░░░ 62 %           │
│ Hyperion.pdf         Waiting                 │
│ Notes.docx           ✗ Format rejected       │
│                              [Clear Sent]    │
└──────────────────────────────────────────────┘
```

The clickable mockup is in `prototype/ui.html`. The app follows Apple's Human Interface Guidelines for macOS (user request):

- Native SwiftUI controls only, system font, semantic colors, SF Symbols. Dark mode and increased contrast without specific code.
- A single window (`Window`, not `WindowGroup`), with a unified toolbar: "Add Books…" (`plus`), "Clear Sent", "Disconnect" (`eject`). The connection state is also the window's subtitle.
- The whole window accepts drag and drop, with a highlight while hovering. Empty queue: `ContentUnavailableView` inviting the user to drop books.
- Native list with selection. Delete key (Edit › Delete menu) to remove a waiting book. Context menu: "Remove from Queue", "Show in Finder".
- File menu › "Add Books…" (⌘O). Settings are a standard `Settings` scene (⌘,), not a sheet.
- Dock icon badge: number of waiting books.
- Accessibility labels on the state and the progress (VoiceOver).
- Interface in English, with a French localization.

Behavior:

- Without an e-reader: the status line says "Waiting for the e-reader — in KOReader, open Calibre › Connect" and shows the `IP:port` address for manual entry.
- If a port is taken, a warning is added under the status line, which keeps the connection state and the manual address. `9090` taken: the warning gives the port actually used. `54982` taken (Calibre open on the Mac): KOReader may find Calibre instead of KOSend, the warning suggests closing its wireless connection or entering the address by hand. Once the e-reader is connected, the manual address and the warnings disappear.
- Possible inputs: drop on the window, drop on the Dock icon, "Open With" in the Finder, picker button.
- Settings (standard `Settings` scene): optional password, stored in the macOS keychain.
- The queue lives in memory only. It is lost when the app quits.

### Architecture

Swift package with three targets:

- `KOSendCore` (library, no UI):
  - `MessageCodec`: encodes a message as `length + JSON`, decodes a byte stream incrementally. Pure.
  - `Opcode`, types of incoming and outgoing messages. Pure.
  - `DiscoveryReply`: builds the UDP reply from the hostname and the TCP port. Pure.
  - `PasswordHash`: `sha1_hex(password + challenge)`. Pure.
  - `SessionMachine`: pure state machine. It receives events (connection opened, message received, book added, NOOP timer, disconnection requested) and returns commands (send this message, send these bytes, close, change a book's state). No input/output inside.
  - `CalibreServer`: the network layer (Network.framework, or BSD sockets if UDP broadcast requires it). It links the sockets to `SessionMachine`. It is the only non-pure part.
- `KOSend` (SwiftUI executable): window, queue, settings. It observes the state published by `CalibreServer`.
- `KOSendCoreTests` (Swift Testing).

The script `scripts/build-app.sh` builds in release and assembles `KOSend.app`: `Info.plist` (accepted document types, `NSLocalNetworkUsageDescription`), ad hoc signature. The package also opens directly in Xcode.

### Tests

- Unit tests on everything pure: codec (split messages, concatenated messages, multi-byte UTF‑8 in the length), discovery reply, password hash, `lpath` sanitization, each `SessionMachine` transition (handshake, wrong password, false `versionOK`, sending a batch, client `ERROR`, refused extension, NOOP, NOOP without reply within 15 s, unsolicited client NOOP, no NOOP during a send, new connection replacing the old one, eject when the app closes).
- Integration: a fake KOReader client written in the tests. It behaves like the recent version of `wireless.lua`: it sends `hello` over UDP, reads the port, connects over TCP, answers the requests, receives a book, returns `ERROR` on a refused name. The test starts the real `CalibreServer` locally and checks that the received bytes are identical to the file. A second test cuts the client without a clean close, reconnects, and checks that the waiting book leaves.
- Manual, on the real e-reader:
  1. Launch the app. In KOReader: `Calibre › Connect`. Check that the app displays "E-reader connected".
  2. Drop an EPUB. Check that it appears in KOReader's reception folder and that it opens.
  3. Drop three files at once. Check the message "Received file 3/3".
  4. Drop a book before connecting the e-reader. Connect. Check that the book leaves on its own.
  5. Stay connected for 6 minutes doing nothing. Check that the session holds.
  6. Set a different password in the app and in KOReader. Check the message "invalid password".
  7. Open Calibre with its wireless connection on the Mac. Check the port conflict message.
  8. Put the e-reader to sleep during a session, wake it up, redo `Calibre › Connect`. Check that the new session starts without waiting.
  9. Quit the app during a session. Check that KOReader displays "Disconnected by calibre".

## Left to the builder

- Network.framework or BSD sockets for the UDP broadcast and the reply to the sender.
- The detail of the Swift types and of `SessionMachine`'s internal API.
- The exact form of the error messages in the interface.
- The app icon.
