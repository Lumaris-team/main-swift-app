# Lumaris — apps Apple (iOS · watchOS · macOS)

L’application iPhone réunit le tableau de bord, les tâches, les cours, les révisions, le planning, les fichiers et l’assistant. Elle utilise les workers Cloudflare du compte.

Avant la connexion, « Découvrir sans compte » ouvre une démo et un catalogue hors ligne. Une partie LumaQuiz se rejoint dans le navigateur, sur le worker du créateur, avec le code et un pseudo.

## Projets

| Dossier | Plateforme | Contenu |
|---|---|---|
| `Lumaris.xcodeproj` | iOS 17+ | App, widgets et extension Fichiers (`src/`, `widgets/`, `Shared/`, `FileProvider/`, `FileShared/`) |
| `watchos/LumarisWatch.xcodeproj` | watchOS 10+ | App compacte (cours, tâches, devoirs, notes, révision, Pomodoro) + complications (`watch/`, `watchwidgets/`) |
| `macos/LumarisMac.xcodeproj` | macOS 14+ | App complète (sidebar, menus ⌘N/⌘R, Settings) + widgets bureau/Notification Center (`mac/`, `macwidgets/`) |
| `SharedCore/` | toutes | Code plateforme-neutre partagé par watchOS et macOS (Config, JSON, Keychain, Auth, APIClient, WorkspaceStore, WidgetSync…) |

## Guide hors ligne

Le fichier `src/Guide.json` est une ressource du bundle iOS. Depuis le dépôt voisin `main-website`, lancer `node scripts/guide.mjs --ios` après toute modification des rubriques ou des méthodes. `src/Views/DiscoveryView.swift` lit le guide et contient les exercices d’exemple, sans accès aux données du compte.

## Session et données locales

Les applications natives utilisent le formulaire de connexion de l’app et le trousseau Apple. Le client renouvelle les jetons à la demande. Les fichiers du miroir local sont classés par compte. Une première synchronisation en ligne est nécessaire pour remplir le miroir après la mise à jour. Les anciens fichiers sans identifiant de compte ne sont pas réimportés.

Sur iPhone, le tableau de bord affiche les échéances et ouvre les fiches de tâches. Les modules métier se trouvent dans `src/Views`, les clients réseau et les données locales dans `src/Core`. Les versions Mac et montre utilisent `SharedCore`.

## Application macOS

Le guide de l’application Mac, de ses vues et de ses widgets est dans [docs/MACOS.md](docs/MACOS.md). La version Mac utilise une navigation native à trois zones, les menus clavier, les données du même compte Lumaris, les outils de traduction et de graphe, la création LumaQuiz et un groupe partagé avec ses widgets.

## Application watchOS

Le guide de l’app Apple Watch, de ses complications et de son minuteur Pomodoro est dans [docs/WATCHOS.md](docs/WATCHOS.md). Les complications utilisent le dernier snapshot synchronisé dans le groupe partagé de la montre ; ouvrir Lumaris puis tirer la liste d’accueil vers le bas pour actualiser les données.

## ÉcoleDirecte dans Autres

Notes et Devoirs sont deux entrées distinctes. Les notes se consultent en liste chronologique ou en tableau ; toucher une note ouvre sa fiche avec le résultat, la période, le barème, le coefficient, les indicateurs de moyenne de classe, la date de saisie et le commentaire lorsqu’ils sont disponibles. Les devoirs affichent la matière, l’échéance et un aperçu du contenu. Ils peuvent être regroupés par jour, matière ou type, filtrés avec les pastilles de date, puis ouverts pour lire le contenu complet.

Le snapshot partagé avec les widgets conserve ces champs dans le groupe App Group local. Pour les devoirs reconstruits depuis le miroir `ed_homeworks`, `ed_client_worker` réinjecte le titre et la matière normalisés dans la réponse que l’app sait lire.

## Lumaris dans Fichiers sur iPhone

Après connexion au compte élève, ouvrir Fichiers, puis **Explorer → ••• → Modifier → Emplacements → Lumaris**. Selon la version d’iOS, toucher directement Lumaris et accepter l’activation suffit. Dans Lumaris → Fichiers, le bouton en haut à gauche permet de redemander la connexion de l’emplacement.

| Dossier | Actions depuis Fichiers |
|---|---|
| MEGA | Parcourir, ouvrir, copier, créer un dossier et importer un nouveau fichier |
| Cloud ÉcoleDirecte | Même fonctionnement dans les dossiers où l’élève peut écrire |
| Espaces de travail | Consulter et copier les documents des espaces accessibles, sans adhésion automatique |

