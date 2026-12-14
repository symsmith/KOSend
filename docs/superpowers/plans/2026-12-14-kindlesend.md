# KindleSend — plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal :** une app macOS native qui envoie des livres à KOReader par le Wi‑Fi en se faisant passer pour le serveur sans fil de Calibre.

**Architecture :** un paquet Swift. `KindleSendCore` contient tout le protocole sous forme pure (codec, machine à états, file de livres) plus une fine couche réseau (`CalibreServer`). `KindleSend` est l'app SwiftUI qui observe `AppModel`. Un script assemble le `.app`.

**Tech Stack :** Swift 6.2 (mode strict), SwiftUI, Network.framework (TCP), sockets BSD (UDP broadcast), CryptoKit (SHA‑1), Security (trousseau), Swift Testing.

**Spec :** `docs/superpowers/specs/2026-12-14-kindlesend-design.md`. La lire en entier avant toute tâche. La section « Le protocole » fait foi pour chaque valeur.

## Global Constraints

- macOS 14 minimum (`.macOS(.v14)`), `swift-tools-version: 6.2`, langage Swift 6.
- Aucune dépendance externe.
- Ports de découverte UDP, dans cet ordre : `54982, 48123, 39001, 44044, 59678`. Port TCP préféré : `9090`.
- Réponse de découverte : `calibre wireless device client (on <hôte>);0,<port TCP>`.
- Trame : longueur en octets UTF‑8, en chiffres ASCII, suivie du JSON `[opcode, objet]`.
- Opcodes : `OK=0`, `SET_CALIBRE_DEVICE_INFO=1`, `GET_DEVICE_INFORMATION=3`, `FREE_SPACE=5`, `SEND_BOOK=8`, `GET_INITIALIZATION_INFO=9`, `NOOP=12`, `DISPLAY_MESSAGE=17`, `ERROR=20`.
- `calibre_version` envoyé : `[8, 0, 0]`. `serverProtocolVersion` : `1`. `currentLibraryName` : `"KindleSend"`.
- NOOP de maintien : toutes les `60` s d'inactivité. Délai de réponse max : `15` s (sauf pendant l'envoi des octets d'un livre).
- Délai d'éjection à la fermeture de l'app : `2` s max.
- Caractères remplacés par `_` dans le nom envoyé : `/ \ : ? " * < > |` et les caractères de contrôle (U+0000–U+001F, U+007F).
- Interface en français. Contrôles SwiftUI natifs, SF Symbols, couleurs sémantiques (voir la spec, section « Interface »).
- Pas de commentaires dans le code sauf comportement non évident. Ne pas commiter : l'utilisateur commite lui-même.

## Review Focus

1. Un message JSON coupé entre deux lectures TCP, ou deux messages dans la même lecture : le décodeur rend exactement les bons messages (Tâche 1).
2. Le Kindle disparaît sans fermer la connexion puis se reconnecte : la nouvelle session remplace l'ancienne et le livre en cours repart (Tâches 5 et 6).
3. Un nom de fichier macOS avec `:` ou des accents : le nom envoyé est valide en FAT et la longueur de trame compte les octets, pas les caractères (Tâches 1 et 2).
4. L'utilisateur clique « Déconnecter » ou quitte l'app pendant l'envoi d'un livre : aucun NOOP n'est glissé dans les octets du livre (Tâche 5).
5. Fichier supprimé ou illisible entre le dépôt et l'envoi : le livre passe en échec avec une raison, la session continue (Tâche 6).

---

## Structure des fichiers

```
Package.swift
Sources/KindleSendCore/
  JSONValue.swift          valeur JSON Sendable + conversion Data
  Opcode.swift             enum Opcode: Int
  MessageCodec.swift       encode(Message) -> Data, FrameDecoder
  DiscoveryReply.swift     texte de la réponse UDP
  PasswordHash.swift       sha1_hex(motdepasse + challenge)
  BookFileName.swift       lpath nettoyé, titre, test d'extension
  OutgoingBook.swift       livre à envoyer (entrée de SessionMachine)
  SessionMachine.swift     machine à états pure
  BookQueue.swift          file affichée par l'UI (pure)
  UDPDiscoveryResponder.swift  socket BSD de découverte
  CalibreServer.swift      TCP + liaison SessionMachine
Sources/KindleSend/
  KindleSendApp.swift      scènes, commandes, AppDelegate
  AppModel.swift           @Observable, relie BookQueue et CalibreServer
  KeychainPasswordStore.swift
  ContentView.swift        liste, glisser-déposer, barre d'outils
  StatusHeader.swift       ligne d'état
  BookRow.swift            une ligne de la file
  SettingsView.swift       scène Réglages
Resources/Info.plist
scripts/build-app.sh
Tests/KindleSendCoreTests/
  MessageCodecTests.swift
  HelpersTests.swift
  SessionHandshakeTests.swift
  SessionSendingTests.swift
  SessionLifecycleTests.swift
  BookQueueTests.swift
  FakeKOReaderClient.swift
  CalibreServerTests.swift
README.md
.gitignore
```

---

### Task 1 : paquet, JSON et codec de trames

**Files :**
- Create : `Package.swift`, `.gitignore`, `Sources/KindleSendCore/JSONValue.swift`, `Sources/KindleSendCore/Opcode.swift`, `Sources/KindleSendCore/MessageCodec.swift`, `Sources/KindleSend/KindleSendApp.swift` (squelette `@main` vide pour que le paquet compile)
- Test : `Tests/KindleSendCoreTests/MessageCodecTests.swift`

