# Mettre Lumaris sur l'App Store

État au 29 décembre 2026. Le code a été modifié sans compilation : la première étape est donc de compiler. Les textes de la fiche sont dans `APP_STORE.md` et repris plus bas.

## 1. À régler avant d'envoyer l'app

Ces points peuvent bloquer l'envoi ou provoquer un refus.

| Point | Pourquoi | Quoi faire |
|---|---|---|
| Lumaris Pro à 99 € | Une fonction numérique débloquée dans l'app doit en général passer par l'achat intégré (règle 3.1.1) | Ajouter l'achat intégré, ou n'afficher ni prix ni lien d'achat dans l'app et vérifier la règle applicable à ta situation |
| ÉcoleDirecte | L'app utilise un service tiers et se présente comme son app mobile (`EDMOBILE`). Règle 5.2.2 | Obtenir une autorisation écrite d'Aplim. C'est le risque de refus le plus sérieux |
| Envoi de données à des IA tierces | Règle 5.1.2 : le dire clairement et demander l'accord avant l'envoi | Ajouter un écran d'accord avant le premier usage de Luma et de l'assistant, avec le nom des fournisseurs |
| Suppression du compte | Obligatoire dans l'app si un compte peut y être créé (règle 5.1.1) | La création se fait sur le site ; prévoir quand même un accès à la suppression, il n'y en a pas aujourd'hui dans les réglages |

### Réactiver Temps d'écran après la v1

La v1 sort sans Temps d'écran : le code est conservé mais n'est pas compilé, et l'extension `LumarisDeviceActivity` n'est plus embarquée. Pour le remettre :

1. Obtenir Family Controls (Distribution) pour `com.danielersen.lumaris` et `com.danielersen.lumaris.activitymonitor`.
2. Cible Lumaris → Build Settings → Active Compilation Conditions : ajouter `SCREEN_TIME` en Debug et en Release.
3. Cible Lumaris → Signing & Capabilities : ajouter Family Controls.
4. Cible Lumaris → General → Frameworks, Libraries, and Embedded Content : ajouter `LumarisDeviceActivity.appex`.
5. Remettre Temps d'écran dans la description et les notes de revue.

## 2. Nettoyer Git

`UserInterfaceState.xcuserstate` est l'état de la fenêtre Xcode, réécrit en permanence. Le `.gitignore` l'exclut désormais, mais il reste suivi tant que ces commandes n'ont pas été lancées :

```bash
cd ~/Projets/Lumaris/main-swift-app
git rm -r --cached --ignore-unmatch Lumaris.xcodeproj/xcuserdata Lumaris.xcodeproj/project.xcworkspace/xcuserdata .DS_Store
git status
```

Les fichiers restent sur le Mac et disparaissent du dépôt au prochain commit.

## 3. Préparer le compte Apple

Sur developer.apple.com → Certificates, Identifiers & Profiles :

1. Identifiant `com.danielersen.lumaris` : activer App Groups, Associated Domains et Push Notifications.
2. Identifiant `com.danielersen.lumaris.watchkitapp` : App Groups et Push Notifications.
3. Extensions (`.widgets`, `.fileprovider`, `.macwidgets`, `.watchkitapp.widgets`) : App Groups. L'extension Safari `.safari` n'a besoin d'aucune capacité.
4. Keys → créer une clé APNs. Télécharger le fichier `.p8` (une seule fois possible) et noter son Key ID.

Installer ensuite la clé côté serveur, dans `crons-client-worker` :

```bash
npx wrangler secret put APNS_KEY_ID
npx wrangler secret put APNS_TEAM_ID
npx wrangler secret put APNS_AUTH_KEY
```

Le Team ID est `Q52JTDXG79`. La clé APNs doit appartenir à cette équipe.

## 4. Déployer les serveurs, dans cet ordre

1. `update-client-account`, puis lancer la synchronisation des bases : elle ajoute `device_tokens.audience`.
2. `crons-client-worker`
3. `ed_client_worker`
4. `main-client-worker`
5. `main-website`

Tant que l'étape 1 n'est pas faite, l'enregistrement d'un appareil parent est refusé volontairement : il recevrait sinon les alertes de l'élève.

## 5. Compiler et tester

Depuis le 28 avril 2026, l'envoi exige Xcode 26 ou plus récent avec les SDK 26.

1. Ouvrir `Lumaris.xcodeproj`, choisir un vrai iPhone, puis ⌘B et ⌘R : l'app Watch est compilée en même temps (composant watchOS nécessaire : Xcode → Settings → Components). Refaire de même avec `macos/LumarisMac.xcodeproj`.
2. Tester sur un vrai appareil :
   - Luma : voix audible, y compris en mode silencieux, et volume du téléphone inchangé ;
   - Luma : fermer puis rouvrir l'écran, la discussion revient si elle a moins de 5 heures ;
   - lien `https://lumaris.fr.eu.org/lumaquiz?code=123456` reçu dans Messages, connecté puis déconnecté ;
   - réglages de notifications élève et parent, puis une vraie nouvelle note.

