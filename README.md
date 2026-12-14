# KOSend

[![CI](https://github.com/symsmith/KOSend/actions/workflows/ci.yml/badge.svg)](https://github.com/symsmith/KOSend/actions/workflows/ci.yml)

App macOS qui envoie des livres par le Wi‑Fi vers [KOReader](https://koreader.rocks), sur une liseuse (Kindle, Kobo, PocketBook…). Elle se fait passer pour le serveur sans fil de Calibre : KOReader s'y connecte avec son plugin Calibre et reçoit les livres glissés dans la fenêtre. Les fichiers partent tels quels, sans conversion.

## Prérequis

- macOS 14 ou plus.
- KOReader avec le plugin Calibre sur la liseuse.
- Le Mac et la liseuse sur le même réseau.

## Installation

Télécharger `KOSend-vX.Y.Z.zip` depuis la page [Releases](https://github.com/symsmith/KOSend/releases), décompresser, puis déplacer `KOSend.app` dans `Applications`.

L'app est signée ad hoc, pas par un compte développeur Apple. Au premier lancement, macOS la bloque : ouvrir Réglages Système › Confidentialité et sécurité, puis cliquer « Ouvrir quand même ». macOS demande aussi l'accès au réseau local : accepter, sinon la liseuse ne trouve pas l'app toute seule.

## Utilisation

1. Ouvrir KOSend et glisser un ou plusieurs livres dans la fenêtre (ou ⌘O).
2. Dans KOReader : menu principal › `Calibre › Connect`. KOReader trouve l'app sur le réseau et reçoit les livres. Si `Connect` est grisé, cocher `Calibre › Wireless settings › Enable wireless client`.

Si la liseuse ne trouve pas l'app, saisir l'adresse affichée dans KOSend dans `Calibre › Wireless settings › Server address`, et vérifier dans Réglages Système › Confidentialité et sécurité › Réseau local que KOSend est autorisée.

Mot de passe : s'il est défini, il doit être identique des deux côtés. Dans KOSend : Réglages (⌘,). Dans KOReader : `Calibre › Wireless settings › Set password`. Les menus de KOReader sont cités avec leurs intitulés anglais ; ils peuvent apparaître traduits.

## Limites

- Ne pas lancer la connexion sans fil de Calibre sur le Mac en même temps : les deux serveurs entrent en conflit.
- Les versions anciennes de KOReader peuvent mal signaler un livre refusé.

## Développement

Prérequis : Xcode 26 (Swift 6.2).

```sh
swift test
```

```sh
scripts/build-app.sh
```

Le script produit `build/KOSend.app` (binaire universel arm64 + x86_64, signé ad hoc). L'icône est générée par `swift scripts/make-icon.swift Resources/AppIcon.icns`.

Publier une version : pousser un tag `v*`. La CI lance les tests, construit l'app et crée la release GitHub avec le zip.

```sh
git tag v0.1.0
git push origin v0.1.0
```

## Licence et marques

Code sous licence MIT (voir `LICENSE`).

KOSend n'est affilié ni à Amazon, ni à Calibre, ni à KOReader. Kindle est une marque d'Amazon.com, Inc. ou de ses filiales. Les noms Kindle, Kobo, PocketBook, Calibre et KOReader sont cités uniquement pour décrire la compatibilité.
