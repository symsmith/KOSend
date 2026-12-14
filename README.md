# KindleSend

App macOS qui envoie des livres vers KOReader sur un Kindle. Elle se fait passer pour le serveur sans fil de Calibre : KOReader s'y connecte via son plugin Calibre et récupère les livres glissés dans la fenêtre.

## Prérequis

- macOS 14 ou plus, Swift 6.2 (toolchain Xcode).
- KOReader avec le plugin Calibre sur le Kindle.
- Le Mac et le Kindle sur le même réseau.

## Build

```sh
scripts/build-app.sh
```

Le script produit `build/KindleSend.app`, signée ad hoc. Au premier lancement, Gatekeeper peut refuser l'ouverture : clic droit sur l'app › Ouvrir. macOS demande aussi l'accès au réseau local : accepter.

## Utilisation

1. Ouvrir `build/KindleSend.app` et glisser un ou plusieurs livres dans la fenêtre.
2. Dans KOReader : menu principal › `Calibre › Connect` (désactivé tant que `Calibre › Wireless settings › Enable wireless client` n'est pas coché). KOReader découvre l'app sur le réseau et reçoit les livres.

Mot de passe : si tu en définis un, il doit être identique des deux côtés. Dans KindleSend, le renseigner dans les réglages de l'app. Dans KOReader : `Calibre › Wireless settings › Set password` (intitulés anglais du plugin, éventuellement traduits dans un KOReader en français).

## Limites

- Ne pas lancer la connexion sans fil de Calibre sur le Mac en même temps : les deux serveurs entrent en conflit.
- Les versions anciennes de KOReader peuvent ne pas supporter le protocole utilisé.

## Tests

```sh
swift test
```
