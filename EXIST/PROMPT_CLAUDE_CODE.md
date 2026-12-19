# EXIST — Prompt de développement pour Claude Code

> À coller tel quel dans une session Claude Code lancée **sur un Mac avec Xcode installé** (le build iOS, le simulateur et les widgets ne peuvent pas être testés ailleurs).

---

## 0. Ta mission

Tu vas construire **EXIST**, une application iOS native qui est avant tout une **œuvre d'art numérique vivante**.

Chaque interaction **volontaire** de l'utilisateur ajoute une particule lumineuse à une **constellation personnelle** qui évolue lentement avec le temps. Chaque particule signifie, en substance : *« j'ai existé à cet instant »*. Au fil des semaines et des mois, la constellation devient un journal intime abstrait, unique à chaque personne.

L'application doit aussi proposer un **vrai widget iOS** (écran d'accueil, écran verrouillé, StandBy) qui affiche cette constellation et évolue avec elle.

**Méthode de travail attendue :**
1. Lis tout ce document avant d'écrire du code.
2. Propose-moi d'abord un **plan d'implémentation** (structure des fichiers, ordre des étapes, points de risque). Attends ma validation.
3. Travaille ensuite **phase par phase** (section 12). À la fin de chaque phase : le projet compile, les tests passent, tu fais un commit, tu me résumes ce qui a été fait et ce que je dois vérifier visuellement sur le simulateur ou sur un appareil.
4. Si une décision n'est pas couverte par ce document et qu'elle change l'expérience, **pose-moi la question** au lieu de deviner. Pour les détails techniques, choisis l'option la plus simple et robuste et signale-la.

---

## 1. Principes artistiques (non négociables)

