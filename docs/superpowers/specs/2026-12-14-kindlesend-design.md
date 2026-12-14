# KindleSend — design

Date : 2026-12-14

## Intention

Envoyer un livre du Mac vers un Kindle qui fait tourner KOReader, par le Wi‑Fi, en un geste.

Aujourd'hui l'utilisateur fait cet envoi avec Calibre (« Connexion à un appareil intelligent ») et le menu `Calibre › Connect` de KOReader. Ça marche, mais le flux est lourd : il faut ouvrir Calibre, ajouter le livre à la bibliothèque, démarrer la connexion sans fil, puis envoyer. L'utilisateur n'a besoin d'aucune autre fonction de Calibre.

KindleSend remplace Calibre pour ce seul usage. Côté Kindle, rien ne change : KOReader croit parler à Calibre.

## Objectifs

- Glisser un ou plusieurs fichiers sur l'app (fenêtre ou icône du Dock), et ils arrivent dans le dossier de réception de KOReader.
- Aucune configuration sur le Kindle en plus de celle qui existe déjà pour Calibre.
- Si le Kindle n'est pas connecté au moment du dépôt, le livre attend dans une file. Il part dès que KOReader se connecte.
- Voir clairement l'état : Kindle connecté ou non, livre en attente, en cours, envoyé, en échec (avec la raison).

## Non-objectifs