**Interfaces :**
- Produces :
  - `public enum JSONValue: Sendable, Equatable, Codable` avec les cas `string(String)`, `int(Int)`, `double(Double)`, `bool(Bool)`, `array([JSONValue])`, `object([String: JSONValue])`, `null`. Conformance `ExpressibleByStringLiteral`, `ExpressibleByIntegerLiteral`, `ExpressibleByBooleanLiteral`, `ExpressibleByArrayLiteral`, `ExpressibleByDictionaryLiteral`. Accesseurs `var stringValue: String?`, `var intValue: Int?`, `var boolValue: Bool?`, `var arrayValue: [JSONValue]?`, `subscript(key: String) -> JSONValue?`.
  - `public typealias JSONObject = [String: JSONValue]`
  - `public enum Opcode: Int, Sendable` avec les opcodes des contraintes globales.
  - `public struct Message: Sendable, Equatable { public let opcode: Opcode; public let payload: JSONObject }`
  - `public enum MessageCodec { public static func encode(_ message: Message) -> Data }`
  - `public struct FrameDecoder: Sendable { public init(); public mutating func append(_ data: Data) throws -> [Message] }`
  - `public enum CodecError: Error, Equatable { case invalidLength, invalidJSON, unknownOpcode(Int) }`

- [ ] **Step 1 : créer `Package.swift`** avec les cibles `KindleSendCore` (library), `KindleSend` (executableTarget, dépend de Core), `KindleSendCoreTests` (testTarget). `.gitignore` : `.build/`, `build/`, `*.app`, `.swiftpm/`, `.DS_Store`.

- [ ] **Step 2 : écrire les tests qui échouent**

```swift
import Testing
import Foundation
@testable import KindleSendCore

@Test func encodePrefixesByteLength() throws {
    let data = MessageCodec.encode(Message(opcode: .ok, payload: [:]))
    #expect(String(decoding: data, as: UTF8.self) == "6[0,{}]")
}

@Test func encodeCountsUTF8Bytes() throws {
    let data = MessageCodec.encode(Message(opcode: .ok, payload: ["t": "é"]))
    let text = String(decoding: data, as: UTF8.self)
    let bracket = text.firstIndex(of: "[")!
    #expect(Int(text[..<bracket])! == data.count - text.utf8.distance(from: text.startIndex, to: bracket))
}

@Test func decodesMessageSplitAcrossReads() throws {
    var decoder = FrameDecoder()
    let full = Data("16[0, {\"a\": true}]".utf8)
    #expect(try decoder.append(full.prefix(5)).isEmpty)
    #expect(try decoder.append(full.dropFirst(5)) == [Message(opcode: .ok, payload: ["a": true])])
}

@Test func decodesTwoMessagesInOneRead() throws {
    var decoder = FrameDecoder()
    let messages = try decoder.append(Data("8[12, {}]12[0, {\"x\":1}]".utf8))
    #expect(messages.map(\.opcode) == [.noop, .ok])
}

@Test func roundTripsNestedPayload() throws {
    let message = Message(opcode: .sendBook, payload: ["metadata": ["authors": [], "title": "Dune"], "length": 42])
    var decoder = FrameDecoder()
    #expect(try decoder.append(MessageCodec.encode(message)) == [message])
}

@Test func rejectsUnknownOpcode() throws {
    var decoder = FrameDecoder()
    #expect(throws: CodecError.unknownOpcode(99)) { try decoder.append(Data("7[99,{}]".utf8)) }
}
```

- [ ] **Step 3 : lancer `swift test --filter MessageCodecTests`.** Attendu : échec de compilation (types absents).

- [ ] **Step 4 : implémenter.** `JSONValue` : `Codable` à la main (`singleValueContainer`). Tester `Bool` avant les nombres au décodage. `encode` : `JSONEncoder` avec `.sortedKeys`, préfixe `"\(data.count)"`. `FrameDecoder` : tampon `Data`. Chercher le premier `[`. Les octets avant doivent être des chiffres ASCII, sinon `invalidLength`. Attendre `longueur` octets à partir du `[`, décoder, boucler sur le reste.

- [ ] **Step 5 : lancer `swift test --filter MessageCodecTests`.** Attendu : 6 tests réussis.

---

### Task 2 : petites fonctions pures

**Files :**
- Create : `Sources/KindleSendCore/DiscoveryReply.swift`, `PasswordHash.swift`, `BookFileName.swift`, `OutgoingBook.swift`
- Test : `Tests/KindleSendCoreTests/HelpersTests.swift`

**Interfaces :**
- Produces :
  - `public enum DiscoveryReply { public static let ports: [UInt16] = [54982, 48123, 39001, 44044, 59678]; public static func text(hostname: String, tcpPort: UInt16) -> String }`
  - `public enum PasswordHash { public static func compute(password: String, challenge: String) -> String }` (hex minuscule)
  - `public enum BookFileName { public static func lpath(for fileName: String) -> String; public static func title(for fileName: String) -> String; public static func isAccepted(fileName: String, acceptedExtensions: [String]) -> Bool }`
  - `public struct OutgoingBook: Sendable, Equatable, Identifiable { public let id: UUID; public let url: URL; public let fileName: String; public let length: Int; public let lastModified: Date }`

- [ ] **Step 1 : écrire les tests qui échouent**

```swift
@Test func discoveryReplyMatchesKOReaderPattern() {
    #expect(DiscoveryReply.text(hostname: "mac", tcpPort: 9090) == "calibre wireless device client (on mac);0,9090")
}

@Test func passwordHashIsSHA1OfPasswordThenChallenge() {
    #expect(PasswordHash.compute(password: "abc", challenge: "") == "a9993e364706816aba3e25717850c26c9cd0d89d")
}

@Test func lpathReplacesFATForbiddenCharacters() {
    #expect(BookFileName.lpath(for: "a/b\\c:d?e\"f*g<h>i|j.epub") == "a_b_c_d_e_f_g_h_i_j.epub")
}

@Test func lpathKeepsAccentsAndStripsTrailingDotsAndSpaces() {
    #expect(BookFileName.lpath(for: "Élégie. .epub") == "Élégie. .epub")
    #expect(BookFileName.lpath(for: "Notes . ") == "Notes")
}

@Test func lpathReplacesControlCharacters() {
    #expect(BookFileName.lpath(for: "a\u{0}b\u{1F}c\u{7F}.txt") == "a_b_c_.txt")
}

@Test func titleDropsExtension() {
    #expect(BookFileName.title(for: "Fondation — Asimov.epub") == "Fondation — Asimov")
}

@Test func extensionCheckIgnoresCase() {
    #expect(BookFileName.isAccepted(fileName: "Dune.EPUB", acceptedExtensions: ["epub", "pdf"]))
    #expect(!BookFileName.isAccepted(fileName: "Notes.pages", acceptedExtensions: ["epub", "pdf"]))
    #expect(!BookFileName.isAccepted(fileName: "README", acceptedExtensions: ["epub"]))
}
```