Les fichiers existants restent en lecture seule. La commande Renommer, lorsqu’elle est proposée, modifie uniquement le nom affiché sur cet iPhone. Les alias disparaissent à la déconnexion. Les modifications distantes et suppressions se font dans Lumaris selon les droits de la source. Pour un nouvel envoi, prévoir moins de 64 Mio, formulaire compris.

Les fichiers sont récupérés à la demande. iOS gère les copies téléchargées. Si une session expire, rouvrir Lumaris et, si nécessaire, reconnecter ÉcoleDirecte depuis le planning. La déconnexion retire le rattachement au compte. Les copies enregistrées ailleurs par l’utilisateur restent indépendantes.

[Emplacements](docs/ios-files-locations.png) · [Dossiers du compte](docs/ios-files-lumaris.png) — captures du simulateur avec une session fictive.

### Installation et vérification

Utiliser des profils Apple couvrant l’app et l’extension `com.danielersen.lumaris.fileprovider`, avec le groupe `group.fr.lumaris.shared` sur les deux cibles. Installer sur la même instance les versions compatibles de `authentication-client-worker`, `mega-client-worker`, `ed-client-worker`, puis `main-client-worker`. Le site et l’app doivent pointer vers cette instance. Le symbole d’application est fourni par l’app iOS.

Les vérifications locales ci-dessous couvrent les trois sources, l’encodage des chemins, les collisions de noms et les droits des dossiers.

```sh
swiftc FileShared/DriveAccess.swift FileProvider/DriveItem.swift Tests/FileProviderTests.swift -o /tmp/lumaris-file-tests
/tmp/lumaris-file-tests
```

## Compilation locale

```sh
xcodebuild -project Lumaris.xcodeproj -scheme Lumaris -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project macos/LumarisMac.xcodeproj -scheme LumarisMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project watchos/LumarisWatch.xcodeproj -scheme LumarisWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Pour une installation sur appareil, vérifier la signature et les groupes d’applications dans Xcode, notamment pour le partage de données avec les widgets. Les notifications APNs restent désactivées dans le projet iOS.

## Widgets iPhone

[Aperçu sombre](docs/widgets-sombre.png) · [Aperçu clair](docs/widgets-clair.png) — rendus SwiftUI avec des données d’exemple.

Le planning et le tableau de bord utilisent le grand format. « Demain » existe en carré et en rectangle et résume les heures de début et de fin, le nombre de cours et leur durée totale. « Ma semaine » montre la répartition des tâches sur sept jours, avec un losange les jours de contrôle. « Accès rapide » ouvre la création de tâche, les jeux de révision, le planning ou l’assistant. Les widgets de cours, contrôle, tâches et révisions proposent aussi des variantes pour l’écran verrouillé.

Ouvrir l’app et charger les données du compte avant d’ajouter les widgets. Les widgets utilisent la dernière synchronisation de l’app. Les débuts et fins de cours et les changements de jour sont planifiés à partir de ces données. iOS garde la main sur les actualisations. Si un ancien format n’est plus proposé, retirer le widget et choisir un des nouveaux formats.

Ce test vérifie les horaires, le passage à l’heure d’été, les annulations et les liens. Il se lance depuis la racine du dépôt Apple.

```sh
swiftc Shared/WidgetSnapshot.swift Shared/WidgetDestination.swift Tests/WidgetTimelineTests.swift -o /tmp/lumaris-widget-tests
/tmp/lumaris-widget-tests
```

## Activités en direct

Lumaris propose une Activité en direct pour le prochain cours et une autre pour le minuteur Pomodoro. Le prochain cours apparaît autour de son horaire selon le réglage de l’app ; le Pomodoro affiche le compte à rebours d’une séance ou d’une pause active. Chaque activité a son interrupteur dans **Réglages → Écran verrouillé** et s’ouvre vers la vue correspondante. iOS garde le contrôle de leur autorisation et de leur durée d’affichage. Les activités n’affichent ni identifiant de compte ni contenu privé.

## Préparation App Store

Le brouillon de fiche, les notes de revue et la liste des éléments à renseigner dans App Store Connect sont dans [docs/APP_STORE.md](docs/APP_STORE.md). Les captures et métadonnées doivent correspondre à la version soumise. Vérifier également les déclarations de confidentialité à partir des flux réellement activés pour cette version.
