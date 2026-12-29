# Lumaris pour macOS

L’application Mac utilise une barre latérale native pour ouvrir l’accueil, les tâches, les matières et chapitres, les notes et devoirs ÉcoleDirecte, le planning, l’assistant IA, les fichiers, les sites favoris, les outils et les réglages. Elle partage l’authentification et les clients réseau de `SharedCore` avec les autres apps Apple.

## Espace de travail

- **Tâches** : listes organisées, détails, récurrences, édition, attributs et corbeille.
- **Matières** : chapitres, contenu, méthodes d’apprentissage, flashcards, questions à l’assistant IA, graphiques et création de LumaQuiz depuis un cours.
- **Notes ÉcoleDirecte** : liste chronologique ou tableau, moyennes et fiche détaillée quand les informations sont fournies par le miroir du compte.
- **Devoirs ÉcoleDirecte** : filtres par jour, regroupements par date, matière ou type et affichage du contenu complet.
- **Planning** : emploi du temps et annulations synchronisés depuis le worker du compte.
- **Luma** : conversation native dédiée, lecture des espaces D1, annonce des actions et politiques d’écriture (lecture seule, confirmation interface/orale, enregistrement direct contrôlé) avec niveau d’initiative synchronisé.
- **Assistant IA** : conversations, catégories, choix de modèle, quota affiché et préférences de présentation.
- **Fichiers et sites** : accès aux fichiers MEGA du compte et à ses sites favoris.

## Outils

La calculatrice conserve son historique dans Lumaris. Le convertisseur charge son catalogue de l’API du compte. Le traducteur propose la traduction intégrée à macOS 15 et ultérieur ou Gemini, selon le réglage de traduction du compte; le texte ne part vers Gemini que lorsque la traduction est demandée.

Le grapheur accepte plusieurs séries de fonctions, suites explicites et récurrentes, valeurs manuelles, courbes paramétriques et polaires. Il trace les dérivées, les primitives, les intégrales, les tangentes, les sécantes, les racines, extrema, inflexions, intersections et escaliers de récurrence. Les formules sont analysées avec un parseur borné, sans exécuter de code arbitraire. Chaque graphique peut porter un titre et des explications, être enregistré dans une matière avec contrôle de révision côté worker, ou être exporté et importé au format Lumaris partagé avec le site.

LumaQuiz se crée depuis une matière ou un chapitre. Sur Mac, l’écran natif règle le nombre et le type de questions, la difficulté et le temps de réponse; le correcteur des réponses rédigées peut utiliser un fournisseur et un modèle configurés. L’écran de résultat garde le lien hôte privé et propose un code, une invitation publique, le partage macOS et l’aperçu joueur.

Le Pomodoro conserve sa séance par compte. Son widget reprend le compte à rebours, y compris une séance suspendue.

## Widgets Mac

Les widgets du bureau et du Centre de notifications couvrent aujourd’hui, les tâches, notes, révisions, devoirs, contrôles, planning, prochain cours, annulations, nouvelles notes, moyennes, retards et tableau de bord. « Demain », « Ma semaine », « Accès rapide » et « Pomodoro » complètent l’ensemble. Les liens ouvrent la section correspondante dans Lumaris.

Les widgets lisent le dernier instantané du groupe App Group. Ouvrir Lumaris et laisser terminer une synchronisation pour actualiser les données de compte. Le Pomodoro met son état à jour à chaque action, sans attendre la synchronisation du workspace.

## Vérification et version minimale

La cible Mac est macOS 14 ou ultérieur. La traduction Apple est proposée sur macOS 15 ou ultérieur; Gemini reste disponible si la traduction système ou la paire de langues n’est pas accessible.

Compiler dans Xcode :

```sh
xcodebuild -project macos/LumarisMac.xcodeproj -scheme LumarisMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

Le schéma de projet synchronise les fichiers des dossiers `macos/mac/`, `macos/macwidgets/`, `Shared/` et `SharedCore/`.
