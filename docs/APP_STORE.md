# Dossier App Store — Lumaris pour iPhone

Ce document est un brouillon de travail pour préparer la fiche App Store Connect. Il décrit les fonctions présentes dans l’app iOS du dépôt ; les champs entre crochets doivent être renseignés par l’équipe avant soumission. Ne publiez pas une adresse privée ni des identifiants de test dans les métadonnées publiques.

## Métadonnées proposées

| Champ | Proposition |
|---|---|
| Nom | **Lumaris** |
| Sous-titre | **Cours, tâches et révisions** |
| Texte promotionnel | Organise tes cours, tes tâches et tes révisions dans un espace de travail conçu pour apprendre. |
| Catégorie principale | Éducation |
| Catégorie secondaire | Productivité, à confirmer dans App Store Connect |
| URL d’assistance | **À renseigner** avec une page publique de support Lumaris |
| URL de confidentialité | **À renseigner** avec la notice correspondant au déploiement soumis |
| Mots-clés | `révisions, cours, devoirs, planning, notes, flashcards, organisation, étudiant` |

### Description

Lumaris rassemble ton espace de travail scolaire dans une seule app : organise tes tâches, retrouve tes cours et révise tes chapitres sans perdre le fil.

**Organise ton travail**
- Crée et trie tes tâches par échéance, matière, priorité, type ou dossier.
- Consulte ton planning et garde les échéances importantes à portée de main.
- Utilise les widgets iPhone pour retrouver rapidement les tâches, les cours et les révisions.

**Apprends à ton rythme**
- Range tes leçons et tes ressources par matière et par chapitre.
- Prépare des cartes de révision et retrouve celles à revoir.
- Utilise l’assistant IA et les outils d’étude disponibles dans ton espace Lumaris. Les modèles proposés dépendent de la configuration de l’instance.

**Retrouve tes informations ÉcoleDirecte**
- Consulte les notes avec leur matière, leur période et leurs détails disponibles.
- Retrouve les devoirs par jour, matière ou type, avec leur contenu lorsqu’il est transmis par ÉcoleDirecte.
- Consulte le planning et les fichiers accessibles depuis ton compte.
- La connexion ÉcoleDirecte est facultative et s’effectue depuis l’app.
- Les requêtes directes vers ÉcoleDirecte peuvent être suspendues depuis les réglages, pour une durée choisie ou jusqu’à réactivation manuelle ; les données déjà synchronisées restent accessibles.

**Accès rapide sur iPhone**
- L’Activité en direct peut afficher le prochain cours et le compte à rebours d’un Pomodoro.
- Les raccourcis et les widgets ouvrent les sections correspondantes de Lumaris.
- L’emplacement Lumaris peut être activé dans l’app Fichiers pour accéder aux sources de fichiers prises en charge.

Certaines fonctions nécessitent une connexion Internet, un compte Lumaris ou la connexion au service externe correspondant. La disponibilité des données, des modèles IA et des sources de fichiers dépend des services configurés et des autorisations du compte.

### Nouveautés proposées

Les notes disposent maintenant d’un affichage en liste ou en tableau et ouvrent une fiche détaillée. Les devoirs affichent leur matière et leur contenu, avec regroupement par jour, matière ou type. L’Îlot dynamique et l’écran verrouillé peuvent afficher le minuteur Pomodoro, en plus de l’activité du prochain cours.

Adapter ce texte aux changements réellement inclus dans le binaire envoyé à la revue.

## Images et aperçu de l’app

Préparer des captures réelles de la version soumise, en français et sans données personnelles :

1. Tableau de bord et widgets iPhone.
2. Tâches regroupées par échéance.
3. Chapitre avec contenu et cartes de révision.
4. Notes en liste, puis notes en tableau.
5. Fiche détaillée d’une note.
6. Devoirs filtrés par jour et fiche avec contenu.
7. Planning avec l’Activité en direct du prochain cours.
8. Pomodoro dans l’Îlot dynamique et sur l’écran verrouillé.
9. Emplacement Lumaris dans l’app Fichiers.

Utiliser des données fictives ou une session de démonstration autorisée. Garder les captures cohérentes avec les appareils et versions indiqués dans App Store Connect. Les captures, aperçus et textes doivent représenter fidèlement l’expérience livrée. [Règles de revue Apple](https://developer.apple.com/app-store/review/guidelines/) · [Téléverser des captures et aperçus](https://developer.apple.com/help/app-store-connect/manage-app-information/upload-app-previews-and-screenshots/) · [Spécifications des captures](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

## Notes destinées à l’équipe de revue

À compléter avec des étapes reproductibles sur une installation propre :

- **Compte de démonstration Lumaris :** [à fournir si la connexion est nécessaire à la revue].
- **Étapes de connexion :** [indiquer l’écran et les actions, sans transmettre de mot de passe dans ce fichier public].
- **Démo sans compte :** ouvrir Lumaris puis choisir « Découvrir sans compte » si cette entrée est incluse dans le binaire envoyé.
- **Activités en direct :** ouvrir **Réglages → Écran verrouillé**, activer l’option souhaitée, puis démarrer un Pomodoro ou utiliser une journée contenant un prochain cours.
- **Fichiers :** après connexion, ouvrir Fichiers → Explorer → Modifier les emplacements et activer Lumaris. La disponibilité dépend de la configuration du compte.
- **Services externes :** les fonctions ÉcoleDirecte, IA et fichiers peuvent nécessiter les comptes ou services correspondants ; expliquer à la revue le parcours de démonstration disponible dans cette version.

Ne pas fournir de vrais identifiants ÉcoleDirecte ou des données d’un élève. Si une fonction centrale ne peut pas être revue sans service externe, joindre des instructions de test ou une démonstration isolée sans données personnelles.

## Liste de vérification avant soumission

- [ ] Vérifier le nom, le sous-titre, la description, les mots-clés et les nouveautés contre le binaire final.
- [ ] Renseigner une URL d’assistance publique et la méthode de contact correspondante.
- [ ] Publier la notice de confidentialité adaptée aux services, workers, fournisseurs IA et sources de fichiers effectivement activés.
- [ ] Déclarer dans App Store Connect les données collectées ou liées à l’utilisateur, leur usage et les SDK présents dans le binaire. Contrôler la déclaration après toute modification des fournisseurs ou du backend. [Confidentialité de l’app](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/) · [Référence des détails de confidentialité](https://developer.apple.com/help/app-store-connect/reference/app-information/app-privacy/)
- [ ] Vérifier les demandes de permission, les descriptions d’usage et les parcours de refus, notamment pour notifications et Activités en direct si elles sont activées.
- [ ] Fournir un compte de revue et des instructions seulement si nécessaires ; s’assurer qu’ils restent valides durant toute la revue.
- [ ] Contrôler l’âge, les droits sur les contenus, les liens, les captures, la version, le numéro de build et la signature dans App Store Connect.
- [ ] Vérifier le parcours de suppression de compte et les liens de gestion de compte selon les méthodes de création de compte réellement proposées dans cette version.
- [ ] Vérifier la disponibilité régionale, les langues et les éventuelles fonctions d’achat avant de les mentionner.

Cette liste est une préparation interne et ne remplace pas la vérification des règles Apple en vigueur au moment de la soumission.
