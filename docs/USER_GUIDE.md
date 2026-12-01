# Guide d'utilisation — plugin-plugin

plugin-plugin construit des plugins Claude Code à son propre modèle, écrit règle par règle dans `docs/MODEL.md`, du cadrage à la publication dans la marketplace `soon`. Les décisions sont les vôtres ; plugin-plugin les prépare, les trace et refuse d'avancer sans elles.

## Principes

- **Rien n'est approuvé implicitement.** Un document de cadrage, un lancement payant, un geste vers GitHub : chacun attend votre accord, et l'accord est consigné.
- **Une question à la fois**, posée en texte, avec une recommandation motivée en tête. Le skill s'arrête ensuite ; répondez dans la conversation.
- **Aucun résultat sans sa commande.** Chaque étape est réussie, échouée, bloquée ou non exécutée, avec la commande lancée et son code de sortie.
- **L'état vit sur le disque**, dans `.plugin-plugin/` du plugin cible et dans git. Une session coupée se reprend sans dépendre de sa mémoire.

## Le parcours d'un nouveau plugin

| Étape | Skill | Ce que vous faites |
| --- | --- | --- |
| 1. Cadrer | `/plugin-plugin:frame` | Décrire le besoin, répondre aux questions (ou déléguer une décision), approuver le PRD puis l'architecture |
| 2. Créer | `/plugin-plugin:create` | Rien : le nom est vérifié sur GitHub, la charpente posée, git initialisé, la suite du plugin lancée, verte |
| 3. Ajouter | `/plugin-plugin:add` | Demander un composant : skill, agent, hook, déclaration d'un serveur MCP, script |
| 4. Contrôler | `/plugin-plugin:check` | Lire les écarts au modèle, s'il y en a |
| 5. Publier | `/plugin-plugin:release` | Lire la répétition, puis répondre « Oui » à chaque étape de la publication |

`resume` et `reaudit` servent à tout moment.

Les choix vous sont proposés dans une boîte de dialogue (`AskUserQuestion`) : l'option recommandée en tête, marquée « (Recommandé) », sa raison dans sa description ; « Other » laisse taper autre chose. Un accord — approbation, commit, dépense, geste GitHub — s'y demande aussi, « Non » en tête, rien de recommandé : seul « Oui », sans note, vaut accord. Une question ouverte se pose en texte, et toute question quand la boîte n'est pas offerte (`claude -p`) : tapez alors « oui ».

## Cadrer — `frame`

« cadre un nouveau plugin ». Dans un dossier vide ou encore absent : une question par message — besoin, hors périmètre, nom, langue des identifiants, composants, critères —, chacune avec sa recommandation. « Choisis pour moi » délègue la décision, consignée avec sa raison dans `.plugin-plugin/decisions.md`. Le PRD puis l'architecture vous sont présentés ; seul un accord explicite les fait passer en APPROUVÉ, et il est cité mot pour mot dans `.plugin-plugin/approvals.log`. Un document approuvé puis modifié repasse en REVUE.

## Créer — `create`

« crée le plugin », une fois le cadrage approuvé. Le dossier ne doit contenir que ce cadrage : tout autre fichier fait refuser la création, sans rien toucher. Le plugin créé passe sa propre suite dès sa naissance.

## Ajouter un composant — `add`

« ajoute un agent à plugin-… ». Chaque composant arrive avec son test, vu en échec avant de passer :

