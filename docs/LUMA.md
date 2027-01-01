# Luma sur iPhone

Luma est un assistant vocal dans l’onglet **Autres**. Elle partage ses discussions avec le site et peut passer en chat depuis le menu de la conversation. Le widget d’écran d’accueil ouvre Luma et commence l’écoute; le widget n’existe pas sur l’écran verrouillé.

## Voix

- Speech reconnaît le français. Luma n’utilise ni le mode appel (`voiceChat`) ni le traitement vocal du micro, car ils modifient le niveau sonore de l’appareil. L’écho est évité en libérant le micro avant chaque lecture.
- La lecture utilise la catégorie `playback` avec `mixWithOthers` : la voix reste audible en mode silencieux, sans toucher au volume ni au son des autres apps.
- La synthèse passe par le service vocal Luma commun à toutes les plateformes : une seule voix, générée côté serveur puis lue en mémoire par l’app. Si elle est indisponible, la réponse reste affichée; aucune autre voix ne la remplace.
- Pendant la recherche, Luma dit une première phrase (`LumaPhrases`), gardée dans le cache de l’appareil pour partir tout de suite. Si l’audio arrive après la réponse, elle reste silencieuse.
- Pendant la réflexion, la galaxie tourne autour d’un seul axe, tiré au hasard et conservé jusqu’à la réponse.
- Les permissions micro et reconnaissance vocale sont demandées au premier usage et décrites dans les propriétés de confidentialité iOS.
- **Écoute seule** garde le micro ouvert, accumule les phrases après les silences et ne lance pas de tour IA avant le déverrouillage. Au déverrouillage, Luma traite ce qui a été entendu.
- **Voix coupée** désactive la synthèse, sans couper le micro. Le choix est mémorisé sur le compte et repris sur le site.
- Dans l’espace parent, Luma est strictement en lecture seule. La conversation reste en mémoire vive pendant l’ouverture de l’écran et ne rejoint ni l’historique, ni Gateway, ni Vectorize.
- Pendant qu’une réponse est préparée ou lue, le moteur de reconnaissance est arrêté. Il ne redémarre qu’après la fin complète de la synthèse, ou dès que la réponse est prête si la voix est coupée.

## Îlot dynamique

Quand une session vocale est active, l’activité en direct affiche uniquement la projection animée du ruban de Möbius. Elle n’embarque ni réponse, ni texte dicté, ni commande. Touchez l’activité pour la fermer; son deep link arrête l’écoute, la synthèse vocale et l’activité. Le verrouillage iOS déclenche la même fermeture. Le widget de lancement est limité aux familles d’écran d’accueil (`systemSmall` et `systemMedium`), sans famille de l’écran verrouillé.

Les cinq palettes sont partagées via `luma.appearance` dans les préférences Workspace. L’app copie la valeur vers le groupe App pour le rendu de l’activité/widget; le site et l’app relisent la valeur partagée du compte.

## Écritures et initiative

La page **Réglages de Luma** réunit l’apparence, les autorisations et le nombre de questions des parents. Elle propose quatre modes synchronisés avec le site : lecture seule, confirmation dans l’interface, confirmation orale et enregistrement direct. Même en enregistrement direct, Luma annonce d’abord l’espace consulté, attend le contrôle indépendant du worker puis déclenche automatiquement la confirmation technique; les suppressions, secrets et données d’authentification restent bloqués. Le niveau d’initiative (guidée, équilibrée ou étendue) indique si Luma doit demander les labels, méthodes et dates ou proposer des valeurs raisonnables. Les schémas D1 peuvent être consultés avant une tâche, un événement ou une évaluation afin d’expliquer tous les champs utiles.