- [ ] **Step 2 : lancer `swift test --filter HelpersTests`.** Attendu : échec de compilation.

- [ ] **Step 3 : implémenter.** SHA‑1 avec `Insecure.SHA1` de CryptoKit. `lpath` : remplacer d'abord, puis retirer les espaces et points de fin.

- [ ] **Step 4 : lancer `swift test --filter HelpersTests`.** Attendu : 7 tests réussis.

---

### Task 3 : SessionMachine — poignée de main

**Files :**
- Create : `Sources/KindleSendCore/SessionMachine.swift`
- Test : `Tests/KindleSendCoreTests/SessionHandshakeTests.swift`

**Interfaces :**
- Consumes : `Message`, `Opcode`, `JSONObject`, `PasswordHash`, `OutgoingBook`.
- Produces :

```swift
public struct SessionConfig: Sendable {
    public var password: String?
    public var libraryUUID: String
    public init(password: String?, libraryUUID: String)
}

public enum CloseReason: Sendable, Equatable {
    case invalidPassword, versionMismatch, clientLeft, ejected, timeout, protocolError, connectionLost, replaced
}

public enum SessionPhase: Sendable, Equatable {
    case handshaking
    case connected(deviceName: String)
    case closed(CloseReason)
}

public enum BookState: Sendable, Equatable { case waiting, sending, sent, failed(String) }

public enum SessionEvent: Sendable {
    case connected(challenge: String)
    case received(Message)
    case enqueue([OutgoingBook])
    case remove(UUID)
    case bookDataWritten(UUID)
    case bookUnreadable(UUID, String)
    case tick(TimeInterval)
    case disconnectRequested
    case connectionLost
    case replaced
}

public enum SessionCommand: Sendable, Equatable {
    case send(Message)
    case stream(bookID: UUID, url: URL, chunkSize: Int)
    case close
    case update(bookID: UUID, BookState)
}

public struct SessionMachine: Sendable {
    public init(config: SessionConfig)
    public private(set) var phase: SessionPhase
    public mutating func handle(_ event: SessionEvent) -> [SessionCommand]
}
```

États internes (privés) : `awaitingInitInfo`, `awaitingDeviceInfo`, `idle`, `awaitingSendBookReply(OutgoingBook)`, `streaming(OutgoingBook)`, `awaitingConfirmation(OutgoingBook)`, `awaitingKeepAlive`, `ejecting`, `closed`. `phase` en dérive.

- [ ] **Step 1 : écrire les tests qui échouent**

```swift
private func initInfoReply(versionOK: Bool = true, passwordHash: String = "") -> Message {
    Message(opcode: .ok, payload: [
        "versionOK": .bool(versionOK), "passwordHash": .string(passwordHash),
        "acceptedExtensions": ["epub", "pdf"], "maxBookContentPacketLen": 4096,
        "canSendOkToSendbook": true, "deviceName": "KOReader (Kindle)"
    ])
}

@Test func connectSendsInitializationInfo() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    let commands = machine.handle(.connected(challenge: "C"))
    guard case .send(let m) = commands.first else { Issue.record(); return }
    #expect(m.opcode == .getInitializationInfo)
    #expect(m.payload["serverProtocolVersion"] == 1)
    #expect(m.payload["passwordChallenge"] == "")
    #expect(m.payload["currentLibraryName"] == "KindleSend")
    #expect(m.payload["currentLibraryUUID"] == "LIB")
    #expect(m.payload["calibre_version"] == [8, 0, 0])
    #expect(m.payload["canSupportLpathChanges"] == true)
    #expect(machine.phase == .handshaking)
}

@Test func challengeIsSentOnlyWithPassword() {
    var machine = SessionMachine(config: SessionConfig(password: "pw", libraryUUID: "LIB"))
    guard case .send(let m) = machine.handle(.connected(challenge: "C")).first else { Issue.record(); return }
    #expect(m.payload["passwordChallenge"] == "C")
}

@Test func initReplyLeadsToDeviceInformationThenConnected() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.received(initInfoReply())) == [.send(Message(opcode: .getDeviceInformation, payload: [:]))])
    #expect(machine.handle(.received(Message(opcode: .ok, payload: [:]))).isEmpty)
    #expect(machine.phase == .connected(deviceName: "KOReader (Kindle)"))
}

@Test func wrongPasswordDisplaysMessageAndCloses() {
    var machine = SessionMachine(config: SessionConfig(password: "pw", libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    let commands = machine.handle(.received(initInfoReply(passwordHash: "bad")))
    #expect(commands == [.send(Message(opcode: .displayMessage, payload: ["messageKind": 1, "message": "Mot de passe invalide"])), .close])
    #expect(machine.phase == .closed(.invalidPassword))
}

@Test func rightPasswordIsAccepted() {
    var machine = SessionMachine(config: SessionConfig(password: "pw", libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    let hash = PasswordHash.compute(password: "pw", challenge: "C")
    #expect(machine.handle(.received(initInfoReply(passwordHash: hash))) == [.send(Message(opcode: .getDeviceInformation, payload: [:]))])
}

@Test func versionMismatchCloses() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.received(initInfoReply(versionOK: false))) == [.close])
    #expect(machine.phase == .closed(.versionMismatch))
}

@Test func clientNoopEndsSessionWithoutReply() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.received(Message(opcode: .noop, payload: [:]))) == [.close])
    #expect(machine.phase == .closed(.clientLeft))
}

@Test func unexpectedOpcodeIsProtocolError() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.received(Message(opcode: .sendBook, payload: [:]))) == [.close])
    #expect(machine.phase == .closed(.protocolError))
}
```