- **Fond noir profond** (`#000000` pur, pour profiter de l'OLED et de StandBy).
- **La lumière est le seul matériau** : particules lumineuses, halos doux, quelques connexions très fines (≤ 0,5 pt, opacité faible).
- **Aucune interface visible par défaut** : pas de barre d'onglets, pas de navigation, pas de boutons, pas de compteurs, pas de tableaux de bord, pas de badges, pas de notifications, pas de séries (« streaks »), pas de gamification.
- **Mouvement lent, fluide, organique.** Rien ne saute, rien ne clignote brutalement. Tout est interpolé, avec des courbes douces.
- **Mystère** : l'app ne s'explique presque pas. Le peu de texte qui existe est en minuscules, très petit, en police légère, et disparaît d'elle-même.
- **Respect** : aucune mécanique de culpabilisation ou de rétention artificielle. Une particule ne disparaît jamais.
- **Typographie** (si texte) : `SF Pro` en `.ultraLight` / `.light`, ou une police serif fine ; couleur blanche à 40–60 % d'opacité, crénage légèrement ouvert.

---

## 2. Stack technique imposée

| Sujet | Choix |
|---|---|
| Langage | Swift 6 (concurrence stricte activée) |
| UI | SwiftUI uniquement (UIKit seulement si indispensable, ex. retour haptique avancé) |
| Cible minimale | **iOS 17.0** (widgets interactifs, animations de widgets, `containerBackground`) |
| Appareils | iPhone en priorité ; iPad supporté sans travail spécifique |
| Rendu de l'app | SwiftUI `Canvas` + `TimelineView(.animation)` derrière une abstraction `ConstellationRenderer` (pour pouvoir passer à Metal plus tard si nécessaire) |
| Widget | WidgetKit + SwiftUI, AppIntents pour l'interactivité |
| Haptique | Core Haptics (`CHHapticEngine`) |
| Son (optionnel, phase 5) | `AVAudioEngine`, session audio `.ambient` (respecte le mode silencieux) |
| Persistance | Fichier Codable dans un **App Group** partagé (voir §6) |
| Génération du projet | **XcodeGen** (`project.yml`) — ne jamais éditer `project.pbxproj` à la main |
| Tests | Swift Testing (ou XCTest) pour le cœur ; tests de snapshot du rendu si possible |
| Dépendances tierces | **Aucune**, sauf XcodeGen comme outil de build |

---

## 3. Architecture

```
EXIST/
├── project.yml                 # XcodeGen
├── Packages/
│   └── ExistCore/              # Swift Package local, partagé app + widget
│       ├── Model/              # Particle, Link, Constellation
│       ├── Store/              # ConstellationStore (lecture/écriture App Group)
│       ├── Engine/             # Moteur génératif DÉTERMINISTE (positions, couleurs, vieillissement)
│       ├── Render/             # Primitives de dessin partagées (halo, étoile, lien)
│       └── Snapshot/           # WidgetSnapshot : version allégée pour le widget
├── App/                        # Cible iOS
│   ├── ExistApp.swift
│   ├── Scene/                  # Vue principale, caméra, gestes
│   ├── Birth/                  # Geste de création + haptique + (son)
│   └── Accessibility/
├── Widget/                     # Extension WidgetKit
│   ├── ConstellationWidget.swift
│   ├── Provider.swift
│   └── AddLightIntent.swift    # (phase 4)
└── Tests/
```

### Règle d'or : le temps est une fonction, pas une simulation

L'état visuel de la constellation à un instant `t` doit être **entièrement calculé** à partir de :

```
scene = Engine.evaluate(particles, at: t)
```

- Aucune simulation physique pas-à-pas n'est persistée.
- Chaque particule possède un `seed` ; toutes ses variations (dérive, scintillement, teinte fine) sont dérivées de ce `seed` et de `t` par des fonctions pures (bruit, sinusoïdes, PRNG déterministe type SplitMix64).
- Conséquence : l'app, le widget, un export d'image et une future synchronisation iCloud produisent **exactement la même constellation** pour un même `t`, sans coordination.
- Ce moteur doit être couvert par des tests (même entrée → même sortie, à la précision flottante près).

---

## 4. Modèle de données

```swift
struct Particle: Codable, Identifiable, Sendable {
    let id: UUID
    let createdAt: Date          // instant de naissance
    let seed: UInt64             // graine de toutes les variations
    let anchor: SIMD2<Double>    // position de base dans l'espace monde normalisé (disque de rayon 1)
    let intensity: Double        // 0...1, dérivée de la durée du geste
    let links: [UUID]            // 0 à 2 connexions décidées à la naissance, jamais recalculées
}

struct Constellation: Codable, Sendable {
    var version: Int             // version du schéma, pour les migrations
    var particles: [Particle]    // append-only
    var createdAt: Date          // naissance de la toute première lumière
}
```

- **Append-only** : on n'efface et on ne modifie jamais une particule (pas de « annuler » sauf dans les 3 secondes qui suivent la naissance — à confirmer avec moi).
- Volume attendu : quelques milliers de particules par an. Le format JSON est suffisant ; garde la possibilité de passer à un format binaire.

---

## 5. Règles génératives

### 5.1 Naissance d'une particule
- **Position** : l'utilisateur touche où il veut. La position du toucher (convertie en espace monde via la caméra) est l'**intention** ; la position finale = intention + léger décalage génératif (dérivé du `seed`), puis contrainte douce à l'intérieur du disque monde.
- **Intensité** : proportionnelle à la durée de pression (voir §7), courbe non linéaire, plafonnée.
- **Couleur** : dérivée de **l'heure locale de naissance** (nuit → blanc bleuté froid, aube → blanc rosé, jour → blanc pur, crépuscule → ambre pâle). Toujours très désaturée : ce sont des lumières, pas des couleurs.
- **Liens** : à la naissance, relier la particule à 0, 1 ou 2 particules existantes :
  - priorité à la particule précédente si elle est née dans la même « session » (< 10 min) → les sessions forment des fils ;
  - sinon, la plus proche dans un rayon donné, avec une probabilité dérivée du `seed` ;
  - jamais plus de 2 liens créés par particule, pour garder une composition aérée.

### 5.2 Évolution dans le temps (fonction de `t`)
- **Éclosion** : flash doux à la naissance (≈ 2–3 s), puis stabilisation.
- **Dérive** : rotation extrêmement lente de l'ensemble autour du barycentre (ordre de grandeur : un tour complet en plusieurs mois) + micro-oscillation propre à chaque particule. Perceptible seulement si l'on revient plusieurs jours plus tard.
- **Vieillissement** : la luminosité baisse légèrement avec l'âge puis se stabilise à un plancher ; une particule ne disparaît jamais.
- **Scintillement** (app uniquement) : très subtil, désynchronisé par `seed`.
- **Liens** : apparaissent en se « traçant » progressivement sur ~2 s, puis respirent faiblement.
- **Seuils** (discrets, jamais annoncés) : par exemple, à partir d'un certain nombre de particules, une nébuleuse très faible apparaît autour des zones denses. Propose-moi 2 ou 3 évolutions de ce type avant de les implémenter.

### 5.3 Composition
- La constellation doit rester **belle à toutes les échelles** : 1 particule, 10, 500, 5 000.
- Prévois une vue de démonstration (debug uniquement) qui génère des constellations synthétiques de 1 / 50 / 500 / 5 000 particules sur une période simulée, pour valider l'esthétique et les performances.

---

## 6. Persistance et partage avec le widget

- **App Group** : `group.<bundle-id>.shared` (je te donnerai le bundle ID définitif ; utilise un placeholder clairement identifié).
- `ConstellationStore` :
  - lecture/écriture atomique (`Data.write(options: .atomic)`) du fichier `constellation.json` dans le conteneur partagé ;
  - accès sérialisé (actor) côté app ; lecture seule côté widget, **sauf** via l'AppIntent de la phase 4, qui doit utiliser un `NSFileCoordinator` (ou un mécanisme équivalent) pour éviter les écritures concurrentes ;
  - champ `version` + migration.
- Après chaque nouvelle particule :
  1. sauvegarde du fichier principal ;
  2. génération d'un **`WidgetSnapshot`** léger (`widget_snapshot.json`) : au plus ~250 particules les plus significatives (les plus récentes + les plus intenses + un échantillonnage représentatif des anciennes), cadrage pré-calculé, liens retenus ;
  3. `WidgetCenter.shared.reloadAllTimelines()`.
- Le widget ne lit **que** le snapshot (contrainte mémoire des extensions, ~30 Mo).
- Sauvegarde : les données de l'App Group sont incluses dans les sauvegardes iCloud/iTunes de l'appareil. La synchronisation CloudKit est hors périmètre v1, mais l'architecture ne doit pas l'empêcher.

---

## 7. Expérience utilisateur

### 7.1 Premier lancement
- Écran noir. Après ~1,5 s, une ligne apparaît en fondu, au centre, très petite : `touche le vide. reste.`
- Elle disparaît dès que l'utilisateur pose le doigt.
- La toute première particule naît de ce geste. Aucun autre tutoriel.

### 7.2 Le geste de naissance (« geste d'intention »)
C'est le cœur de l'app : la création doit être un **acte volontaire**, pas un tap réflexe.
- L'utilisateur **appuie et maintient** n'importe où sur le vide.
- Pendant la pression : une lueur grandit sous le doigt, et un **crescendo haptique** continu (Core Haptics) monte doucement.
- Seuil minimal : ~0,8 s. Relâcher avant = la lueur se dissipe sans rien créer (aucun message d'erreur).
- Au-delà du seuil, relâcher = **naissance** : petit « pop » haptique transitoire, éclosion lumineuse, liens qui se tracent.
- Plus la pression est longue (jusqu'à ~4 s), plus la particule est intense.
- Un tap court ne fait **rien**.

### 7.3 Contemplation et exploration
- Par défaut, la caméra cadre toute la constellation, avec une respiration très lente (léger zoom avant/arrière).
- **Pincer** pour zoomer, **glisser à deux doigts** pour se déplacer ; inertie douce ; limites élastiques. Après ~20 s sans interaction, la caméra revient lentement au cadrage global.
- **Double-tap** : retour immédiat (animé) au cadrage global.

### 7.4 Les rares informations (cachées)
- **Glisser vers le haut depuis le bord inférieur** fait apparaître, pendant quelques secondes, une seule ligne : `1 247 lumières · depuis le 3 mars 2026`. Puis elle s'efface.
- C'est **la seule** donnée chiffrée de toute l'application.

### 7.5 Export
- **Appui long à deux doigts** : la constellation est rendue en haute résolution (format fond d'écran du téléphone, et carré) puis la feuille de partage iOS s'ouvre. Rendu fait avec le même moteur déterministe.

### 7.6 Réglages
- Aucun écran de réglages dans l'app pour la v1. Le son (phase 5) suit le mode silencieux du téléphone. Si un réglage devient indispensable, utilise le Settings bundle iOS (`Settings.bundle`) plutôt qu'un écran dans l'app.

---

## 8. Rendu (app)

- `TimelineView(.animation)` + `Canvas`.
- **Halos** : pré-rendre une fois quelques sprites de glow (dégradés radiaux) via `context.resolve(...)` / `GraphicsContext.resolveSymbol`, puis les dessiner en mode de fusion additif (`.plusLighter`). Ne jamais appliquer de `blur` par particule et par frame.
- **Liens** : chemins fins, opacité faible, en un seul `stroke` groupé quand c'est possible.
- **Niveaux de détail** : au-delà d'un certain nombre de particules ou à faible zoom, dessiner les anciennes particules comme de simples points ; envisager de « cuire » les particules anciennes et immobiles dans une image de fond rafraîchie rarement.
- **Budgets de performance** (sur un iPhone de 3–4 ans) :
  - 60 fps stables avec 5 000 particules ; 120 Hz sur ProMotion quand c'est tenable ;
  - en Mode économie d'énergie : 30 fps ;
  - rendu suspendu quand l'app est en arrière-plan.
- Mesure avec Instruments et rapporte-moi les chiffres à la fin de la phase 2. Si `Canvas` ne tient pas les budgets, propose une implémentation Metal derrière la même abstraction `ConstellationRenderer` — mais pas avant d'avoir mesuré.

---

## 9. Widget

### 9.1 Ce qu'un widget iOS peut et ne peut pas faire (à respecter)
- Un widget **n'exécute pas d'animation continue** : c'est une suite d'instantanés (`TimelineEntry`) affichés par le système.
- Depuis iOS 17, le système **anime les transitions entre deux entrées** : il faut donc dessiner les particules du widget comme des vues SwiftUI à **identifiants stables** (`ForEach` sur des `Circle`/`Image` positionnés), afin que la nouvelle particule apparaisse en fondu et que la dérive soit interpolée. Ne pas utiliser `Canvas` dans le widget pour cette raison.
- Le budget de rechargement est limité : la timeline doit être générée **à l'avance**.

### 9.2 Comportement
- **Familles** : `systemSmall`, `systemMedium`, `systemLarge`, `accessoryCircular`, `accessoryRectangular` (écran verrouillé). Vérifier le rendu en **StandBy**.
- **Timeline** : une entrée toutes les ~30 min sur les 12 prochaines heures, chacune calculée par le moteur déterministe à l'instant `t` correspondant → la constellation dérive et « respire » au fil de la journée, en cohérence parfaite avec l'app. Politique `.atEnd`.
- **Rechargement immédiat** après chaque nouvelle particule créée dans l'app.
- **Cadrage** adapté à chaque famille (le petit widget montre le cœur dense de la constellation, le grand montre l'ensemble).
- `containerBackground(.black, for: .widget)`.
- **Modes de rendu** : gérer `widgetRenderingMode` (`.fullColor`, `.accented`, `.vibrant`) — utiliser `widgetAccentable()` sur les particules pour que la constellation reste belle en mode teinté et sur l'écran verrouillé.
- **État vide** (aucune particule) : un seul point très faible au centre, qui respire. Aucun texte.
- Toucher le widget ouvre l'app directement sur la constellation (deep link `exist://`).

### 9.3 Widget interactif (phase 4)
- Un `Button(intent: AddLightIntent())` invisible couvrant le widget **grand** permet de faire naître une particule depuis l'écran d'accueil.
- Pour préserver le caractère volontaire : limiter à une particule par intervalle de temps (par ex. 1 par heure depuis le widget), sans aucun message ; si la limite est atteinte, le toucher ouvre simplement l'app.
- Position générée (pas de toucher précis possible dans un widget), intensité moyenne.
- **Ne pas implémenter avant ma validation** de ce principe.

---

## 10. Accessibilité

- **Réduire les animations** activé : dérive figée, pas de scintillement, éclosion en simple fondu.
- **VoiceOver** : la scène est un seul élément accessible, avec une description vivante (« Ta constellation compte 312 lumières. La plus récente est née ce soir, à 21 h 14. ») et une action personnalisée « Faire naître une lumière » (le geste maintenu étant difficile avec VoiceOver).
- **Contraste élevé** : particules légèrement plus lumineuses.
- Le geste maintenu doit fonctionner avec AssistiveTouch.

---

## 11. Ce qu'il ne faut PAS faire

- Aucun SDK d'analytics, de publicité ou de tracking. Aucune donnée ne quitte l'appareil en v1.
- Aucune demande de notation, aucune notification, aucun écran d'inscription.
- Aucun élément d'interface système visible (barre de navigation, toolbar, tab bar). Masquer la barre d'état et l'indicateur d'accueil autant que possible (`persistentSystemOverlays(.hidden)`).
- Pas de `blur` coûteux par frame, pas de timers manuels pour l'animation (utiliser `TimelineView`).
- Pas de couleurs saturées, pas de dégradés arc-en-ciel, pas d'effet « screensaver des années 2000 ».
- Ne pas éditer `project.pbxproj` à la main.

---

## 12. Phases et critères d'acceptation

### Phase 1 — Fondations
- `project.yml` (app + extension widget + package `ExistCore` + App Group), projet généré et compilable.
- Modèle, store App Group, moteur déterministe, PRNG.
- Tests : déterminisme du moteur, aller-retour encodage/décodage, migration de version.
- ✅ `xcodebuild test` passe.

### Phase 2 — La scène vivante
- Rendu `Canvas` des particules, halos, liens, dérive, vieillissement, éclosion.
- Vue debug de constellations synthétiques (1 / 50 / 500 / 5 000).
- Mesures de performance rapportées.
- ✅ La scène est belle et fluide à toutes les échelles sur simulateur et sur appareil.

### Phase 3 — Le geste et le widget
- Geste d'intention complet (lueur, crescendo haptique, seuil, naissance).
- Premier lancement, exploration (pincer, glisser, double-tap), ligne d'information cachée.
- Widget toutes familles, timeline déterministe, rechargement après création, modes de rendu.
- ✅ Créer une particule dans l'app la fait apparaître en fondu dans le widget en quelques secondes.

### Phase 4 — Finitions
- Export haute résolution + feuille de partage.
- Accessibilité complète (§10).
- Widget interactif (§9.3) **si validé**.
- Icône d'app (proposition : une seule particule lumineuse sur fond noir, avec un lien très fin) et écran de lancement noir.

### Phase 5 — Optionnel
- Son génératif ambiant **dans l'app uniquement** (le widget reste silencieux) à chaque naissance (une note cristalline dont la hauteur dépend du `seed` et de l'heure), session `.ambient`.
- Synchronisation CloudKit (base privée).
- Contrôle du Centre de contrôle (iOS 18+) « faire naître une lumière ».

---

## 13. Livrables à chaque fin de phase

1. Résumé des changements et des choix faits.
2. Liste précise de ce que je dois vérifier à l'œil (sur simulateur ou appareil).
3. Points ouverts ou décisions qui m'attendent.
4. Commit propre avec un message descriptif.
