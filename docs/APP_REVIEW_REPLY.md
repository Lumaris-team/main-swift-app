# Réponse à App Review — guideline 2.1, version 1.0 (21)

À coller dans App Store Connect, en réponse au message **et** dans App Review Information → Notes. Compléter ou retirer chaque passage entre crochets : Apple doit pouvoir vérifier chaque phrase. Ne pas enregistrer les mots de passe dans ce fichier.

## Texte à envoyer

```
Hello,

Thank you for your review. Here is the requested information.

1. SCREEN RECORDING
Recorded on a physical [iPhone model] running iOS [version], starting from app launch: [attached / link].
It shows sign-in, tasks, a course chapter and its flashcards, the timetable, the AI assistant, Luma, LumaQuiz, settings and sign-out.
- Registration: the app has no account registration. Accounts are provided to users beforehand.
- Account deletion: because accounts cannot be created in the app, there is no in-app deletion flow. Users can request deletion at team@help.lumaris.fr.eu.org.
- User-generated content: there is no public feed, profile or messaging. In LumaQuiz, participants who have the 6-digit code of a private live quiz see each other's nicknames. [Describe reporting/blocking, or state what is available.]
- Paid content: [the app contains no purchase and no paid content / describe].

2. PURPOSE AND AUDIENCE
Lumaris is a study workspace for secondary-school students, mainly in France. School work is often spread across several tools. Lumaris brings together homework, deadlines, timetable, lessons, flashcards, quizzes and grades, so students can plan and revise in one place. A separate read-only space lets parents follow progress.

3. HOW TO ACCESS THE APP
Student account: [username] / [password]
Parent account: [username] / [password]
Both accounts contain fictional data and stay active during review.
- Without an account: login screen > "Découvrir" (offline guide), or "LumaQuiz" to join a quiz with a code.
- Tasks, subjects and timetable: main tabs after sign-in.
- Flashcards: open a subject, then a chapter.
- AI assistant and Luma: "Autres espaces" > "Assistant IA" or "Luma". The microphone is used only for voice requests.
- Settings and sign-out: "Autres espaces" > "Réglages" > "Compte et sécurité".
ÉcoleDirecte is optional and is not required to review the app. No sample file is needed.

4. EXTERNAL SERVICES
- Cloudflare (Workers, D1, Durable Objects, Vectorize, Workers AI, AI Gateway): hosting, database, authentication, AI and voice.
- AI providers, depending on the account configuration: [keep only those enabled: Google Gemini, Groq, OpenRouter, OpenAI, Anthropic, Hack Club AI].
- MEGA: optional file storage.
- ÉcoleDirecte: optional connection to the student's own school account.
- Apple Push Notification service: [notifications, if enabled in this build].
There is no advertising. [No payment processor is used in the app.]

5. REGIONAL DIFFERENCES
The app works the same way in all regions and its interface is in French. The optional ÉcoleDirecte connection is only useful to students whose school uses that service.

6. REGULATED INDUSTRY AND THIRD-PARTY MATERIAL
Lumaris does not operate in a highly regulated industry. Lessons and files are added by the user. ÉcoleDirecte is a third-party service: Lumaris is independent from its publisher, and students connect only with their own credentials to view their own data. [Attach the publisher's written authorization, or state that none is available.]

7. IN-APP PURCHASE
[This version offers no In-App Purchase. / List the products.]

Best regards,
[Name]
```

## Vidéo à enregistrer

Sur un vrai iPhone à jour, avec le build envoyé et le compte fictif. Activer Ne pas déranger, puis lancer l'enregistrement de l'écran **avant** d'ouvrir l'app.

1. Ouvrir Lumaris depuis l'écran d'accueil, puis « Découvrir ».
2. Se connecter.
3. Créer une tâche et la terminer.
4. Ouvrir une matière, un chapitre, puis réviser quelques flashcards.
5. Montrer le planning, les notes et les devoirs.
6. Poser une question à l'assistant IA, puis à Luma. Laisser apparaître la demande d'accès au micro.
7. Rejoindre un LumaQuiz avec un code.
8. Ouvrir Réglages → Compte et sécurité, puis se déconnecter.
9. Se connecter avec le compte parent et montrer l'espace en lecture seule.

## Points qui peuvent encore provoquer un refus

- **ÉcoleDirecte (5.2.2)** : sans autorisation écrite de l'éditeur, c'est le risque principal. L'app se présente en plus au service comme son application mobile. Solution la plus sûre sans autorisation : retirer cette connexion de la version iOS envoyée.
- **IA tierces (5.1.2)** : prévoir, avant le premier envoi, un écran qui nomme les fournisseurs et demande l'accord.
- **Lumaris Pro à 99 € (3.1.1)** : si l'app donne accès à des fonctions payées sur le site, vérifier si l'achat intégré est nécessaire.
- **Suppression du compte (5.1.1)** : l'absence de parcours se défend seulement tant que l'app ne permet pas de créer un compte ni n'y renvoie.