Ajouter dans le fichier de test une fonction `internal` (pas `private`) `connectedMachine(password: String? = nil, extensions: [JSONValue] = ["epub", "pdf"]) -> SessionMachine` qui joue la poignée de main complète. Les tâches 4 et 5 la réutilisent.

- [ ] **Step 2 : lancer `swift test --filter SessionHandshakeTests`.** Attendu : échec de compilation.

- [ ] **Step 3 : implémenter la poignée de main.** `validExtensions` envoyé : `["epub", "pdf", "mobi", "azw", "azw3", "cbz", "cbr", "djvu", "fb2", "txt", "html", "htm", "rtf", "docx", "chm", "pdb", "md", "xps"]`. Garder `acceptedExtensions` et `maxBookContentPacketLen` (défaut `4096`) reçus. `deviceName` par défaut : `"KOReader"`.

- [ ] **Step 4 : lancer `swift test --filter SessionHandshakeTests`.** Attendu : 8 tests réussis.

---

### Task 4 : SessionMachine — envoi des livres

**Files :**
- Modify : `Sources/KindleSendCore/SessionMachine.swift`
- Test : `Tests/KindleSendCoreTests/SessionSendingTests.swift`

**Interfaces :**
- Consumes : tout ce que produit la tâche 3, `BookFileName`.
- Produces : comportement seulement, pas de nouveau type public.

Règles : le serveur garde une liste `pending: [OutgoingBook]`. En `idle` avec un livre en attente, il prend le premier. Extension refusée → `.update(id, .failed("Format refusé par KOReader"))` et livre suivant. Sinon `.update(id, .sending)` puis `.send(SEND_BOOK)`. `OK` → `.stream(bookID:url:chunkSize:)`. `ERROR` → `.update(id, .failed(message))`, livre suivant. `.bookDataWritten` → `.send(NOOP {})`. `OK` de ce NOOP → `.update(id, .sent)`, livre suivant. Numérotation du lot : `totalBooks` = nombre de livres envoyables au départ du lot, augmenté si des livres arrivent pendant le lot. Le lot finit quand `pending` est vide.

- [ ] **Step 1 : écrire les tests qui échouent**

```swift
func book(_ name: String, length: Int = 10) -> OutgoingBook {
    OutgoingBook(id: UUID(), url: URL(fileURLWithPath: "/tmp/\(name)"), fileName: name, length: length, lastModified: Date(timeIntervalSince1970: 0))
}

@Test func sendBookPayloadMatchesSpec() {
    var machine = connectedMachine()
    let b = book("Dune: tome 1.epub", length: 123)
    let commands = machine.handle(.enqueue([b]))
    #expect(commands.first == .update(bookID: b.id, .sending))
    guard case .send(let m) = commands.last else { Issue.record(); return }
    #expect(m.opcode == .sendBook)
    #expect(m.payload["lpath"] == "Dune_ tome 1.epub")
    #expect(m.payload["length"] == 123)
    #expect(m.payload["thisBook"] == 0)
    #expect(m.payload["totalBooks"] == 1)
    #expect(m.payload["willStreamBooks"] == true)
    #expect(m.payload["willStreamBinary"] == true)
    #expect(m.payload["wantsSendOkToSendbook"] == true)
    #expect(m.payload["canSupportLpathChanges"] == true)
    #expect(m.payload["metadata"]?["title"] == "Dune: tome 1")
    #expect(m.payload["metadata"]?["authors"] == [])
    #expect(m.payload["metadata"]?["lpath"] == "Dune_ tome 1.epub")
    #expect(m.payload["metadata"]?["size"] == 123)
    #expect(m.payload["metadata"]?["uuid"] == .string(b.id.uuidString.lowercased()))
    #expect(m.payload["metadata"]?["last_modified"] == "1970-01-01T00:00:00Z")
}

@Test func okStreamsThenConfirmsWithNoop() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.received(Message(opcode: .ok, payload: [:]))) == [.stream(bookID: b.id, url: b.url, chunkSize: 4096)])
    #expect(machine.handle(.bookDataWritten(b.id)) == [.send(Message(opcode: .noop, payload: [:]))])
    #expect(machine.handle(.received(Message(opcode: .ok, payload: [:]))) == [.update(bookID: b.id, .sent)])
}

@Test func clientErrorFailsBookAndMovesOn() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    let commands = machine.handle(.received(Message(opcode: .error, payload: ["message": "No space left on device"])))
    #expect(commands.first == .update(bookID: a.id, .failed("No space left on device")))
    #expect(commands.contains(.update(bookID: b.id, .sending)))
}

@Test func refusedExtensionFailsWithoutSending() {
    var machine = connectedMachine()
    let notes = book("Notes.pages"), dune = book("Dune.epub")
    let commands = machine.handle(.enqueue([notes, dune]))
    #expect(commands.first == .update(bookID: notes.id, .failed("Format refusé par KOReader")))
    #expect(commands.contains(.update(bookID: dune.id, .sending)))
}

@Test func batchNumbersBooks() {
    var machine = connectedMachine()
    let books = [book("a.epub"), book("b.epub"), book("c.epub")]
    var commands = machine.handle(.enqueue(books))
    var seen: [JSONValue?] = []
    for b in books {
        if case .send(let m) = commands.last { seen.append(m.payload["thisBook"]); #expect(m.payload["totalBooks"] == 3) }
        _ = machine.handle(.received(Message(opcode: .ok, payload: [:])))
        _ = machine.handle(.bookDataWritten(b.id))
        commands = machine.handle(.received(Message(opcode: .ok, payload: [:])))
    }
    #expect(seen == [0, 1, 2])
}

@Test func booksQueuedDuringHandshakeWaitUntilConnected() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.enqueue([book("a.epub")])).isEmpty)
}

@Test func removedWaitingBookIsNotSent() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    _ = machine.handle(.remove(b.id))
    _ = machine.handle(.received(Message(opcode: .ok, payload: [:])))
    _ = machine.handle(.bookDataWritten(a.id))
    #expect(machine.handle(.received(Message(opcode: .ok, payload: [:]))) == [.update(bookID: a.id, .sent)])
}

@Test func unreadableFileFailsAndClosesSession() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    _ = machine.handle(.received(Message(opcode: .ok, payload: [:])))
    #expect(machine.handle(.bookUnreadable(a.id, "Fichier introuvable")) == [.update(bookID: a.id, .failed("Fichier introuvable")), .close])
    #expect(machine.phase == .closed(.protocolError))
}
```

