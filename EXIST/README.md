# EXIST

Une œuvre d'art numérique vivante : chaque geste volontaire fait naître une lumière dans ta constellation personnelle, qui évolue lentement avec le temps, dans l'app et dans le widget iOS.

![Aperçu : 1, 50, 500 et 5 000 lumières](docs/apercu-1-50-500-5000.png)

*Rendus produits par le vrai moteur de l'app (constellations de test de 1, 50, 500 et 5 000 lumières).*

## Maquette et planches (pour peaufiner avant le Mac)

- **Maquette interactive** : `Maquette/index.html`, fidèle au moteur Swift (mêmes règles, même hasard). Le petit `◦` en haut à droite ouvre les réglages, à copier pour les reporter dans l'app.
- **Planches de comparaison** : `docs/planches/` (croissance, halos, liens, couleurs, temps qui passe, widget).

---

## Où en est le projet

| Partie | État |
|---|---|
| Moteur génératif déterministe (positions, couleurs, vieillissement, liens) | ✅ écrit **et testé** (30 tests) |
| Stockage (App Group, sauvegarde de secours, fichier illisible mis de côté) | ✅ écrit **et testé** |
| Snapshot allégé pour le widget | ✅ écrit **et testé** |
| Caméra (zoom, déplacement, retour automatique) | ✅ écrit **et testé** |
| Textes français (ligne d'info, VoiceOver) | ✅ écrit **et testé** |
| App iOS : scène vivante, geste de naissance, haptique, exploration, export, accessibilité | ✍️ écrit, **jamais compilé** (nécessite un Mac) |
| Widget : petit, moyen, grand, écran verrouillé, timeline sur 12 h | ✍️ écrit, **jamais compilé** |
| Projet Xcode (XcodeGen), icône, App Group | ✍️ prêt, à générer sur le Mac |
| Widget interactif (bouton) | ⏸️ en attente de ta décision |
| Son | ⏸️ phase 5 (dans l'app uniquement) |

Le code SwiftUI a été écrit sans Xcode : attends-toi à quelques erreurs de compilation à corriger ensemble lors de la première session sur le Mac. C'est normal.

---

## Première session sur le Mac (≈ 30 min)

### 1. Installer les outils (une seule fois)
1. **Xcode** depuis le Mac App Store (gratuit, ~10 Go, prévoir du temps).
2. Ouvrir Xcode une première fois pour accepter la licence et installer les composants iOS.
3. **Homebrew** si absent : voir https://brew.sh
4. **XcodeGen** : `brew install xcodegen`
5. **Claude Code** sur le Mac, pour continuer ensemble.

### 2. Récupérer le projet
```bash
git clone https://github.com/julesc34/Greenplanet.git
cd Greenplanet
git checkout claude/happy-pasteur-7b3v67
cd EXIST
```

### 3. Choisir ton identifiant
Dans `project.yml`, remplace `com.example.exist` par un identifiant unique à toi, par exemple `com.tonprenom.exist`. Tout le reste (widget, App Group) en découle.

### 4. Générer et ouvrir le projet
```bash
xcodegen generate
open EXIST.xcodeproj
```

### 5. Signer avec ton compte Apple (gratuit)
Dans Xcode : *Settings → Accounts →* ajoute ton identifiant Apple. Puis, pour **chacune** des deux cibles `EXIST` et `ExistWidget` : onglet *Signing & Capabilities* → *Team* → ta « Personal Team ».

### 6. Lancer
- **Simulateur** : choisis un iPhone en haut, puis ⌘R.
- **Ton iPhone** : branche-le, active le *Mode développeur* (Réglages → Confidentialité et sécurité), choisis-le en haut, puis ⌘R. La première fois, autorise ton profil dans *Réglages → Général → VPN et gestion de l'appareil*.

### 7. Lancer les tests
⌘U dans Xcode, ou dans le terminal :
```bash
cd Packages/ExistCore && swift test
```

---

## À vérifier à l'œil

- [ ] **Premier lancement** : écran noir, puis « touche le vide. reste. » apparaît en fondu au bout d'environ 1,5 s.
- [ ] **Geste de naissance** : appuyer et maintenir fait grandir une lueur. Relâcher avant ~0,8 s : rien ne naît. Après : la lumière éclot avec un flash, puis se pose. Plus on tient longtemps (jusqu'à 4 s), plus elle est intense.
- [ ] **Haptique** (iPhone réel uniquement) : vibration continue qui monte jusqu'à la puissance maximale (4 s), petit « tic » quand la lumière est prête, « pop » à la naissance. Elle s'arrête net si le doigt se met à glisser.
- [ ] **Liens** : deux lumières créées à moins de 10 min d'écart sont reliées par un fil qui se trace en ~2 s.
- [ ] **Exploration** : glisser à un doigt (ou deux) pour tout déplacer, avec un peu d'élan au lâcher ; pincer pour zoomer ; double-tap pour revenir. Un doigt immobile fait naître une lumière, un doigt qui bouge déplace la vue (un maintien qui part en glissement est annulé). Sans interaction pendant 20 s, la vue revient seule.
- [ ] **Ondes** : pendant le maintien, des ondes discrètes naissent en fondu sous le doigt, s'étalent en ralentissant et s'effacent, à intervalles un peu irréguliers ; au lâcher, celles déjà parties continuent de s'éteindre doucement (accrochées au ciel), et une onde légère part de la nouvelle étoile. Rien ne doit apparaître ou disparaître d'un coup.
- [ ] **Ligne d'info** : glisser vers le haut depuis le bas de l'écran affiche « N lumières · depuis le … », qui s'efface au bout de 4 s.
- [ ] **Export** : appui long à deux doigts → feuille de partage avec un fond d'écran et une image carrée.
- [ ] **Widget** : l'ajouter à l'écran d'accueil (petit, moyen, grand) et à l'écran verrouillé. Une nouvelle lumière créée dans l'app doit y apparaître en quelques secondes.
- [ ] **Constellation de test** : *Product → Scheme → Edit Scheme → Run → Arguments*, cocher `-EXISTSynthetic 500` (ou `5000`) pour voir une fausse constellation (rien n'est sauvegardé).
- [ ] **Fluidité avec 5 000 lumières** sur un vrai iPhone (Instruments → *Animation Hitches*).

---

## Architecture

```
EXIST/
├── project.yml                  # projet Xcode (XcodeGen)
├── Packages/ExistCore/          # cœur partagé app + widget, en Swift pur, testé
│   ├── Sources/ExistCore/
│   │   ├── Particle.swift       # Particle, Constellation (append-only)
│   │   ├── Engine.swift         # moteur génératif déterministe
│   │   ├── Palette.swift        # couleur selon l'heure de naissance
│   │   ├── Framing.swift        # cadrage monde → écran
│   │   ├── CameraState.swift    # zoom / déplacement / retour auto
│   │   ├── RenderStyle.swift    # règles visuelles communes (exposition adaptative)
│   │   ├── ConstellationStore.swift  # persistance + sauvegarde de secours
│   │   ├── WidgetSnapshot.swift # version allégée pour le widget (≤ 250 lumières)
│   │   ├── Phrases.swift        # les rares mots de l'app
│   │   └── Synthetic.swift      # constellations de test
│   ├── Sources/ExistPreview/    # outil : rendu SVG d'une constellation sans iPhone
│   └── Tests/ExistCoreTests/
├── App/                         # app iOS (SwiftUI)
│   ├── ConstellationModel.swift # état, geste de naissance, caméra, export
│   ├── Scene/                   # vue principale, rendu Canvas, gestes UIKit
│   ├── Birth/BirthHaptics.swift # Core Haptics
│   └── Export/                  # images haute résolution + partage
└── Widget/ConstellationWidget.swift
```

**Principe clé** : la constellation à un instant `t` est une fonction pure `Engine.evaluate(particules, t)`. Aucune simulation n'est stockée. Résultat : l'app, le widget et l'export montrent exactement la même image, sans se synchroniser.

### Choix faits par défaut (modifiables)
- **Rythme** : naissances illimitées, mais chaque lumière demande une pression d'au moins 0,8 s.
- **Couleur** : selon l'heure locale de naissance (nuit bleutée, aube rosée, jour blanc, crépuscule ambré), toujours très pâle.
- **Rotation** : la constellation fait un tour complet en ~7 mois, imperceptible pendant une séance, visible d'une semaine à l'autre.
- **Vieillissement** : une lumière perd lentement de son éclat jusqu'à un plancher (58 %). Elle ne disparaît jamais.
- **Heure de naissance stockée** dans chaque particule, pour que sa couleur ne change pas si tu changes de fuseau horaire.

### Outil d'aperçu (sans iPhone)
```bash
cd Packages/ExistCore
swift run exist-preview --count 500 --out apercu.svg   # ouvre le SVG dans un navigateur
```
