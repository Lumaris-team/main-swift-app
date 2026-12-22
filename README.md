# Lumaris — apps Apple (iOS · watchOS · macOS)

L’application iPhone réunit le tableau de bord, les tâches, les cours, les révisions, le planning, les fichiers et l’assistant. Elle utilise les workers Cloudflare du compte.

Avant la connexion, « Découvrir sans compte » ouvre une démo et un catalogue hors ligne. Une partie LumaQuiz se rejoint dans le navigateur, sur le worker du créateur, avec le code et un pseudo.

## Projets

| Dossier | Plateforme | Contenu |
|---|---|---|
| `Lumaris.xcodeproj` | iOS 17+ | App complète + widgets iOS (`src/`, `widgets/`, `Shared/`) |
| `watchos/LumarisWatch.xcodeproj` | watchOS 10+ | App simplifiée (login, listes) + widgets Smart Stack / complications (`watch/`, `watchwidgets/`) |
| `macos/LumarisMac.xcodeproj` | macOS 14+ | App complète (sidebar, menus ⌘N/⌘R, Settings) + widgets bureau/Notification Center (`mac/`, `macwidgets/`) |
| `SharedCore/` | toutes | Code plateforme-neutre partagé par watchOS et macOS (Config, JSON, Keychain, Auth, APIClient, WorkspaceStore, WidgetSync…) |

## Guide hors ligne

Le fichier `src/Guide.json` est une ressource du bundle iOS. Depuis le dépôt voisin `main-website`, lancer `node scripts/guide.mjs --ios` après toute modification des rubriques ou des méthodes. `src/Views/DiscoveryView.swift` lit le guide et contient les exercices d’exemple, sans accès aux données du compte.

## Session et données locales

Les applications natives utilisent le formulaire de connexion de l’app et le trousseau Apple. Le client renouvelle les jetons à la demande. Les fichiers du miroir local sont classés par compte. Une première synchronisation en ligne est nécessaire pour remplir le miroir après la mise à jour. Les anciens fichiers sans identifiant de compte ne sont pas réimportés.

Sur iPhone, le tableau de bord affiche les échéances et ouvre les fiches de tâches. Les modules métier se trouvent dans `src/Views`, les clients réseau et les données locales dans `src/Core`. Les versions Mac et montre utilisent `SharedCore`.

## Compilation locale

```sh
xcodebuild -project Lumaris.xcodeproj -scheme Lumaris -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project macos/LumarisMac.xcodeproj -scheme LumarisMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project watchos/LumarisWatch.xcodeproj -scheme LumarisWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Pour une installation sur appareil, vérifier la signature et les groupes d’applications dans Xcode, notamment pour le partage de données avec les widgets. Les notifications APNs restent désactivées dans le projet iOS.
