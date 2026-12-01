# Guide d'utilisation — plugin-plugin

plugin-plugin construit des plugins Claude Code à son propre modèle, écrit règle par règle dans `docs/MODEL.md`, du cadrage à la publication dans la marketplace `soon`. Les décisions sont les vôtres ; plugin-plugin les prépare, les trace et refuse d'avancer sans elles.

## Principes

- **Un seul accord par plugin.** Les décisions se prennent au début, dans une interview, et s'écrivent dans une fiche que vous approuvez d'un « Oui ». Ensuite plugin-plugin travaille sans vous poser de question jusqu'au bilan. Seul ce qui sort du poste — un geste vers GitHub —, une dépense absente de la fiche ou un geste destructif attend un « Oui » à part.
- **Peu de questions**, celles dont la réponse change le résultat : cinq à huit pour un plugin simple, une par message, la recommandation en tête. « ça suffit, génère » arrête l'interview : le reste devient des hypothèses, listées au bilan.
- **Aucun résultat sans sa commande.** Chaque étape est réussie, échouée, bloquée ou non exécutée, avec la commande lancée et son code de sortie.
- **L'état vit sur le disque** : la fiche (`docs/FICHE.md`), `.plugin-plugin/` et git. Une session coupée se reprend sans dépendre de sa mémoire, et rien de déjà répondu n'est redemandé.

## Le parcours d'un nouveau plugin

| Étape | Skill | Ce que vous faites |
| --- | --- | --- |
| 1. Créer | `/plugin-plugin:new` | Répondre à l'interview, approuver la fiche ; lire le bilan |
| 2. Ajouter | `/plugin-plugin:add` | Demander un composant de plus : une courte interview, une mini-fiche, un « Oui » |
| 3. Contrôler | `/plugin-plugin:check` | Lire les écarts au modèle, s'il y en a |
| 4. Publier | `/plugin-plugin:release` | Lire la répétition, puis répondre « Oui » à chaque étape de la publication |

`reaudit` sert à tout moment.

Les choix vous sont proposés dans une boîte de dialogue (`AskUserQuestion`) : l'option recommandée en tête, marquée « (Recommandé) », sa raison dans sa description ; « Other » laisse taper autre chose. L'accord sur la fiche s'y demande aussi, « Non » en tête, rien de recommandé : seul « Oui », sans note, vaut accord. Une question ouverte — le besoin, ce qui reste hors périmètre, les critères — se pose en texte. Sans la boîte (`claude -p`, un sous-agent), aucune question n'est posée : les valeurs recommandées deviennent des hypothèses, le plugin est généré et rien n'est commité. Ces consignes sont écrites une fois, dans `docs/QUESTIONS.md`.

## Un nouveau plugin — `new`

« je veux un plugin qui… », « crée un plugin pour… ».

1. **L'inventaire**, sans question : les plugins déjà là, les noms pris dans `soon`, les hooks posés sur chaque événement, les skills installés qui pourraient se déclencher sur les mêmes mots.
2. **L'interview** : le besoin et qui l'a, ce qui reste hors périmètre, les critères de succès ; les composants, proposés selon le besoin ; le nom, vérifié ; pour un hook, son événement, ses outils, son mode, son contexte, un exemple qu'il doit attraper et un qu'il doit laisser passer — ils deviennent son test rouge ; pour un agent, son modèle, ses outils, ses dossiers d'écriture ; pour un skill, les phrases qui doivent le déclencher et les voisines qui ne le doivent pas ; les évaluations payantes, « Non » recommandé.
3. **La fiche**, `docs/FICHE.md`, écrite une fois : ce que vous avez dit (`[dit]`), ce que Claude a ajouté (`[ajouté]`), les hypothèses, la ligne « hors périmètre », chaque composant et ses paramètres, l'avertissement de portée de chaque hook, le choix des évaluations, les commits prévus. Un « Oui » l'approuve ; « Non » ou une note la fait corriger et présenter de nouveau, sans reprendre l'interview. Modifiée après son approbation, elle repasse en REVUE.
4. **La chaîne**, sans question : la charpente, puis chaque composant dans l'ordre de la fiche, rouge puis vert, un commit local par composant, jamais poussé ; puis `check`, la suite, le contrôle de déclenchement et le coût. Un blocage arrête la chaîne et remonte au bilan.
5. **Le bilan** : ce qui est fait, les sorties rouge puis vert avec leur commande, les commits et le coût par composant, les hypothèses prises, les évaluations lancées ou seulement écrites, les blocages, l'étape suivante.

« reprends le plugin en cours » : la reprise part de la fiche et du point de reprise ; une ligne remplie n'est jamais redemandée.

Le PRD et l'architecture ne s'écrivent que si vous les demandez : la fiche approuvée en tient lieu.

**Le déclenchement d'un skill** se contrôle sans coût (`pp.sh check-triggers`) : ses phrases sont dans sa description et reprises par ses cas, sa frontière avec le skill voisin est écrite, et aucun skill installé ne cite les mêmes mots. Ce contrôle écarte des défauts ; il ne prouve pas le déclenchement. Les évaluations payantes, si vous les choisissez dans la fiche, tournent sous le plafond annoncé, couvertes par son accord.

## Ajouter un composant — `add`

« ajoute un hook à plugin-… », « ajoute un agent à plugin-… ». La même logique en petit : une courte interview — seulement les lignes du composant —, une mini-fiche, un « Oui », puis le composant, son test vu en échec avant de passer, et son commit local. Selon le composant :

- **Skill** : la suite d'évaluation est écrite à partir de vos phrases — celles qui doivent le déclencher, celles qui ne le doivent pas —, contrôlée sans coût par `check-triggers`, rouge tant que le skill manque, vert ensuite. Elle n'est lancée, payante, que si la fiche l'a choisi, sous son plafond.
- **Hook** : la fiche porte l'avertissement de portée — installé pour le compte, il s'applique à toutes les sessions —, puis il est testé sur des entrées simulées, ses deux exemples d'abord, sans session.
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

## Ré-auditer — `reaudit`

Sur demande explicite, `/plugin-plugin:reaudit`, après une mise à jour de Claude Code : les faits de la base à revérifier, les formats de composants qui ont changé, les faits que la validation stricte contredit.
