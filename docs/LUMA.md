# Luma sur iPhone

Luma est une seule conversation vocale dans l’onglet **Autres**. Elle partage l’historique D1 avec le site et peut passer en chat depuis le menu de la conversation. Le widget d’écran d’accueil ouvre Luma et commence l’écoute; le widget n’existe pas sur l’écran verrouillé.

## Voix

- Speech reconnaît le français; AVAudioEngine active `voiceChat` et le traitement vocal du micro pour atténuer l’écho et le bruit ambiant.
- AVSpeechSynthesizer choisit une voix française féminine enrichie quand iOS en propose une, puis retombe sur une voix `fr-FR` installée.
- Les permissions micro et reconnaissance vocale sont demandées au premier usage et décrites dans les propriétés de confidentialité iOS.
- **Écoute seule** garde le micro ouvert, accumule les phrases après les silences et ne lance pas de tour IA avant le déverrouillage. Au déverrouillage, Luma traite ce qui a été entendu.
- **Voix coupée** désactive la synthèse, sans couper le micro. Le choix est mémorisé sur le compte et repris sur le site.
- Pendant qu’une réponse est préparée ou lue, le moteur de reconnaissance est arrêté. Il ne redémarre qu’après la fin complète de la synthèse, ou dès que la réponse est prête si la voix est coupée.

## Îlot dynamique

Quand une session vocale est active, l’activité en direct affiche uniquement la projection animée du ruban de Möbius. Elle n’embarque ni réponse, ni texte dicté, ni commande. Touchez l’activité pour la fermer; son deep link arrête l’écoute, la synthèse vocale et l’activité. Le verrouillage iOS déclenche la même fermeture. Le widget de lancement est limité aux familles d’écran d’accueil (`systemSmall` et `systemMedium`), sans famille de l’écran verrouillé.

Les cinq palettes sont partagées via `luma.appearance` dans les préférences Workspace. L’app copie la valeur vers le groupe App pour le rendu de l’activité/widget; le site et l’app relisent la valeur partagée du compte.