`book(_:length:)` reste `internal` : la tâche 5 l'utilise aussi. Raison du dernier test : KOReader attend déjà `length` octets. La seule sortie sûre est de fermer. Le livre `b` reste en attente et partira à la session suivante.

- [ ] **Step 2 : lancer `swift test --filter SessionSendingTests`.** Attendu : échecs.

- [ ] **Step 3 : implémenter.** `last_modified` : `ISO8601DateFormatter` avec `.withInternetDateTime`, fuseau UTC.

- [ ] **Step 4 : lancer `swift test --filter SessionSendingTests`.** Attendu : 8 tests réussis. Relancer `SessionHandshakeTests` : toujours verts.

---

### Task 5 : SessionMachine — minuteries, déconnexion, perte

**Files :**
- Modify : `Sources/KindleSendCore/SessionMachine.swift`
- Test : `Tests/KindleSendCoreTests/SessionLifecycleTests.swift`

**Interfaces :**
- Consumes : tâches 3 et 4.
- Produces : comportement seulement.

Règles : `.tick(t)` met à jour l'horloge interne. En `idle`, si `t - dernierEnvoi >= 60` → `NOOP {}` et `awaitingKeepAlive`. Dans tout état qui attend une réponse (pas `streaming`), si `t - dernierEnvoi >= 15` → `.close`, `closed(.timeout)`, livre en vol → `.waiting`. `.disconnectRequested` : en `idle` → `NOOP {"ejecting": true}`, puis `OK` → `.close`, `closed(.ejected)`. En attente d'une réponse → éjection dès la réponse reçue (et ne pas démarrer de livre suivant). En `streaming` → `.close` tout de suite, livre → `.waiting`, `closed(.ejected)`. `.connectionLost` / `.replaced` → livre en vol → `.waiting`, `closed(.connectionLost)` / `closed(.replaced)`, pas de `.close` pour `.connectionLost`, `.close` pour `.replaced`. Après `closed`, tout événement rend `[]`.

- [ ] **Step 1 : écrire les tests qui échouent**

```swift
@Test func keepAliveAfterSixtySecondsIdle() {
    var machine = connectedMachine()
    #expect(machine.handle(.tick(59)).isEmpty)
    #expect(machine.handle(.tick(60)) == [.send(Message(opcode: .noop, payload: [:]))])
    #expect(machine.handle(.received(Message(opcode: .ok, payload: [:]))).isEmpty)
}

@Test func missingReplyAfterFifteenSecondsCloses() {
    var machine = connectedMachine()
    _ = machine.handle(.tick(60))
    #expect(machine.handle(.tick(74)).isEmpty)
    #expect(machine.handle(.tick(75)) == [.close])
    #expect(machine.phase == .closed(.timeout))
}

@Test func noKeepAliveWhileStreaming() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(Message(opcode: .ok, payload: [:])))
    #expect(machine.handle(.tick(500)).isEmpty)
}

@Test func disconnectWhenIdleEjects() {
    var machine = connectedMachine()
    #expect(machine.handle(.disconnectRequested) == [.send(Message(opcode: .noop, payload: ["ejecting": true]))])
    #expect(machine.handle(.received(Message(opcode: .ok, payload: [:]))) == [.close])
    #expect(machine.phase == .closed(.ejected))
}

@Test func disconnectWhileAwaitingReplyEjectsAfterReply() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    _ = machine.handle(.received(Message(opcode: .ok, payload: [:])))
    _ = machine.handle(.bookDataWritten(a.id))
    #expect(machine.handle(.disconnectRequested).isEmpty)
    #expect(machine.handle(.received(Message(opcode: .ok, payload: [:]))) == [.update(bookID: a.id, .sent), .send(Message(opcode: .noop, payload: ["ejecting": true]))])
}

@Test func disconnectWhileStreamingClosesAndRequeues() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(Message(opcode: .ok, payload: [:])))
    #expect(machine.handle(.disconnectRequested) == [.update(bookID: b.id, .waiting), .close])
}

@Test func connectionLostRequeuesInFlightBook() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.connectionLost) == [.update(bookID: b.id, .waiting)])
    #expect(machine.phase == .closed(.connectionLost))
}

@Test func replacedRequeuesAndCloses() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.replaced) == [.update(bookID: b.id, .waiting), .close])
}

@Test func closedMachineIgnoresEvents() {
    var machine = connectedMachine()
    _ = machine.handle(.connectionLost)
    #expect(machine.handle(.tick(1000)).isEmpty)
    #expect(machine.handle(.enqueue([book("a.epub")])).isEmpty)
}
```

- [ ] **Step 2 : lancer `swift test --filter SessionLifecycleTests`.** Attendu : échecs.

- [ ] **Step 3 : implémenter.**

- [ ] **Step 4 : lancer `swift test`.** Attendu : tous les tests réussis.

---

### Task 6 : CalibreServer, découverte UDP et test d'intégration

**Files :**
- Create : `Sources/KindleSendCore/UDPDiscoveryResponder.swift`, `Sources/KindleSendCore/CalibreServer.swift`
- Test : `Tests/KindleSendCoreTests/FakeKOReaderClient.swift`, `Tests/KindleSendCoreTests/CalibreServerTests.swift`