- **Skill** : la suite d'évaluation est écrite à partir de vos demandes concrètes — celles qui doivent le déclencher, celles qui ne le doivent pas. Avant tout lancement s'affichent le nombre de sessions, le coût estimé, le plafond et le compte qui paie, et chaque script qui prépare le dossier d'un cas, lancé sous votre compte ; rien ne part sans votre « Oui ».
- **Hook** : vous êtes averti qu'un hook d'un plugin installé pour le compte s'applique à toutes les sessions, puis il est testé sur des entrées simulées, sans session.
- **Agent** : ses outils sont déclarés un par un, jamais `Agent` ; un garde de portée le tient à ses dossiers d'écriture et à sa liste de commandes.
- **Serveur MCP** : un serveur existant est déclaré, sans rien installer ni écrire de secret ; vos valeurs s'écrivent `${VAR}`.
- **Script** de `scripts/` : vous nommez le composant qui l'appellera — skill, agent, hook ou déclaration MCP —, même s'il n'existe pas encore. Le script se construit et se teste d'abord ; d'ici là, la suite du plugin le dit « en construction », sans rougir, et une publication le refuse tant que rien ne le cite.

Un composant hors périmètre — code d'un serveur MCP, channel, serveur de langage, style de sortie, commande classique, option de plugin, dépendance entre plugins — est refusé, avec sa raison et ce qui le rouvrirait.

`add` travaille aussi sur un plugin du modèle qu'il n'a pas créé : il n'y écrit que le composant et son câblage.

## Contrôler — `check`

« ce plugin suit-il le modèle ? ». La liste des écarts, un par ligne, sans rien modifier. Chaque catégorie d'écart est une règle de `docs/MODEL.md`, avec sa raison. `add` refuse un plugin qui en a.

## Publier — `release`

Ne se lance que sur votre demande explicite, `/plugin-plugin:release <dossier>`.

1. **La répétition** n'envoie rien. Elle refuse :
   - un arbre non enregistré ;
   - une validation ou une suite rouge ;
   - une autre branche que `main` ;
   - un README sans ligne `Version **X.Y.Z**`, ou qui ne nomme pas un composant ;
   - une description de `plugin.json` absente, sur plusieurs lignes ou au-delà de 350 caractères.

   Elle propose la version (correctif, mineure, majeure selon le changement), rédige l'entrée du CHANGELOG, éprouve l'étiquette, mesure le coût en contexte par composant et liste chaque geste avec sa commande exacte.
2. **Les descriptions** suivent celle de `plugin.json`, recopiée telle quelle. Cela vaut pour la description du dépôt GitHub, l'entrée du plugin dans la marketplace `soon`, sa ligne dans le README de la marketplace avec sa commande d'installation, et la marketplace locale. La répétition lit les trois premières sur GitHub et ajoute un geste pour chacune qui diverge :
   - `gh repo edit … --description` ;
   - une PR de marketplace.

   La version s'écrit aussi dans le README du plugin.
3. **Rien à publier, des descriptions en retard** : la répétition propose un alignement seul, sans version, ni CHANGELOG, ni étiquette.
4. **La publication**, à votre demande, avance étape par étape. Chaque étape est annoncée avec ses commandes, puis sa question : choisissez **« Oui »** pour la lancer, ou tapez « oui », littéralement. Toute autre réponse la retire — « Non », une note jointe à « Oui », un autre texte —, et une annonce sans réponse pendant vingt-quatre heures aussi. Échap, ou une notification de Claude Code comme la fin d'une tâche de fond, n'est pas une réponse : l'annonce attend toujours la vôtre.
5. La marketplace `soon` ne change que par une PR, pour un ajout comme pour un alignement. **La fusion est à vous.**
6. À la fin : la commande d'installation ou de mise à jour ; après un alignement, `claude plugin marketplace update soon`, une fois la PR fusionnée.

Une publication coupée se reprend sans rien refaire : ce qui est fait se lit dans les dépôts.

## Reprendre — `resume`

« reprends où on s'est arrêté ». Dix lignes au plus : ce qui est fait, ce qui reste, l'étape suivante proposée, les incohérences entre le point de reprise et git. Rien n'est modifié avant votre accord.

## Ré-auditer — `reaudit`

Sur demande explicite, `/plugin-plugin:reaudit`, après une mise à jour de Claude Code : les faits de la base à revérifier, les formats de composants qui ont changé, les faits que la validation stricte contredit.
