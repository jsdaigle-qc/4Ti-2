# 4Ti-2

*(se prononce « forty-two », comme la réponse du* Guide du voyageur galactique*)*

Conçu par Jean-Sébastien Daigle — [jsdaigle.com](https://jsdaigle.com)

Un hommage au *Guide du voyageur galactique* de Douglas Adams. Dans le livre, les portes du vaisseau *Cœur en Or* soupirent de satisfaction chaque fois qu'elles s'ouvrent et se ferment, et Marvin, le robot dépressif, les déteste. Ici, c'est l'écran du MacBook qui soupire quand tu le rabats.

L'app vit dans la barre de menus, en haut de l'écran. Elle utilise le capteur d'angle de la charnière (MacBook Pro 2019+, MacBook Air M2+). macOS 14 ou plus récent, Mac Apple Silicon ou Intel.

## Installer

1. Télécharge `4Ti-2-<version>.dmg` dans la page **Releases** du dépôt.
2. Ouvre le DMG et glisse **4Ti-2** sur le raccourci **Applications**.
3. Premier lancement : l'app n'est pas encore notarisée par Apple, donc macOS la bloque. Ouvre-la une fois, puis va dans **Réglages Système › Confidentialité et sécurité** et clique **Ouvrir quand même**. (Ou, dans le Terminal : `xattr -dr com.apple.quarantine /Applications/4Ti-2.app`.)
4. Deux petits yeux apparaissent dans la barre du haut. Active « Ouvrir au démarrage » dans le menu.

## Construire l'app soi-même

```bash
./construire-app.sh
open "build/4Ti-2.app"
```

Il faut seulement les outils de ligne de commande d'Apple (`xcode-select --install`), pas Xcode complet. L'app produite est universelle (Apple Silicon + Intel).

- `./emballer.sh` crée aussi `build/4Ti-2-<version>.dmg` et `.zip`, prêts à distribuer.
- `OUTILS=1 ./construire-app.sh` ajoute les options de test (`--capture`, `--sons`, `--test-import`), absentes de la version distribuée.
- Avec un certificat Apple Developer ID : `SIGNATURE="Developer ID Application: …" ./emballer.sh`, puis notariser avec `xcrun notarytool`.

## Dans le menu

Une seule interface : tout se règle dans le menu des yeux.

- **Interrupteur** (en haut à droite) : active ou met en pause.
- **Soupirs** : la porte est *lunatique*, triste quand on la ferme, ravie quand on l'ouvre.
  - *En fermant* : « Soupir de dessin animé » ; *En ouvrant* : « Soupir de contentement ».
  - ▶ pour écouter, ⤓ pour **importer ton propre son** (mp3, m4a, wav, aiff…). Il est préparé automatiquement (silence coupé, 2,5 s max, volume égalisé) et rangé dans `~/Library/Application Support/4Ti-2/Sons importés`.
- **Quand l'écran descend** : baisser **tout le son du Mac** (aucune permission nécessaire) et la luminosité de l'écran, graduellement. Le volume glisse doucement (par pas de 1 %, sans saut) : il se fige le temps du soupir de fermeture pour qu'on l'entende en entier, puis continue de descendre ; à l'ouverture il remonte en moins d'une demi-seconde pour le soupir d'ouverture.
- **Soupirer quand l'écran passe sous** : l'angle où ça soupire (75° par défaut). Rabattre l'écran d'un coup fait soupirer tout de suite.

## Fond d'écran vivant

Section **Fond d'écran vivant** du menu : interrupteur « Des yeux sur le bureau », couleur du fond (6 claires, 3 foncées « renversées » à pixels blancs, un vert rétro façon console portable des années 90, ou n'importe laquelle avec le sélecteur de couleurs d'Apple), **écran** où vivent les yeux (un seul) et cases à cocher pour le comportement. Une paire d'yeux en **pixel art** (gros pixels noirs aux coins arrondis, espacés ; œil de 9 × 11) vit au centre de cet écran, **sous les icônes du bureau** ; les clics passent à travers.

- **Pupilles** : seules les pupilles bougent pour suivre la souris, le blanc de l'œil reste en place.
- **Paupières** : elles descendent graduellement avec l'écran, en même temps que le son et la luminosité baissent. Tout est fermé / silencieux environ 45° sous l'angle du soupir.
- **Cligne, s'endort** (zZ après 5 min sans activité), **siffle** de temps en temps, **soupire** quand l'écran se ferme, **ravie** quand il s'ouvre.
- **Bouche et sourcils** : suivent l'humeur (tristes, ravis, détendus quand elle dort). Désactivables.
- Sur un fond sombre, tout passe en blanc.

Le dessin est dans `App/Sources/Personnage.swift` (même grille que la page « Yeux pixel art » de Figma). L'icône de l'app et celle de la barre des menus sont dessinées par l'app elle-même au moment de la construction (`Icones.swift`).

Pour vérifier un rendu sans toucher ton bureau :

```bash
CAPTURE_VUE=fond ETAT=soupire COULEUR=#2D3250 "build/4Ti-2.app/Contents/MacOS/4Ti-2" --capture apercu.png
```

## Langue

L'app suit la langue du Mac : **français** si le Mac est en français, **anglais** sinon. Pour changer la langue de cette app seulement : Réglages Système › Général › Langue et région › Applications.

Les textes sont dans `App/Ressources/fr.lproj/Localizable.strings` (l'anglais sert de clé). Pour ajouter une langue, copie ce fichier dans un dossier `xx.lproj` et traduis la partie de droite.

## Pour que le soupir s'entende avant que l'écran soit fermé

- Le capteur est lu 60 fois par seconde dès que l'écran bouge (20 fois au repos, pour économiser la batterie).
- Les sons sont courts (2,5 s max), sans silence au début, et chargés à l'avance. L'audio se réveille au premier degré de mouvement.
- Si tu fermes très vite, l'écran est fermé avant la fin du soupir. L'app demande alors à macOS d'**attendre la fin du soupir avant de mettre le Mac en veille** (au plus 3 s).

## Les sons

L'app contient deux sons (Freesound, CC0, voir [sons/CREDITS.md](sons/CREDITS.md)) : `sons/triste/voix-soupir-cartoon.wav` et `sons/heureux/voix-soupir-content.wav`. Les autres sons créés en cours de route sont gardés dans `sons/autres/` (hors de l'app).

Pour préparer un son à la main (même recette que le bouton Importer) : `python3 sons/preparer_son.py fichier.mp3 triste/mon-soupir`.

## Fichiers

- `App/Sources/` : le code de l'app (Swift / SwiftUI)
  - `Moteur.swift` : la logique (détection, soupirs, réglages)
  - `VueMenu.swift` : le menu
  - `Capteur.swift`, `Audio.swift`, `Ambiance.swift` (musique et luminosité), `Icones.swift`
- `App/Info.plist`, `App/Ressources/` : description de l'app et traductions
- `construire-app.sh` : construit l'app (pas besoin de Xcode, juste des outils de ligne de commande)
- `terminal/` : l'ancienne version à lancer dans le Terminal (`terminal/construire.sh`)

## À faire


## Sécurité et vie privée

- Aucune connexion Internet, aucune donnée envoyée, aucune dépendance externe.
- Aucune permission demandée : le son passe par Core Audio, la luminosité par le framework système DisplayServices (privé, non documenté par Apple).
- Pour que le soupir s'entende quand l'écran se ferme, l'app retarde la mise en veille de 3 secondes au plus.
- Les réglages sont dans les préférences macOS de l'app ; les sons importés dans `~/Library/Application Support/4Ti-2/`. Les sons importés sont lus sur 30 secondes au plus.
- L'app est signée avec le *hardened runtime* d'Apple, mais pas encore notarisée (il faut un compte Apple Developer).

## Licence

Le code de 4Ti-2 est sous licence [MIT](LICENSE) © 2026 Jean-Sébastien Daigle : tu peux l'utiliser, le modifier et le redistribuer librement, en gardant la mention de copyright.

Les sons de Freesound sont dans le domaine public (CC0) ; leurs auteurs sont listés dans [sons/CREDITS.md](sons/CREDITS.md). Les sons synthétisés sont générés par `sons/generer_soupirs.py` et suivent la licence MIT.