**Interfaces :**
- Consumes : `SessionMachine` et ses types, `DiscoveryReply`, `MessageCodec`, `FrameDecoder`, `OutgoingBook`, `BookState`, `SessionPhase`.
- Produces :

```swift
public struct ServerConfiguration: Sendable {
    public var preferredTCPPort: UInt16
    public var discoveryPorts: [UInt16]
    public var hostname: String
    public var libraryUUID: String
    public static let standard: ServerConfiguration
}

public enum ServerEvent: Sendable, Equatable {
    case listening(tcpPort: UInt16, discoveryPort: UInt16?, conflict: Bool)
    case failedToListen(String)
    case phase(SessionPhase)
    case book(UUID, BookState)
    case progress(UUID, Double)
}

@MainActor
public final class CalibreServer {
    public init(configuration: ServerConfiguration, onEvent: @escaping @MainActor (ServerEvent) -> Void)
    public func start()
    public func setPassword(_ password: String?)
    public func enqueue(_ books: [OutgoingBook])
    public func remove(_ id: UUID)
    public func disconnect()
    public func shutdown() async
}

final class UDPDiscoveryResponder: @unchecked Sendable {
    init?(ports: [UInt16], reply: @escaping @Sendable () -> String)
    let boundPort: UInt16
    func stop()
}
```

`ServerConfiguration.standard` : port `9090`, `DiscoveryReply.ports`, `ProcessInfo.processInfo.hostName`, UUID de bibliothèque fixe stocké dans `UserDefaults` (créé au premier lancement).

Comportement :
- `start()` : `NWListener` TCP sur le port préféré, sinon `.any`. Pas de `allowLocalEndpointReuse`. `UDPDiscoveryResponder` : socket `AF_INET`/`SOCK_DGRAM`, `bind` sur le premier port libre de la liste, lecture via `DispatchSourceRead` sur une file dédiée, `sendto` de la réponse à l'expéditeur. `conflict` vaut vrai si le port TCP n'est pas le préféré ou si le port UDP obtenu n'est pas le premier de la liste.
- Nouvelle connexion TCP : l'ancienne machine reçoit `.replaced`. Une nouvelle `SessionMachine` reçoit `.connected(challenge:)` (date ISO 8601 du moment). Émettre `.phase(.handshaking)`. La file non envoyée est gardée par le serveur dans `waiting: [OutgoingBook]` et redonnée à chaque nouvelle machine par `.enqueue`.
- Exécuter les commandes : `.send` → `connection.send`. `.stream` → lire le fichier par blocs de `chunkSize` avec `FileHandle`, envoyer bloc après bloc (le bloc suivant part dans la complétion du précédent), émettre `.progress` au plus toutes les 5 %. Fin → `.bookDataWritten`. Erreur de lecture → `.bookUnreadable(id, "Fichier illisible")`. `.close` → `connection.cancel()`. `.update` → mettre à jour `waiting` (`.sent` / `.failed` retirent le livre) et émettre `.book`.
- Minuterie `Timer` d'une seconde → `.tick(secondes depuis le début de la session)`.
- État de connexion `.failed` / `.cancelled` non demandé → `.connectionLost`.
- `shutdown()` : `disconnect()` puis attendre la fin de session, 2 s max, puis tout arrêter.

- [ ] **Step 1 : écrire le faux client** dans `FakeKOReaderClient.swift`. Il reproduit `wireless.lua` récent : envoie `hello` en UDP à `127.0.0.1:<port>` depuis un port libre, lit la réponse, extrait le dernier nombre, ouvre le TCP, répond `OK` à `GET_INITIALIZATION_INFO` (avec `acceptedExtensions: ["epub"]`, `maxBookContentPacketLen: 4096`, `versionOK: true`), `OK` à `GET_DEVICE_INFORMATION`, `OK` à `NOOP` (et se ferme si `ejecting`), et pour `SEND_BOOK` : `ERROR {"message": "Invalid file name"}` si `lpath` commence par `bad`, sinon `OK` puis lecture de `length` octets bruts. API : `func discover(port: UInt16) async throws -> UInt16`, `func connect(port: UInt16) async throws`, `func run() async throws`, `var receivedFiles: [String: Data]`, `func dropWithoutClosing()`.

- [ ] **Step 2 : écrire les tests qui échouent**

```swift
@Test(.timeLimit(.minutes(1))) @MainActor
func sendsBookToFakeKOReader() async throws {
    let fixture = try ServerFixture()
    let url = try fixture.writeFile("Dune.epub", bytes: 50_000)
    fixture.server.enqueue([fixture.outgoing(url)])
    let client = FakeKOReaderClient()
    let port = try await client.discover(port: fixture.discoveryPort)
    try await client.connect(port: port)
    try await fixture.waitFor(.book(fixture.lastID, .sent))
    #expect(client.receivedFiles["Dune.epub"] == (try Data(contentsOf: url)))
}

@Test(.timeLimit(.minutes(1))) @MainActor
func clientErrorMarksBookFailed() async throws {
    let fixture = try ServerFixture()
    let url = try fixture.writeFile("bad.epub", bytes: 10)
    fixture.server.enqueue([fixture.outgoing(url)])
    let client = FakeKOReaderClient()
    try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
    try await fixture.waitFor(.book(fixture.lastID, .failed("Invalid file name")))
}

@Test(.timeLimit(.minutes(1))) @MainActor
func reconnectionReplacesSilentSession() async throws {
    let fixture = try ServerFixture()
    let first = FakeKOReaderClient()
    let port = try await first.discover(port: fixture.discoveryPort)
    try await first.connect(port: port)
    try await fixture.waitForConnected()
    first.dropWithoutClosing()
    let url = try fixture.writeFile("Later.epub", bytes: 1_000)
    fixture.server.enqueue([fixture.outgoing(url)])
    let second = FakeKOReaderClient()
    try await second.connect(port: port)
    try await fixture.waitFor(.book(fixture.lastID, .sent))
    #expect(second.receivedFiles["Later.epub"]?.count == 1_000)
}

@Test(.timeLimit(.minutes(1))) @MainActor
func missingFileFailsAndKeepsServerUsable() async throws {
    let fixture = try ServerFixture()
    let url = try fixture.writeFile("Gone.epub", bytes: 10)
    fixture.server.enqueue([fixture.outgoing(url)])
    try FileManager.default.removeItem(at: url)
    let client = FakeKOReaderClient()
    try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
    try await fixture.waitFor(.book(fixture.lastID, .failed("Fichier illisible")))
}
```

