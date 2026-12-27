# Battery Hub pour macOS

**Surveille la batterie de tous tes appareils sans fil (souris, claviers, casques, manettes, Bluetooth et Mac) au même endroit — en natif sur macOS.**

[![Platform](https://img.shields.io/badge/plateforme-macOS%2014%2B%20(Apple%20Silicon)-black)](#)
[![Core](https://img.shields.io/badge/c%C5%93ur-Rust%20%2B%20UniFFI-orange)](#)
[![UI](https://img.shields.io/badge/interface-SwiftUI%20native-blue)](#)
[![Size](https://img.shields.io/badge/DMG-478%20Ko-brightgreen)](#t%C3%A9l%C3%A9charger-le-dmg)
[![Offline](https://img.shields.io/badge/vie%20priv%C3%A9e-100%25%20hors--ligne-success)](#)

Portage **natif, ultra-léger et 100 % hors-ligne** de [battery-hub/battery-hub](https://github.com/battery-hub/battery-hub) (v2.1.4) pour macOS, avec un cœur matériel écrit en **Rust** et une interface native **SwiftUI**.

> **Télécharger le DMG** : [Battery-Hub-macOS-2.1.4-arm64.dmg](https://github.com/one-DHia/battery-hub-macos/releases/latest) *(478 Ko — Apple Silicon `arm64`, macOS 14+)*

---

## Partie 1 — Pour tout le monde (Non-technique)

### À quoi ça sert ?
Si tu as une souris sans fil, un clavier mécanique, un casque gaming ou une manette, tu dois souvent ouvrir plusieurs logiciels lourds juste pour savoir s’il reste de la batterie. **Battery Hub** regroupe tout dans une seule toute petite app :

- **Tout voir d’un coup d’œil** : un tableau de bord clair avec des anneaux de couleur (vert, orange, rouge), l’état de charge et le temps restant estimé.
- **Directement dans la barre de menus** : soit une seule icône qui ouvre un petit menu rapide, soit un indicateur dédié pour chaque appareil à côté de l’heure.
- **Alertes avant la panne sèche** : notifications macOS quand un appareil descend sous ton seuil (20 % par défaut), quand il commence à charger ou quand il est chargé à 100 %.
- **Historique intelligent** : graphiques **24 h** et **7 jours** pour suivre l’évolution de la batterie.
- **Détection automatique & mode « Set up »** : reconnaît des dizaines de marques (Logitech, Razer, SteelSeries, HyperX, Corsair, PlayStation, Nintendo, etc.) et propose un assistant de calibration pour les appareils inconnus.
- **Ultra-léger** : l’app fait seulement **600 Ko** (contre plus de 150 Mo pour une app Electron classique).
- **6 langues** : anglais, espagnol, chinois simplifié, hébreu (RTL), portugais et russe.
- **100 % hors-ligne** : aucun compte à créer, aucune donnée envoyée sur Internet.

### Installer avec le fichier `.dmg`
1. Télécharge **`Battery-Hub-macOS-2.1.4-arm64.dmg`** depuis les [Releases GitHub](https://github.com/one-DHia/battery-hub-macos/releases/latest).
2. Double-clique sur le fichier `.dmg` pour l’ouvrir.
3. Glisse **Battery Hub** dans le dossier **Applications**, puis lance-le.

> **Première ouverture (app non signée Apple Developer)**  
> Comme c’est un projet personnel gratuit, l’app n’est pas notarisée par Apple. Si macOS affiche un avertissement, fais un **clic droit → Ouvrir**, ou autorise-la dans **Réglages Système → Confidentialité et sécurité**.

### Autorisations demandées
- **Bluetooth** : uniquement pour lire le niveau de batterie de tes accessoires sans fil/BLE.
- **Surveillance de l’entrée** *(optionnel)* : parfois nécessaire pour certains claviers/récepteurs USB HID.
- **Notifications** : pour t’avertir quand la batterie est faible.

### Questions fréquentes
- **Est-ce que ça lit la batterie de mon iPhone / iPad / Apple Watch via iCloud / Localiser (Find My) ?**  
  Non. Apple ne propose aucune API publique pour ça. Seuls les appareils Apple *connectés localement* à ton Mac (AirPods, Beats, clavier/souris/trackpad Apple) sont lus automatiquement.
- **Est-ce que l’app tourne si je ferme la fenêtre ?**  
  Oui ! Elle se cache discrètement dans la barre de menus (et quitte le Dock) tant que les icônes de barre de menus sont activées.

---

## Partie 2 — Pour les développeurs (Technique)

### Architecture
L’application est découpée en deux couches strictes reliées par **UniFFI** :

```mermaid
flowchart LR
    subgraph Rust["crates/battery-hub-core (Rust)"]
        D["41 pilotes HID/série + generic"]
        H["Historique 600 pts / faux 0%"]
        E["Estimateur & Alertes"]
        S["Store JSON atomique"]
        C["Scanner calibration 30s"]
        W["Snapshot WidgetKit"]
    end

    subgraph Swift["app/Sources/BatteryHub (SwiftUI)"]
        M["AppModel (ObservableObject)"]
        P["IOPowerSources + IOBluetooth + CoreBluetooth GATT"]
        U["Dashboard, Charts, Flyout, Settings"]
        MB["NSStatusItem (liste / par appareil)"]
    end

    Rust <-->|"UniFFI (staticlib .a)"| M
    P --> M
    M --> U
    M --> MB
```

- **Aucun Electron, aucun Node.js, aucun `WKWebView`, aucun sous-processus Python.**
- **Empreinte** : `588 Ko` pour le binaire `Mach-O 64-bit arm64` strippé (`600 Ko` pour le `.app`, `478 Ko` pour le `.dmg`).
- **Cycle de vie macOS** : hybride dynamique (`NSApplication.ActivationPolicy.regular` quand la fenêtre est ouverte ou si la barre de menus est désactivée, `.accessory` quand réduite en barre de menus).
- **Bluetooth double mode** : passif (`IOPowerSources`, `IOKit` `AppleDeviceManagementHIDEventService`, `IOBluetoothDevice`) **+** actif (`CoreBluetooth` GATT `0x180F` et service custom `FFE0`).
- **Persistance** : `~/Library/Application Support/Battery Hub/battery-hub.json` (écriture atomique via `.tmp` + `rename`, sauvegarde `.corrupt.bak` en cas de JSON corrompu).

### Pilotes HID / série portés (41 protocoles)
Ordre d’auto-détection fidèle à `battery-hub` v2.1.4 :
`atk-serial`, `kraken-serial`, `compx`, `bytech-8k`, `kysona`, `mchose`, `mchose-mouse`, `sinowealth`, `beken`, `bitmouse`, `yjx`, `cherry`, `akko`, `rapoo`, `glorious-v2`, `rawm`, `gearhub`, `bytech`, `msi-gm41`, `bloody`, `darmoshark`, `cosmic-byte`, `zowie`, `turtle-beach`, `corsair-nxp`, `atk-holtek`, `rog-omni`, `hs6209`, `tabled` (SteelSeries, HyperX, Corsair, casques Logitech, JBL, Astro, Jabra, Poly, EPOS), `audeze`, `barracuda-x`, `logitech-f2`, `pulse3d`, `razer` (**93 appareils** générés depuis la table officielle OpenRazer), `inzone`, `inzone-serial`, `playstation`, `nintendo`, `controllers`, `elecom`, `hidpp` — plus `generic` pour les appareils calibrés.

### Compiler depuis les sources
Prérequis : macOS 14+ (Apple Silicon), **Rust `stable`**, et **Xcode Command Line Tools** (`swift`).

```bash
# 1. Lancer les tests unitaires et d'intégration Rust (25 tests)
cargo test --lib

# 2. Compiler le cœur Rust, générer les bindings UniFFI, compiler SwiftUI et créer Battery Hub.app
./scripts/build-app.sh

# 3. Générer le fichier .dmg et son empreinte SHA-256
./scripts/build-dmg.sh
```

> **Note Command Line Tools / WidgetKit**  
> Le build principal fonctionne **sans `Xcode.app`** (l’état UI utilise `ObservableObject` / `@Published` / `@StateObject` pour ne pas dépendre du plugin de macro `SwiftUIMacros`).  
> Le code de l’extension **WidgetKit** (`app/Sources/BatteryHubWidget`, formats Petit / Moyen / Grand lisant `widget-snapshot.json`) est inclus dans le dépôt ; pour compiler et enregistrer l’extension `.appex` signée dans le Centre de notifications macOS, ouvre le projet dans **Xcode**.

### Vérification d’intégrité du DMG (`v2.1.4`)
```bash
shasum -a 256 Battery-Hub-macOS-2.1.4-arm64.dmg
```
```text
0cf331179afeb5741f08012f47257f2060eeca9df8bc9a0f88e219cb5a1e46de  Battery-Hub-macOS-2.1.4-arm64.dmg
```

### Structure du dépôt
```text
battery-hub-macos/
├── Cargo.toml
├── crates/battery-hub-core/   # Cœur Rust + 41 pilotes HID/série + UniFFI
├── app/
│   ├── Package.swift          # Build SwiftPM sans Xcode
│   ├── Info.plist
│   └── Sources/
│       ├── BatteryHub/        # App SwiftUI, Platform/, State/, Views/, L10n
│       └── BatteryHubWidget/  # Extension WidgetKit (Small / Medium / Large)
├── scripts/
│   ├── build-app.sh           # Compilation complète + assemblage .app + codesign
│   └── build-dmg.sh           # Création du .dmg + SHA-256
└── docs/superpowers/          # Spec et plan d'implémentation
```

### Licence & crédits
Basé sur le projet open-source [battery-hub/battery-hub](https://github.com/battery-hub/battery-hub) (licence MIT).
