# dongslide

Règle ton Mac en glissant un doigt sur les bords du trackpad.

- **Bord gauche** : luminosité de l'écran
- **Bord droit** : volume
- **Bord haut** : luminosité des touches
- **Bord bas** : avancer ou reculer dans la vidéo ou l'audio en cours

<img src="docs/dongslide.png" width="760" alt="La fenêtre de réglages de dongslide et sa jauge, en chrome rose">

L'action et la sensibilité de chaque bord, la largeur des zones, la jauge et la vibration se règlent dans l'app. Un contenu en pause démarre quand le doigt glisse assez loin le long du bord : cette distance se règle aussi, et l'option peut être coupée. Gratuit, sans pub, et l'app ne se connecte jamais à Internet.

## Installer

Il faut macOS 14 ou plus récent.

1. Télécharge `dongslide.zip` depuis la page [Releases](https://github.com/Gabriel-trupiano/dongslide/releases/latest) et ouvre-le.
2. Glisse `dongslide.app` dans le dossier Applications.
3. Ouvre l'app. macOS la bloque la première fois, car elle n'est pas validée par Apple : va dans **Réglages Système › Confidentialité et sécurité**, descends, puis clique sur **Ouvrir quand même**.

L'icône de dongslide apparaît ensuite dans la barre des menus, en haut à droite.

### Ou la compiler soi-même

Avec Xcode installé, une app compilée sur ton Mac s'ouvre sans blocage :

```bash
git clone https://github.com/Gabriel-trupiano/dongslide.git
cd dongslide
./Scripts/build.sh --install
```

## Autorisations

L'app est prévue pour marcher sans autorisation. Deux cas peuvent en demander une :

- **Le pointeur bouge pendant le geste** : dans les réglages de dongslide, clique sur **Autoriser** à côté de « Blocage renforcé du pointeur », puis active dongslide dans **Accessibilité**.
- **Ton doigt ne s'affiche pas dans l'aperçu** : clique sur le bouton sous l'aperçu, puis active dongslide dans **Surveillance de l'entrée**.

Après une mise à jour de l'app, macOS peut redemander ces autorisations.

## Limites

- L'app utilise des parties non documentées de macOS (`MultitouchSupport` pour les doigts et la vibration, `DisplayServices` pour l'écran, `CoreBrightness` pour les touches, `MediaRemote` pour la lecture). Une mise à jour de macOS peut donc la casser.
- La plupart des écrans externes ne laissent pas régler leur luminosité ainsi, et certaines sorties HDMI n'ont pas de volume réglable.
- Le bord bas agit sur la lecture que macOS affiche dans « À l'écoute », c'est-à-dire le dernier contenu lancé, même en pause. Pour en viser un autre, lance-le une fois. Les directs et les lecteurs qui n'acceptent pas le déplacement ne réagissent pas.
- Depuis macOS 15.4, Apple réserve la position de lecture à ses propres outils. dongslide la lit donc avec `osascript`, fourni avec macOS ; elle ne lit que la position, la durée, la vitesse et l'app, jamais le titre.

## Développement

```bash
swift test                                                    # tests du geste
./Scripts/build.sh                                            # crée build/dongslide.app
build/dongslide.app/Contents/MacOS/dongslide --self-test      # essaie vraiment les réglages, puis les remet
```

`Sources/DongslideCore` reconnaît le geste, `Sources/dongslide` contient l'app.

Licence [MIT](LICENSE).