`ServerFixture` (dans `CalibreServerTests.swift`) : configuration avec `preferredTCPPort: 0` et un port UDP de test libre (choisi en liant une socket temporaire), dossier temporaire, journal des `ServerEvent`, `waitFor(_:)` qui attend un événement avec une limite de 10 s.

- [ ] **Step 3 : lancer `swift test --filter CalibreServerTests`.** Attendu : échecs.

- [ ] **Step 4 : implémenter `UDPDiscoveryResponder` puis `CalibreServer`.**

- [ ] **Step 5 : lancer `swift test`.** Attendu : tous les tests réussis. Si le pare-feu macOS demande une autorisation, la noter dans le rapport.

---

### Task 7 : BookQueue et AppModel

**Files :**
- Create : `Sources/KindleSendCore/BookQueue.swift`, `Sources/KindleSend/AppModel.swift`, `Sources/KindleSend/KeychainPasswordStore.swift`
- Test : `Tests/KindleSendCoreTests/BookQueueTests.swift`

**Interfaces :**
- Consumes : `OutgoingBook`, `BookState`, `CalibreServer`, `ServerEvent`, `SessionPhase`.
- Produces :

```swift
public struct QueueItem: Sendable, Equatable, Identifiable {
    public let book: OutgoingBook
    public var state: BookState
    public var progress: Double
    public var id: UUID { book.id }
}

public struct BookQueue: Sendable, Equatable {
    public init()
    public private(set) var items: [QueueItem]
    public mutating func add(_ books: [OutgoingBook])
    public mutating func apply(_ id: UUID, _ state: BookState)
    public mutating func setProgress(_ id: UUID, _ value: Double)
    @discardableResult public mutating func remove(_ id: UUID) -> Bool
    public mutating func clearSent()
    public var pendingCount: Int
    public var hasSent: Bool
}

@MainActor @Observable
final class AppModel {
    var queue: BookQueue
    var phase: SessionPhase?
    var listening: (tcpPort: UInt16, conflict: Bool)?
    var listenError: String?
    var addressText: String
    func start()
    func add(urls: [URL])
    func remove(_ id: UUID)
    func clearSent()
    func disconnect()
    func shutdown() async
    var password: String { get set }
}

struct KeychainPasswordStore {
    func read() -> String?
    func write(_ password: String?)
}
```

Règles de `BookQueue` : `remove` refuse un livre en `.sending` (rend `false`). `pendingCount` = `waiting` + `sending`. `apply(.sending)` remet `progress` à 0, `apply(.sent)` le met à 1.

`AppModel` : `add(urls:)` lit taille et date via `resourceValues`, ignore les dossiers, crée `OutgoingBook`, met à jour `queue`, appelle `server.enqueue`. Il met la pastille du Dock (`NSApp.dockTile.badgeLabel`) à `pendingCount`, ou `nil` à zéro. Le mot de passe est lu une fois au lancement et passé au serveur. Il est relu et repassé seulement quand l'utilisateur le change. `addressText` : première IPv4 non loopback d'une interface active (`getifaddrs`) + `:` + port TCP.

- [ ] **Step 1 : écrire les tests qui échouent**

```swift
private func outgoing(_ name: String) -> OutgoingBook {
    OutgoingBook(id: UUID(), url: URL(fileURLWithPath: "/tmp/\(name)"), fileName: name, length: 1, lastModified: .now)
}

@Test func pendingCountsWaitingAndSending() {
    var queue = BookQueue()
    let a = outgoing("a.epub"), b = outgoing("b.epub"), c = outgoing("c.epub")
    queue.add([a, b, c])
    queue.apply(a.id, .sending)
    queue.apply(b.id, .sent)
    #expect(queue.pendingCount == 2)
}

@Test func cannotRemoveSendingBook() {
    var queue = BookQueue()
    let a = outgoing("a.epub")
    queue.add([a])
    queue.apply(a.id, .sending)
    #expect(queue.remove(a.id) == false)
    #expect(queue.items.count == 1)
}

@Test func clearSentKeepsOthers() {
    var queue = BookQueue()
    let a = outgoing("a.epub"), b = outgoing("b.epub")
    queue.add([a, b])
    queue.apply(a.id, .sent)
    queue.clearSent()
    #expect(queue.items.map(\.id) == [b.id])
}

@Test func progressResetsOnSendingAndCompletesOnSent() {
    var queue = BookQueue()
    let a = outgoing("a.epub")
    queue.add([a])
    queue.setProgress(a.id, 0.5)
    queue.apply(a.id, .sending)
    #expect(queue.items[0].progress == 0)
    queue.apply(a.id, .sent)
    #expect(queue.items[0].progress == 1)
}
```

- [ ] **Step 2 : lancer `swift test --filter BookQueueTests`.** Attendu : échec de compilation.

- [ ] **Step 3 : implémenter `BookQueue`, puis `KeychainPasswordStore` (`kSecClassGenericPassword`, service `KindleSend`, compte `calibre-wireless`), puis `AppModel`.**

- [ ] **Step 4 : lancer `swift test` puis `swift build`.** Attendu : tests verts, build sans avertissement.

---

### Task 8 : interface SwiftUI

**Files :**
- Modify : `Sources/KindleSend/KindleSendApp.swift`
- Create : `Sources/KindleSend/ContentView.swift`, `StatusHeader.swift`, `BookRow.swift`, `SettingsView.swift`