Les liens LumaQuiz ne s'ouvrent dans l'app qu'une fois le site déployé et l'app réinstallée.

## 6. Créer la fiche commune dans App Store Connect

1. Mes apps → + → Nouvelle app. Cocher iOS **et** macOS, français, identifiant `com.danielersen.lumaris`, SKU `lumaris-ios`. Si la fiche iOS existe déjà, y ajouter la plateforme macOS.
2. L'Apple Watch n'a pas de case : elle est envoyée avec l'app iPhone.
3. Dans Informations sur l'app, relever l'« Apple ID » numérique et reporter le même numéro deux fois dans `main-website/wrangler.jsonc` (`APPLE_IOS_APP_ID` et `APPLE_MAC_APP_ID`) **le jour où l'app est disponible**. Le site active alors les boutons d'installation et la bannière de Safari.

### Textes prêts à coller

- **Nom** : Lumaris
- **Sous-titre** : Cours, tâches et révisions
- **Mots-clés** : `révisions,cours,devoirs,planning,notes,flashcards,organisation,étudiant,lycée,quiz`
- **Texte promotionnel** : Organise tes cours, tes tâches et tes révisions dans un espace de travail conçu pour apprendre.
- **Catégories** : Éducation, puis Productivité
- **Description** : reprendre celle de `APP_STORE.md` et ajouter :

> **Reste au courant**
> - Reçois une alerte pour une nouvelle note, un cours annulé ou un cours modifié.
> - Choisis les alertes utiles depuis les réglages.

- **URL d'assistance** : une page publique avec un moyen de contact, à créer
- **URL de confidentialité** : `https://lumaris.fr.eu.org/security`

### Captures

Les faire sur la version envoyée, avec un compte fictif (dans le simulateur : ⌘S).

| Appareil | Taille en pixels |
|---|---|
| iPhone 6,3 pouces | 1206 × 2622 |
| iPhone 6,9 pouces | 1320 × 2868 |
| iPad 13 pouces | 2064 × 2752 |
| Mac | 2880 × 1800 |
| Apple Watch | 416 × 496 (Series 10 à 12) ou une autre taille acceptée, la même partout |

Les sources consultées ne s'accordent pas sur la taille d'iPhone obligatoire : préparer les deux évite tout blocage. Ordre conseillé : accueil, tâches, chapitre avec flashcards, planning, notes, Luma, widgets.

### Confidentialité

Déclarer au minimum, liés à l'utilisateur, sans suivi et pour le fonctionnement de l'app : identifiant utilisateur, identifiant d'appareil (notifications), contenu de l'utilisateur, photos importées et données audio. Les fichiers `PrivacyInfo.xcprivacy` contiennent la même liste : garder les deux identiques. Vérifier aussi l'e-mail et le nom s'ils sont enregistrés par le compte.

### Notes pour l'équipe de revue

```
Lumaris est un espace de travail pour les élèves.

Compte de démonstration : [identifiant] / [mot de passe]
Compte parent : [identifiant] / [mot de passe]

- Sans compte : écran de connexion > Découvrir.
- LumaQuiz : écran de connexion > LumaQuiz, sans compte.
- Luma : onglet Autres > Luma. Le micro sert uniquement à la reconnaissance vocale.
- ÉcoleDirecte est facultatif. Les données du compte de démonstration sont fictives.
- Extension Safari « Lumaris ED Connect » (facultative) : elle agit uniquement sur lumaris.fr.eu.org et permet à l'élève de connecter son propre compte ÉcoleDirecte au site. L'activer dans Réglages > Apps > Safari > Extensions.
```

Les identifiants se saisissent dans App Store Connect, jamais dans ce fichier.

## 7. Envoyer

1. Dans Xcode : Any iOS Device → Product → Archive (contient l'app Watch). Puis `macos/LumarisMac.xcodeproj` : Any Mac → Product → Archive. Chaque archive est envoyée séparément, vers la même fiche.
2. Organizer → Validate App, corriger, puis Distribute App → App Store Connect.
3. Répondre à la question sur le chiffrement selon l'usage réel de l'app.
4. TestFlight : installer cette version et refaire les tests du point 5. Les notifications passent alors par le serveur Apple de production.
5. Choisir la version dans la fiche, remplir la classification par âge, puis Ajouter pour vérification.
6. Augmenter `CURRENT_PROJECT_VERSION` avant chaque nouvel envoi.

## 8. Sécurité à traiter

- `Config.appLoginKey` est écrite dans le code de l'app. Toute personne qui lit le dépôt ou l'app peut l'extraire et éviter Turnstile à la connexion. Elle ne doit pas compter comme une protection : la remplacer par App Attest, puis changer la clé.
- `.updater-token` est stocké en clair à la racine de `Lumaris`. Ses droits sont corrects (lecture par toi seul), mais le déplacer dans le Trousseau est plus sûr.
- Cette passe n'est pas un audit de sécurité complet.
