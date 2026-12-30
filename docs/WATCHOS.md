# Lumaris sur Apple Watch

## Ce que montre l’app

L’accueil garde les informations utiles à portée de poignet : le cours en cours ou le suivant, les tâches dues aujourd’hui, les devoirs ouverts, les cartes à réviser, la prochaine évaluation et les dernières notes. Les pages de devoir et de note s’ouvrent pour afficher leur contenu et leurs détails disponibles. Les tâches peuvent être cochées depuis la montre.

Le planning présente les cours synchronisés à venir ainsi que les annulations ÉcoleDirecte. L’app ne reprend pas les outils qui demandent un grand écran, comme le grapheur, l’éditeur de cours ou la traduction.

## Complications et Smart Stack

Dans la galerie des widgets Apple Watch, Lumaris propose :

- **Aujourd’hui** : tâches dues et devoirs ouverts ;
- **Tâches** : compteur et premiers intitulés ;
- **Notes** : dernière note et moyenne ;
- **Révision** : cartes dues ;
- **Devoirs** : nombre restant et premier devoir ;
- **Cours du jour** et **Prochain cours** : horaires et salle ;
- **Pomodoro** : compte à rebours d’une séance ou d’une pause.

Les widgets proposent les présentations circulaire, rectangulaire et en ligne, ainsi qu’une variante d’angle lorsque le cadran le permet. Toucher un widget ouvre la rubrique correspondante dans Lumaris.

## Pomodoro

Le minuteur de la montre démarre une séance de concentration de 25 minutes ou une pause de 5 minutes. Il peut être mis en pause, repris ou arrêté. Son échéance et sa progression s’affichent dans la complication Pomodoro, et une notification locale signale la fin si les notifications sont autorisées. La séance est locale à la montre ; elle ne démarre pas le minuteur de l’iPhone ou du Mac.

## Connexion et actualisation

La première ouverture demande le compte Lumaris. L’app utilise le trousseau de la montre pour la session. Après connexion, elle charge les données du compte et prépare le snapshot utilisé par les widgets. L’accueil peut être tiré vers le bas pour relancer le chargement. Les widgets affichent le dernier snapshot disponible et n’effectuent pas eux-mêmes de requête réseau.

Pour compiler le projet depuis la racine `main-swift-app` :

```sh
xcodebuild -project Lumaris.xcodeproj -target LumarisWatch \
  -sdk watchsimulator CODE_SIGNING_ALLOWED=NO build
```

L’app Watch est embarquée dans l’app iPhone (cibles `LumarisWatch` et `LumarisWatchWidgets` de `Lumaris.xcodeproj`) et part avec elle sur l’App Store. Ses identifiants sont `com.danielersen.lumaris.watchkitapp` et `com.danielersen.lumaris.watchkitapp.widgets`. Ses numéros de version et de build doivent rester identiques à ceux de l’iPhone.

L’icône de la montre est `watchos/watch/WatchIcon.icon` (Xcode 26 ou ultérieur) : logo à 68 % sur fond noir. La taille se règle avec `scale` dans `icon.json`, ou dans Icon Composer.

L’ancien projet `watchos/LumarisWatch.xcodeproj` n’est plus utilisé. Le projet exige watchOS 10 ou ultérieur.