**Interfaces :**
- Consumes : `AppModel` (tâche 7).
- Produces : l'app.

Exigences (spec, section « Interface ») :
- `KindleSendApp` : scène `Window("KindleSend", id: "main")` avec `defaultSize(width: 460, height: 520)` et taille min `420 × 360`. Scène `Settings { SettingsView() }`. `.commands` : remplacer `.newItem` par « Ajouter des livres… » (⌘O). `@NSApplicationDelegateAdaptor` : `application(_:open:)` → `model.add(urls:)` (dépôt sur l'icône du Dock et « Ouvrir avec »). `applicationShouldTerminate` → `.terminateLater`, puis `await model.shutdown()`, puis `reply(toApplicationShouldTerminate: true)`. `applicationShouldTerminateAfterLastWindowClosed` → `true`.
- `ContentView` : `StatusHeader` en haut, puis `List(selection:)` des `QueueItem`, ou `ContentUnavailableView("Aucun livre", systemImage: "books.vertical", description: Text("Glisse des livres ici, ou utilise ⌘O."))` si la file est vide. Toute la vue accepte `.dropDestination(for: URL.self)` avec un contour `accentColor` pendant le survol. `.fileImporter(allowsMultipleSelection: true)`. `.onDeleteCommand` retire la sélection. `.navigationSubtitle` : texte d'état court. Barre d'outils : `Button("Ajouter des livres…", systemImage: "plus")`, `Button("Vider les envoyés", systemImage: "checkmark.circle")` désactivé sans livre envoyé, `Button("Déconnecter", systemImage: "eject")` visible seulement si connecté.
- `StatusHeader` : pastille colorée + titre + sous-titre, textes exacts :
  - attente : « En attente du Kindle » / « Dans KOReader : Calibre › Connect. Adresse manuelle : `<addressText>` »
  - poignée de main : « Connexion… »
  - connecté : « Kindle connecté » / nom de l'appareil
  - conflit : « Port déjà utilisé » / « Calibre semble ouvert sur ce Mac avec sa connexion sans fil. Ferme-la, puis relance KindleSend. »
  - mauvais mot de passe (dernière session fermée par `.invalidPassword`) : « Mot de passe refusé » / « Le mot de passe du Kindle ne correspond pas à celui des Réglages. »
  - écoute impossible : « Impossible d'écouter le réseau » / message d'erreur
  - `.accessibilityElement(children: .combine)`.
- `BookRow` : icône SF Symbol selon l'extension (`book.closed` par défaut, `doc.richtext` pour pdf, `photo.on.rectangle` pour cbz/cbr), nom, puis état : « En attente » (secondaire), `ProgressView(value:)` de 90 pt + pourcentage, « Envoyé » avec `checkmark.circle.fill` vert, raison d'échec avec `xmark.octagon.fill` rouge. `.contextMenu` : « Retirer de la file » (désactivé si envoi en cours), « Afficher dans le Finder » (`NSWorkspace.shared.activateFileViewerSelecting`). Libellé d'accessibilité : « <nom>, <état> ».
- `SettingsView` : `Form` avec `SecureField("Mot de passe", text:)`, et une note : « Le même mot de passe que dans KOReader › Calibre › Wireless settings. Laisse vide si tu n'en utilises pas. » Taille `400 × 140`.

- [ ] **Step 1 : implémenter les vues.**
- [ ] **Step 2 : lancer `swift build`.** Attendu : aucun avertissement.
- [ ] **Step 3 : lancer `swift run KindleSend`.** Vérifier à l'œil : fenêtre, état « En attente du Kindle », dépôt d'un fichier, ⌘O, ⌘,, mode sombre (Réglages Système). Fermer l'app.

---

### Task 9 : bundle `.app` et README

**Files :**
- Create : `Resources/Info.plist`, `scripts/build-app.sh`, `README.md`

Exigences :
- `Info.plist` : `CFBundleIdentifier` `local.kindlesend.KindleSend`, `CFBundleName` `KindleSend`, `CFBundleExecutable` `KindleSend`, `CFBundlePackageType` `APPL`, `CFBundleShortVersionString` `0.1.0`, `CFBundleVersion` `1`, `LSMinimumSystemVersion` `14.0`, `NSPrincipalClass` `NSApplication`, `NSLocalNetworkUsageDescription` « KindleSend reçoit la connexion de KOReader sur ton réseau local pour envoyer tes livres. », `CFBundleDocumentTypes` : un type « Livre » avec `LSItemContentTypes` `["public.data"]`, `CFBundleTypeRole` `Viewer`, `LSHandlerRank` `Alternate`.
- `scripts/build-app.sh` : `set -euo pipefail`, `swift build -c release`, crée `build/KindleSend.app/Contents/{MacOS,Resources}`, copie l'exécutable et `Info.plist`, `codesign --force --sign - build/KindleSend.app`. Affiche le chemin final.
- `README.md` (français) : ce que fait l'app, prérequis (KOReader avec le plugin Calibre, même réseau), build (`scripts/build-app.sh`), utilisation (glisser, puis `Calibre › Connect` dans KOReader), limites (Calibre ouvert sur le Mac en même temps, KOReader ancien), tests (`swift test`).

- [ ] **Step 1 : écrire les trois fichiers, `chmod +x scripts/build-app.sh`.**
- [ ] **Step 2 : lancer `scripts/build-app.sh`.** Attendu : `build/KindleSend.app` créé, signature ad hoc OK (`codesign -v build/KindleSend.app` sans sortie).
- [ ] **Step 3 : lancer `open build/KindleSend.app`.** Attendu : la fenêtre s'ouvre. macOS peut demander l'accès au réseau local : accepter.
- [ ] **Step 4 : lancer `swift test`.** Attendu : tous les tests réussis.

Les tests manuels sur le vrai Kindle (spec, section « Tests ») sont pour l'utilisateur.