- Bibliothèque, catalogue, recherche, édition de métadonnées.
- Conversion de format. Le fichier part tel quel.
- Récupérer des livres du Kindle, supprimer des livres sur le Kindle, collections.
- Plusieurs Kindle connectés en même temps.
- Distribution App Store, sandbox, notarisation.
- Découverte Bonjour (KOReader ne l'utilise pas).

## Anti-objectifs

- Passer par Amazon (« Send to Kindle ») : Amazon convertit les EPUB dans un format que KOReader lit mal.
- Modifier le contenu du fichier envoyé.
- Exiger une étape en plus côté Kindle par rapport au flux Calibre actuel.

## Contraintes

- macOS 14 (Sonoma) ou plus récent. Xcode 26, Swift 6.2, mode de concurrence strict.
- Le protocole « smart device app » de Calibre n'a pas de documentation officielle. Les références sont le code source de Calibre (`src/calibre/devices/smart_device_app/driver.py`, GPL) et de KOReader (`plugins/calibre.koplugin/wireless.lua` et `metadata.lua`, AGPL). On réimplémente le protocole à partir de ces lectures. On ne copie pas de code.
- Si Calibre tourne aussi sur le Mac avec sa connexion sans fil active, les deux apps se disputent les ports. Calibre ne plante pas : il prend le premier port de découverte libre. KOReader s'arrête à la première réponse, donc l'app qui tient `54982` gagne. L'app considère qu'il y a conflit si elle n'obtient pas `54982`, ou si `9090` est pris. Elle l'affiche. Elle n'active pas la réutilisation de port (`SO_REUSEPORT` / `allowLocalEndpointReuse`).
- Version de KOReader visée : une version récente (2025 ou plus), celle qui renvoie `ERROR` quand elle refuse un livre. *Choix du rédacteur.* Sur une version plus ancienne, un livre refusé par le Kindle (plus de place, nom invalide) peut apparaître « Envoyé » dans l'app, car KOReader répond `OK` puis jette les octets.

## Approches considérées

1. **Se faire passer pour Calibre (retenue).** L'app implémente le côté serveur du protocole sans fil de Calibre. KOReader garde son menu `Calibre › Connect`. Avantage : aucun changement côté Kindle, le livre arrive dans le dossier déjà configuré. Coût : protocole non documenté, à reconstruire depuis le code source.
2. **SSH.** KOReader a un serveur SSH. L'app copie avec `scp`. Avantage : protocole standard, code simple. Coût : il faut démarrer le serveur SSH sur le Kindle à chaque fois et gérer une clé. Plus d'étapes par envoi, ce qui va contre l'intention.
3. **Catalogue OPDS servi par le Mac.** Écartée : c'est le Kindle qui va chercher le livre. L'app n'envoie rien.

L'utilisateur a choisi l'approche 1.

## Le protocole (ce que l'app doit faire)

Rôles : l'app Mac est le **serveur**. KOReader est le **client**. Une fois la connexion TCP ouverte, c'est le serveur qui envoie les requêtes, et le client répond.

### Découverte (UDP)

- L'app écoute en UDP sur le premier port libre parmi `54982, 48123, 39001, 44044, 59678` (même ordre que Calibre).
- KOReader envoie le datagramme `hello` en broadcast sur chacun de ces ports, depuis son port `8134`.
- L'app répond à l'expéditeur : `calibre wireless device client (on <nom d'hôte>);<port contenu>,<port TCP>`.
  KOReader lit le **dernier** nombre comme port TCP. Le port contenu n'est pas utilisé : envoyer `0`.
- KOReader permet aussi de saisir l'adresse à la main. L'app affiche donc son adresse IP et son port TCP.

### Connexion (TCP)

- L'app écoute en TCP sur `9090`. Si ce port est pris, elle prend un port libre. Le port réel part dans la réponse de découverte.
- Une seule session à la fois. Une nouvelle connexion **remplace** la session en cours : l'ancienne socket est fermée, le livre en cours repasse en attente. *Choix du rédacteur.* Raison : le Kindle disparaît souvent sans fermer proprement la connexion (veille, coupure Wi‑Fi). Refuser la nouvelle connexion bloquerait la file pendant de longues minutes.

### Format des messages

- Chaque message JSON est précédé de sa longueur en octets, en chiffres ASCII : `34[0, {"key0":value, ...}]`.
- Le JSON est un tableau `[opcode, objet]`.
- Opcodes utiles : `OK=0`, `SET_CALIBRE_DEVICE_INFO=1`, `GET_DEVICE_INFORMATION=3`, `FREE_SPACE=5`, `SEND_BOOK=8`, `GET_INITIALIZATION_INFO=9`, `NOOP=12`, `DISPLAY_MESSAGE=17`, `ERROR=20`.
- Pendant l'envoi d'un livre, le flux passe en binaire brut pour exactement `length` octets, puis revient en JSON.
- Le décodeur doit gérer un message coupé sur plusieurs lectures et plusieurs messages dans une même lecture.

### Déroulé d'une session

1. Le serveur envoie `GET_INITIALIZATION_INFO` avec : `serverProtocolVersion: 1`, `validExtensions`, `passwordChallenge` (chaîne vide sans mot de passe), `currentLibraryName: "KindleSend"`, `currentLibraryUUID` (UUID fixe propre à l'app), `calibre_version` (tableau de trois entiers, au moins `[4, 18, 0]` pour que KOReader réponde par `ERROR` en cas de refus), `canSupportLpathChanges: true`.
2. Le client répond `OK` avec ses infos : `versionOK`, `passwordHash`, `acceptedExtensions`, `maxBookContentPacketLen`, `canSendOkToSendbook`, `deviceName`, etc. Le serveur garde ces valeurs.
   - Si `versionOK` est faux : fermer.
   - Si un mot de passe est défini et que `passwordHash` ne vaut pas `sha1_hex(motdepasse + challenge)` : envoyer `DISPLAY_MESSAGE` avec `messageKind: 1`, puis fermer. KOReader affiche alors « invalid password ».
3. Le serveur envoie `GET_DEVICE_INFORMATION`. Le client répond `OK`.
4. Délais de KOReader : il attend le premier message jusqu'à 5 secondes, puis **1 seconde seulement** pour le suivant. Chaque message reçu relance l'attente. Donc `GET_DEVICE_INFORMATION` (ou le `DISPLAY_MESSAGE` de mot de passe) doit partir moins d'une seconde après la réponse à `GET_INITIALIZATION_INFO`. Le mot de passe est lu dans le trousseau au lancement de l'app et quand il change, jamais pendant la poignée de main (une demande d'autorisation du trousseau casserait le délai).
5. Session ouverte. Le serveur envoie `NOOP {}` toutes les 60 secondes. KOReader coupe la session après 5 minutes sans message. Si le `OK` d'un `NOOP` n'arrive pas en 15 secondes, la session est considérée morte et fermée. *Choix du rédacteur.* Exception : le `NOOP` qui confirme un livre (étape 6) attend 15 secondes plus 1 seconde par 256 Kio du livre (`15 + length / 262144`). Le dernier morceau quitte l'app dès qu'il entre dans le tampon d'envoi local, et KOReader réécrit encore son `.metadata.calibre` après le dernier octet : sur un gros fichier ou un Kindle lent, 15 secondes ne suffisent pas.
6. Pour chaque livre de la file : envoyer `SEND_BOOK`, attendre `OK` (ou `ERROR`), puis envoyer les octets du fichier par morceaux de `maxBookContentPacketLen`. KOReader n'envoie pas de `BOOK_DONE`. Après le dernier octet, le serveur envoie un `NOOP {}`. Le livre est marqué « Envoyé » quand le `OK` de ce `NOOP` revient : KOReader lit dans l'ordre, donc il a lu tout le fichier. *Choix du rédacteur.*
7. Déconnexion : envoyer `NOOP {"ejecting": true}`, attendre `OK`, fermer. L'app le fait sur « Déconnecter » **et quand elle quitte**. KOReader ne réagit pas à une simple fermeture TCP côté serveur.

Règles de séquencement :

- Une seule requête en vol à la fois. Le serveur n'envoie rien d'autre tant qu'il attend une réponse. Chaque `OK` reçu est rattaché à la requête en vol, jamais deviné.
- Aucun `NOOP` entre `SEND_BOOK` et le dernier octet du fichier : KOReader prendrait le `NOOP` pour des octets du livre. La minuterie NOOP est suspendue pendant un envoi.
- Message spontané du client : quand KOReader se déconnecte de lui-même (menu, veille, perte réseau, délai d'inactivité, échec de poignée de main), il envoie un `NOOP {}` non sollicité. KOReader ne répond jamais par `NOOP` à une requête du serveur (il répond `OK` ou `ERROR`). Donc tout `NOOP` reçu termine la session, sans réponse.
- « Déconnecter » pendant une attente de réponse : l'éjection part dès que la réponse arrive. Pendant l'envoi des octets d'un livre : la connexion est fermée tout de suite et le livre repasse en attente.

`SET_CALIBRE_DEVICE_INFO`, `FREE_SPACE` et `GET_BOOK_COUNT` ne sont pas nécessaires pour envoyer un livre. Le constructeur les ajoute seulement si le test sur un vrai Kindle montre que KOReader en a besoin.

### Contenu de `SEND_BOOK`

```json
{
  "lpath": "Mon livre.epub",
  "length": 123456,
  "metadata": {
    "title": "Mon livre",
    "authors": [],
    "uuid": "<UUID aléatoire>",
    "lpath": "Mon livre.epub",
    "size": 123456,
    "last_modified": "<date ISO 8601>"
  },
  "thisBook": 0,
  "totalBooks": 1,
  "willStreamBooks": true,
  "willStreamBinary": true,
  "wantsSendOkToSendbook": true,
  "canSupportLpathChanges": true
}
```

- `lpath` : nom du fichier seul, sans dossier. Le stockage du Kindle est en FAT : les caractères `/ \ : ? " * < > |` et les caractères de contrôle sont remplacés par `_`. Les espaces et points en fin de nom sont retirés. KOReader refuse tout chemin absolu ou avec `..`. *Choix du rédacteur.* Conséquence : deux fichiers dont les noms ne diffèrent que par ces caractères écrasent le même fichier sur le Kindle.
- `metadata` doit être un objet, sinon KOReader refuse. Le titre vient du nom de fichier sans extension. KOReader lit le vrai titre dans le fichier pour son propre affichage. Ces métadonnées servent seulement à son index Calibre local (`.metadata.calibre`).
- `thisBook` / `totalBooks` décrivent le lot en cours. KOReader les affiche (« Received file 1/3 »).
- Un fichier de même nom sur le Kindle est écrasé. C'est le comportement de Calibre aussi.
- Si l'extension n'est pas dans `acceptedExtensions` du client (comparaison sans tenir compte de la casse), le livre passe en échec sans être envoyé.

## L'application

### Interface

Une seule fenêtre :

```
┌──────────────────────────────────────────┐
│ ● Kindle connecté — KOReader (Kindle PW5)│
│   [Déconnecter]                          │
├──────────────────────────────────────────┤
│                                          │
│     Glisse des livres ici                │
│     ou [Choisir des fichiers…]           │
│                                          │
├──────────────────────────────────────────┤
│ Dune.epub            ✓ Envoyé            │
│ Fondation.epub       ▓▓▓▓▓░░░ 62 %       │
│ Hyperion.pdf         En attente          │
│ Notes.docx           ✗ Format refusé     │
│                       [Vider les envoyés]│
└──────────────────────────────────────────┘
```

La maquette cliquable est dans `prototype/ui.html`. L'app suit les Human Interface Guidelines d'Apple pour macOS (demande de l'utilisateur) :

- Contrôles SwiftUI natifs uniquement, police système, couleurs sémantiques, SF Symbols. Mode sombre et contraste élevé sans code spécifique.
- Une seule fenêtre (`Window`, pas `WindowGroup`), avec barre d'outils unifiée : « Ajouter des livres… » (`plus`), « Vider les envoyés », « Déconnecter » (`eject`). L'état de connexion est aussi le sous-titre de la fenêtre.
- Toute la fenêtre accepte le glisser-déposer, avec un surlignage pendant le survol. File vide : `ContentUnavailableView` qui invite à glisser des livres.
- Liste native avec sélection. Touche Suppr (menu Édition › Supprimer) pour retirer un livre en attente. Menu contextuel : « Retirer de la file », « Afficher dans le Finder ».
- Menu Fichier › « Ajouter des livres… » (⌘O). Les réglages sont une scène `Settings` standard (⌘,), pas une feuille.
- Pastille sur l'icône du Dock : nombre de livres en attente.
- Libellés d'accessibilité sur l'état et la progression (VoiceOver).
- Interface en français.

Comportement :

- Sans Kindle : la ligne d'état dit « En attente du Kindle — dans KOReader, ouvre Calibre › Connect » et affiche l'adresse `IP:port` pour une saisie manuelle.
- Si un port est pris, un avertissement s'ajoute sous la ligne d'état, qui garde l'état de connexion et l'adresse manuelle. `9090` pris : l'avertissement donne le port réellement utilisé. `54982` pris (Calibre ouvert sur le Mac) : KOReader risque de trouver Calibre à la place de KindleSend, l'avertissement propose de fermer sa connexion sans fil ou de saisir l'adresse à la main. Une fois le Kindle connecté, l'adresse manuelle et les avertissements disparaissent.
- Entrées possibles : glisser sur la fenêtre, glisser sur l'icône du Dock, « Ouvrir avec » dans le Finder, bouton de sélection.
- Réglages (scène `Settings` standard) : mot de passe optionnel, stocké dans le trousseau macOS.
- La file vit en mémoire seulement. Elle est perdue si l'app quitte.

### Architecture

Paquet Swift avec trois cibles :

- `KindleSendCore` (bibliothèque, sans UI) :
  - `MessageCodec` : encode un message en `longueur + JSON`, décode un flux d'octets de façon incrémentale. Pur.
  - `Opcode`, types des messages entrants et sortants. Purs.
  - `DiscoveryReply` : construit la réponse UDP à partir du nom d'hôte et du port TCP. Pur.
  - `PasswordHash` : `sha1_hex(motdepasse + challenge)`. Pur.
  - `SessionMachine` : machine à états pure. Elle reçoit des événements (connexion ouverte, message reçu, livre ajouté, minuterie NOOP, déconnexion demandée) et rend des commandes (envoyer ce message, envoyer ces octets, fermer, changer l'état d'un livre). Aucune entrée/sortie à l'intérieur.
  - `CalibreServer` : la couche réseau (Network.framework, ou sockets BSD si le broadcast UDP l'exige). Elle relie les sockets à `SessionMachine`. C'est la seule partie non pure.
- `KindleSend` (exécutable SwiftUI) : fenêtre, file, réglages. Elle observe l'état publié par `CalibreServer`.
- `KindleSendCoreTests` (Swift Testing).

Le script `scripts/build-app.sh` compile en release et assemble `KindleSend.app` : `Info.plist` (types de documents acceptés, `NSLocalNetworkUsageDescription`), signature ad hoc. Le paquet s'ouvre aussi directement dans Xcode.

### Tests

- Unitaires sur tout ce qui est pur : codec (messages coupés, collés, UTF‑8 multi‑octets dans la longueur), réponse de découverte, hash du mot de passe, nettoyage du `lpath`, chaque transition de `SessionMachine` (poignée de main, mauvais mot de passe, `versionOK` faux, envoi d'un lot, `ERROR` du client, extension refusée, NOOP, NOOP sans réponse en 15 s, NOOP spontané du client, pas de NOOP pendant un envoi, nouvelle connexion qui remplace l'ancienne, éjection à la fermeture de l'app).
- Intégration : un faux client KOReader écrit dans les tests. Il se comporte comme la version récente de `wireless.lua` : il envoie `hello` en UDP, lit le port, se connecte en TCP, répond aux requêtes, reçoit un livre, renvoie `ERROR` sur un nom refusé. Le test lance le vrai `CalibreServer` en local et vérifie que les octets reçus sont identiques au fichier. Un second test coupe le client sans fermeture propre, reconnecte, et vérifie que le livre en attente part.
- Manuel, sur le vrai Kindle :
  1. Lancer l'app. Dans KOReader : `Calibre › Connect`. Vérifier que l'app affiche « Kindle connecté ».
  2. Glisser un EPUB. Vérifier qu'il apparaît dans le dossier de réception de KOReader et qu'il s'ouvre.
  3. Glisser trois fichiers d'un coup. Vérifier le message « Received file 3/3 ».
  4. Glisser un livre avant de connecter le Kindle. Connecter. Vérifier que le livre part seul.
  5. Rester connecté 6 minutes sans rien faire. Vérifier que la session tient.
  6. Définir un mot de passe différent dans l'app et dans KOReader. Vérifier le message « invalid password ».
  7. Ouvrir Calibre avec sa connexion sans fil sur le Mac. Vérifier le message de conflit de port.
  8. Mettre le Kindle en veille pendant une session, le réveiller, refaire `Calibre › Connect`. Vérifier que la nouvelle session part sans attendre.
  9. Quitter l'app pendant une session. Vérifier que KOReader affiche « Disconnected by calibre ».

## Laissé au constructeur

- Network.framework ou sockets BSD pour l'UDP broadcast et la réponse à l'expéditeur.
- Le détail des types Swift et de l'API interne de `SessionMachine`.
- La forme exacte des messages d'erreur dans l'interface.
- L'icône de l'app.
