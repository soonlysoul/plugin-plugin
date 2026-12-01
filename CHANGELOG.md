# Journal des versions

Format inspiré de [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/) ; versionnage [SemVer](https://semver.org/lang/fr/) : correctif pour une consigne corrigée, mineure pour un composant ajouté, majeure pour un changement qui casse l'existant.

## [1.0.0] — 2026-12-01

### Ajouté

- Skill `new` : un plugin neuf, du besoin au plugin vert et commité. Un inventaire sans question, une interview de cinq à huit questions, une fiche et son seul accord, puis la charpente et chaque composant rouge puis vert, les contrôles et un commit local par composant, sans question jusqu'au bilan. La reprise part de la fiche : une ligne remplie n'est jamais redemandée. Sans `AskUserQuestion`, les valeurs recommandées deviennent des hypothèses, rien n'est commité. Il remplace `frame`, `create` et `resume`.
- Hook `artifact-check` (PostToolUse, `Edit|Write`, fail-open) : un artefact d'un plugin écrit avec un défaut de forme — le JSON des manifestes, de `hooks.json`, de `.mcp.json` ou d'un cas d'évaluation, l'en-tête d'un skill ou d'un agent — sort en 2, la raison lue par Claude, qui le corrige aussitôt. Ailleurs, en silence, en builtins seuls ; son test mesure sa médiane hors artefact : 5,6 ms, sous le seuil de 10 ms au-delà duquel il serait retiré.
- `docs/QUESTIONS.md` : les consignes de questions, écrites une fois ; chaque skill qui demande dit quand le lire, et la charpente le pose dans chaque plugin créé.
- La fiche, `docs/FICHE.md` : le plugin sur une page, écrite une fois (`pp.sh fiche-init`), un composant par section (`fiche-add`), chaque ligne marquée `[dit]`, `[ajouté]` ou `[hypothèse]`, une ligne « hors périmètre ». `fiche-check` liste ce que l'interview doit encore demander et ne la dit complète qu'une fois tout rempli ; la portée d'un hook y est le texte de `add-hook --dry-run`, qui répond désormais sans que le plugin existe. Approuvée par `pp.sh approve`, elle tient lieu de PRD et d'architecture ; un blocage noté par `checkpoint block` va dans sa section Suivi, hors de l'empreinte. `create` part d'une fiche approuvée, ou, avec `--hypotheses`, d'une fiche complète non approuvée, sans commit ; `resume` dit l'état de la fiche, et ce qui reste à demander. `fiche-init --mini` : la mini-fiche d'un composant ajouté à un plugin existant.
- `pp.sh inventory` : avant l'interview, sans question et sans rien écrire, les plugins du dossier de plugins, les noms pris dans `soon` (lus sur GitHub), les hooks installés par événement et les skills installés.
- `pp.sh check-triggers` : le contrôle statique du déclenchement d'un skill, gratuit — rouge tant que le skill manque ; vert quand chaque phrase de Soon que sa description cite est reprise par un cas positif et par aucun négatif, sa frontière écrite, et qu'aucun autre skill du plugin, d'un plugin installé ou du compte ne la cite. Il écarte des défauts ; il ne prouve pas le déclenchement.
- `pp.sh cost` : le coût de chaque composant, permanent et à l'appel, mesuré par `claude plugin details`, une alerte au-delà de 150 et de 5 000 tokens et de 500 caractères de description ; un skill à `disable-model-invocation` est dit hors contexte, et déduit du total. `pp.sh economy` propose des coupes précises — une description réduite à ses phrases et sa frontière, une section longue vers `reference/`, un paragraphe répété partagé, un skill qu'aucune phrase ne déclenche changé en fichier de référence — et n'en applique aucune.

### Corrigé

- La fiche : `fiche-check` estime le coût des évaluations payantes sur les phrases que la fiche cite — un cas par phrase, trois exécutions, la passe verte à deux bras et la rouge à un, au tarif d'`eval-plan` —, le donne tant que la ligne est à demander, et refuse un plafond sous l'estimation basse de la passe verte. La question 8 de `new` et celle de `add` le citent. La fiche de plugin-research prévoyait « 8 à 10 sessions, plafond 2 USD » pour huit cas, au tarif de 0,07 USD : la seule passe verte en compte 48, de 6,24 à 11,04 USD, et la chaîne n'a pu en lancer aucune.
- Évaluations : `eval-plan` et `eval-run` comptent les cas comme `claude plugin eval`, qui prend chaque `case.yaml` du dossier du plugin, dossiers ignorés par git compris. Un cas du skill hors de `evals/<skill>/` — une copie laissée sous `build/` — ou deux cas du même nom sont refusés, nommés, et rien n'est lancé. Le 2026-11-23, 4,02 USD avaient été dépensés sur 155 copies de chaque cas de `resume`, sans qu'un seul passage touche la suite annoncée.
- Évaluations, `eval-run` : le passage est arrêté, avec ses sessions, au premier avertissement de `claude plugin eval` — cas du même nom, dossier vide, outil refusé —, au lieu d'être lu à la fin, quand il a déjà coûté.
- Évaluations : un droit de `--allow-tools` vaut pour tout un passage. Quand les cas ne déclarent pas les mêmes outils gardés, chacun tourne dans son propre passage, avec ses seuls droits ; le plafond vaut pour l'ensemble, chaque passage reçoit ce qui en reste, et un verdict les réunit.
- `gesture-guard` ne juge plus que les commandes exécutées. Il découpait la commande sur `;`, `&&` et `|` sans voir les guillemets ni les heredocs : un texte qui citait un geste ou le journal des accords — une note de `PROGRESS.md` par heredoc (phase 27), une expression de `sed -i` (phase 25) — était refusé comme un geste. La commande est désormais découpée comme le shell la découpe ; ce que lancent `$(…)`, `` `…` ``, `<(…)`, `bash -c`, `sh -c`, `eval`, un heredoc lu par un shell, est jugé comme le reste, et `eval`, `{ … }` et `if … then`, qui lui échappaient, aussi.

### Modifié

- `add` suit la même logique en petit : une courte interview, une mini-fiche, un seul « Oui », puis le composant rouge puis vert et son commit local, sans question jusqu'au bilan. Ses références lisent leurs réponses dans la fiche ; celle des skills écrit un skill sur ce patron, et son rouge par défaut est `check-triggers`, gratuit.
- `check`, `release` et `reaudit` : une question dans leur étape Interview ; `release` garde un « Oui » par geste GitHub, `reaudit` par vérification payante, marqués `[outgoing]` ; `reaudit` écrit ses corrections dans une fiche, un seul accord, puis commite en local.
- `tests/run-all.sh`, celui de plugin-plugin comme celui de chaque plugin créé, lance ses suites côte à côte (`RUN_ALL_JOBS`, les processeurs par défaut), les tests des hooks d'abord, seuls, car ils mesurent une latence ; chaque sortie reste sous son titre, dans l'ordre des fichiers. `test_run_all` exerce `run-all.sh` sur une copie minimale du plugin au lieu de relancer toutes ses suites à chaque cas. La suite de plugin-plugin passe de 895 s à 235 s, sans cas retiré.
- `check-triggers` dit sans objet un skill à `disable-model-invocation`, qu'aucun mot ne déclenche.
- `docs/MODEL.md`, R17 : les langues d'un plugin se tranchent à l'interview de `new` et s'écrivent dans sa fiche, ou dans son PRD ; la règle nommait encore `frame`.
- `consent-capture` : une annonce de geste attend 24 heures une réponse, au lieu de 30 minutes (choix de Soon). À la publication de 0.1.10, le « oui » était arrivé 7 h 18 après l'annonce, retirée entre-temps, et l'étape avait dû être annoncée de nouveau. Le garde ne laisse toujours passer que la commande annoncée, une fois, et toute autre réponse retire l'annonce.

### Retiré

- Skills `frame`, `create` et `resume`, et leurs suites d'évaluation : fondus dans `new`, leurs cas repris par `evals/new`.
- Le hook Stop `checkpoint-reminder`, avec son script et son test : il rappelait, en fin de tour, un point de reprise périmé — une interruption de plus. La reprise part de la fiche sur disque.

Coût en contexte permanent : ~658 tokens — new ~130, release ~130, check ~140, add ~150, reaudit ~110.

## [0.1.10] — 2026-11-23

### Corrigé

- Évaluations : `eval-plan` et `eval-run` lançaient `claude plugin eval` sans `--scaffold`, et n'accordaient que Bash. Un cas qui prépare son dossier par un `scaffold_script` tournait dans un dossier vide, un cas qui déclare Write ou Edit ne les recevait pas : le passage mesurait autre chose que le skill, et un verdict en sortait quand même. La commande porte désormais `--scaffold` dès qu'un cas a un `scaffold_script`, et seulement alors ; l'annonce nomme chacun de ces cas et son script, qui tourne sous le compte de Soon, et le « oui » le couvre. `--allow-tools` accorde chaque outil que les cas déclarent et que `claude plugin eval` garde — tout outil hors de Read, Glob, Grep, Skill et des autres qu'il donne d'office —, et aucun autre ; un motif reste étroit, sauf si un cas veut l'outil entier. Write et Edit sans Bash n'exigent pas le bac à sable ; PowerShell, comme Bash, l'exige. Relevé dans plugin-klart, sur Claude Code 2.1.330.
- Évaluations, `eval-run` : un passage dont `claude plugin eval` avertit qu'un cas a tourné dans un dossier vide, ou sans un outil qu'il déclare, n'est plus compté ; il est dit bloqué, exit 2, l'avertissement cité. Un `scaffold_script` en échec rend son cas bloqué, et non plus rouge.

Coût en contexte permanent : ~907 tokens — release ~130, create ~100, check ~140, resume ~110, add ~200, frame ~130, reaudit ~100.

## [0.1.9] — 2026-11-14

### Corrigé

- `create` refusait tout dossier de plugin réglé comme les autres, avec plugin-plugin activé pour ce seul dossier : `.claude/settings.local.json` comptait comme un fichier hors cadrage. Ces réglages locaux peuvent désormais rester à côté du cadrage ; la charpente n'y écrit pas et son `.gitignore` les garde hors de git. Tout autre fichier de `.claude/`, réglages partagés compris, est refusé comme avant. Relevé en créant plugin-ts-backend.

Coût en contexte permanent : ~907 tokens — release ~130, create ~100, check ~140, resume ~110, add ~200, frame ~130, reaudit ~100.

## [0.1.8] — 2026-11-01

### Modifié

- Les skills posent leurs choix par `AskUserQuestion`, l'option recommandée en tête, marquée « (Recommandé) », sa raison dans sa description ; leurs accords aussi — approbation d'un document, commit, lancement payant, geste GitHub —, « Non » en tête, rien de recommandé, seul « Oui » sans note valant accord. Une question ouverte reste en texte, et toute question sans l'outil (`claude -p`, sous-agent). `docs/MODEL.md`, R10, le dit pour tout plugin du modèle, et `add` l'écrit dans chaque skill qu'il ajoute.
- Publication et montage : l'annonce donne la question à poser (`question : Lancer l'étape « … » ?`). `consent-capture` lit aussi la réponse choisie, en PostToolUse — une réponse à `AskUserQuestion` ne passe pas par UserPromptSubmit —, et `gesture-guard` refuse une question dont Claude a rempli la réponse. Un « oui » tapé vaut toujours accord.

Coût en contexte permanent : ~907 tokens — release ~130, create ~100, check ~140, resume ~110, add ~200, frame ~130, reaudit ~100.

## [0.1.7] — 2026-10-29

### Corrigé

- `release`, publication : le contrôle du commit de version pouvait échouer sur un commit présent, et la publication s'arrêtait alors sur « prochain geste : 2 » au lieu de reprendre. `git show HEAD:CHANGELOG.md` alimentait un tuyau vers `grep -q`, qui sort dès la première correspondance : git, qui écrivait encore, mourait de SIGPIPE, et `pipefail` lisait un échec. Le CHANGELOG est désormais lu en entier avant la recherche. Relevé à la publication de 0.1.6 ; sous charge, la forme d'avant échouait 60 fois sur 1 500, la nouvelle aucune.
- Évaluations, `eval-plan` : un cas qui demande Bash entier, parmi plus d'autorisations Bash qu'un tuyau n'en contient, accordait la liste entière au lieu de Bash seul, pour la même cause. Une boucle remplace le tuyau.

Coût en contexte permanent : ~909 tokens — release ~130, create ~100, check ~140, resume ~110, add ~200, frame ~130, reaudit ~100.

## [0.1.6] — 2026-10-28

### Ajouté

- `/plugin-plugin:add` ajoute un script de `scripts/` (US-8, US-39). `pp.sh add-script <dossier> --name <nom> --caller <composant>` écrit un squelette qui refuse tout appel par son usage, sous la marque `# CALLER:` du composant qui le citera, et son test, `tests/static/test_script_<nom>.sh` : un contrat vert sur le squelette, des cas à écrire, rouges sur lui puis verts avec le code. Il avertit quand la copie de `test_paths` du plugin ne connaît pas la marque. Relevé en construisant plugin-github-scout.

### Modifié

- `test_paths` : un script de `scripts/` que rien ne cite encore est sauté, et non plus en échec, quand sa marque `# CALLER:` nomme son appelant ; sans marque, il échoue comme avant. La citation depuis un script de `hooks/scripts/` compte désormais. Les plugins déjà créés gardent leur copie, plus stricte.
- `release` refuse un plugin dont un script de `scripts/` n'est cité par rien, marqué ou non : un script ne se publie pas sans le composant qui l'appelle.
- `docs/MODEL.md`, R7 : un garde fail-closed teste d'abord son contexte, en builtins seuls, et hors de lui sort en 0, même sur une erreur ; dans son contexte, il bloque sur sa règle comme sur une erreur interne — ce que fait le squelette de `add-hook` depuis 0.1.4. R6, R9, R12 et R14 disent la place, la forme, la citation et le test d'un script.

### Corrigé

- `gesture-guard` tient désormais R7 : sans jq, il bloquait le moindre `git push` ou `gh …` de toutes les sessions, gérées ou non, et tout texte écrit qui en parlait. Il teste d'abord son contexte, en builtins seuls : le dossier de la session ou celui où la commande va (`cd`, `git -C`, chemin de `claude plugin tag`), quand c'est un dépôt géré ou une copie de la marketplace `soon` ; où que soit la session, l'écriture du journal des accords, une étape `pp.sh --run`, une commande `gh` qui nomme `soonlysoul/claude-plugins`. Hors de ce contexte, il laisse passer, même sans jq ou sur une entrée illisible, et un `cwd` illisible n'est pas un contexte ; dans le contexte, il décide comme avant. Relevé en phase 22.

Coût en contexte permanent : ~909 tokens — release ~130, create ~100, check ~140, resume ~110, add ~200, frame ~130, reaudit ~100.

## [0.1.5] — 2026-10-25

### Corrigé

- `consent-capture` prenait une notification de Claude Code pour une réponse : la fin d'une tâche de fond, soumise elle aussi par `UserPromptSubmit`, retirait l'annonce en attente comme un refus. Un message qui commence par `<task-notification>` n'est plus une réponse : ni accord ni retrait, l'annonce attend toujours le « oui » tapé, dans la limite des trente minutes. Relevé pendant la publication de 0.1.4.

Coût en contexte permanent : ~887 tokens — release ~130, create ~100, check ~140, resume ~110, add ~180, frame ~130, reaudit ~100.

## [0.1.4] — 2026-10-25

### Corrigé

- `gesture-guard` prenait une lecture GraphQL pour un geste : tout champ de `gh api` (`-f`, `-F`, `--input`) faisait un geste, ce qui est juste en REST, où un champ passe la requête en POST, mais faux pour `gh api graphql`, toujours en POST. Pour cet endpoint, seule une mutation est un geste : le mot-clé `mutation` dans la requête — en ligne, dans un fichier (`-F query=@…`, relatif au dossier de l'appel) ou dans `--input` —, ou une requête illisible (fichier absent, entrée standard, valeur construite par le shell, aucune requête). Le geste se nomme « gh api POST graphql (mutation) », plus « GET ». Relevé en construisant plugin-github-scout.
- Le squelette fail-closed de `add-hook` bloquait hors de son contexte : il vérifiait jq et l'entrée avant tout test de contexte, si bien qu'un hook installé pour le compte bloquait chaque appel de chaque session dès que jq manquait ou qu'une entrée était illisible. Il va en deux temps : le contexte, en builtins seuls, sous une marque `# CONTEXT:` qui laisse le hook inerte tant qu'elle n'est pas remplacée ; puis la décision, fail-closed. Son test prouve le contrat des deux côtés du contexte, et `tests/lib.sh` gagne `expect_ask` pour un hook qui demande confirmation. Les hooks déjà générés ne changent pas. Relevé en construisant plugin-github-scout.

Coût en contexte permanent : ~887 tokens — release ~130, create ~100, check ~140, resume ~110, add ~180, frame ~130, reaudit ~100.

## [0.1.3] — 2026-10-24

### Modifié

- Le modèle de plugin est propre à plugin-plugin (US-38, décision i du plan) : `docs/MODEL.md` en est la seule source, chaque règle avec sa raison — un fait de la base ou une convention de Soon — et le contrôle de `check` qui la vérifie ; chaque exclusion avec sa raison et ce qui la rouvrirait. Aucun plugin existant n'en est plus la référence, car un plugin change avec le temps.
- `check` dit « écarts : 0 — au modèle de plugin-plugin (docs/MODEL.md) » ; le skill `check` cite la raison d'une règle depuis MODEL.md.
- Le refus d'un style de sortie donne sa raison propre : il ne se prouve qu'en session, aucun test déterministe ne le couvre, aucun besoin ne l'a demandé.
- Les tests ne lisent plus aucun autre plugin : l'ajout à un plugin que plugin-plugin n'a pas créé et la reconstruction se prouvent sur un plugin d'essai écrit par la suite (`tests/helpers/foreign.sh`), `check` sur plugin-plugin lui-même ; rien n'est plus sauté faute de copie de lecture.
- Base de faits : deux identifiants renommés (`skill-description-limit-1024-unsourced`, `account-guard-rm-rf`), et trois façons de revérifier qui exigeaient un autre plugin se font sur plugin-plugin ou sur un plugin d'essai.

### Ajouté

- `tests/static/test_model.sh` : chaque catégorie d'écart de `check` a sa règle dans MODEL.md, chaque règle sa raison, chaque fait cité existe.
- `tests/static/test_independence.sh` : aucun composant, gabarit, test, évaluation, manifeste ni document d'usage ne nomme un autre plugin de Soon ni ne lit sa copie.

### Retiré

- La réécriture de plugin-nixos (`tests/rewrite/`, `test_rewrite_nixos`) et les tests sur les copies de lecture de `build/ref/` (`test_check_real`) ; la réécriture a été publiée en plugin-nixos 0.2.0.

Coût en contexte permanent : ~887 tokens — release ~130, create ~100, check ~140, resume ~110, add ~180, frame ~130, reaudit ~100.

## [0.1.2] — 2026-10-20

### Ajouté

- `release` tient les descriptions sur celle du `plugin.json` (US-35) : la répétition lit sur GitHub la description du dépôt, l'entrée et le README de la marketplace `soon`, et ajoute un geste par surface qui diverge — `gh repo edit … --description`, une PR de marketplace qui aligne l'entrée et la ligne du README, commande d'installation comprise.
- `release-write` écrit la version dans la ligne `Version **X.Y.Z**` du README, et la description dans la marketplace locale (US-36, US-35).
- La répétition refuse un README sans cette ligne, ou qui ne nomme pas un composant, et une description absente, sur plusieurs lignes ou au-delà de 350 caractères (US-36).
- Un alignement : rien à publier depuis l'étiquette, des descriptions en retard, et seuls les gestes d'alignement sont annoncés, sans version, ni CHANGELOG, ni étiquette (US-37).
- `marketplace-entry --update` aligne la description d'un plugin listé ; avec ou sans, la ligne du plugin et sa commande d'installation sont écrites dans le README de la marketplace.

### Corrigé

- Une branche de marketplace déjà sur GitHub est refusée à la répétition, sa PR ouverte nommée ; la copie de la marketplace vit dans un dossier par branche, et une PR ne repart plus de la copie d'une précédente.
- `pp.sh release` : un hook déclaré en forme shell, son chemin entre guillemets (`bash "${CLAUDE_PLUGIN_ROOT}/hooks/x.sh"`), se lisait `x.sh"`. Passé en forme exec, il comptait pour retiré puis ajouté, et la répétition imposait une majeure. Révélé par la publication de plugin-nixos 0.2.0.

Coût en contexte permanent : ~880 tokens — release ~130, create ~100, check ~140, resume ~110, add ~170, frame ~130, reaudit ~100.

## [0.1.1] — 2026-10-20

Clôture de 0.1.0 : la relecture des sept skills par `plugin-dev:skill-reviewer`, ses constats traités.

### Corrigé

- `pp.sh checkpoint … start` refuse d'effacer le point de reprise inachevé du même skill et nomme l'étape suivante ; `--restart` quand Soon abandonne ce travail. Reprendre un skill relançait son `start`, qui effaçait les étapes faites.
- Un `&` dans la description d'un plugin créé devenait `__DESCRIPTION__` (bash 5.2 et plus) : la charpente rend la description telle quelle.
- `pp.sh add-agent` : un agent qui déclare `Monitor` déclare sa liste blanche et passe sous le garde de portée, comme `Bash`.
- `resume` : test ciblé lancé depuis le dossier du plugin, une consigne pour chaque issue de `pp.sh resume` (sans point de reprise, rien qui reste, publication en cours), blocages et incohérences laissés à la décision de Soon.
- `frame` : reprise lue sur les deux documents, jamais de gabarit sur un document existant, refus du script distingué d'une demande de changement, points « à trancher » listés avant l'accord.
- `create` : point de reprise ouvert après la vérification du cadrage, une consigne par code de sortie, validation stricte lue dans le bilan, `alertes` rapportées.
- `add` : chemins des tests générés (tirets changés en `_`), étapes du point de reprise lues avant de l'ouvrir.
- `check` : un plugin désigné par son nom est cherché à côté du dépôt courant.
- `release` : phrase de déclenchement atteignable sous `disable-model-invocation`, première publication, montage terminé, refus sans ligne de reprise.
- `reaudit` : formats comparés sur un instantané conservé, clone audité, clés exactes de `facts.json`, `non tranché` et « non lancé », un accord par question, étape après le « oui ».

### Ajouté

- `docs/ARCHITECTURE.md`, `docs/INSTALLATION.md`, `docs/USER_GUIDE.md`, `docs/SECURITY.md`, `docs/TROUBLESHOOTING.md` : `check` ne relève plus aucun écart sur plugin-plugin.
- `.plugin-plugin/` de plugin-plugin lui-même : approbations du plan et de l'architecture consignées.

Coût en contexte permanent : ~880 tokens — release ~130, create ~100, check ~140, resume ~110, add ~170, frame ~130, reaudit ~100.

## [0.1.0] — 2026-10-20

Version d'amorçage, construite à la main et jamais publiée : étiquette locale `plugin-plugin--v0.1.0`, posée sur la fin de la phase 15. La 0.1.1 est la première publication.

### Ajouté

- Manifeste `plugin.json` et marketplace locale `.claude-plugin/marketplace.json`, au modèle de plugin-flutter.
- Suite déterministe `tests/run-all.sh` : manifestes, validation stricte par cible, coût en contexte permanent plafonné à 1 000 tokens ; sorties 0, 1 et 2.
- Base de faits versionnée `scripts/facts/facts.json` : chaque fait porte son énoncé, la version de Claude Code, la date, la source, la façon de le revérifier et son statut ; sondes par la validation stricte ; instantané des formats de `claude plugin init` en 2.1.296.
- Outil `scripts/pp.sh` (`reaudit`, `snapshot`, `diff-snapshots`) et skill `reaudit`, sur demande explicite : faits à revérifier depuis une mise à jour, formats changés, faits que la validation stricte contredit.
- Skill `frame` : cadrage d'un nouveau plugin, dans un dossier vide ou encore absent (créé par `pp.sh init-state`), une question à la fois avec recommandation motivée, décisions déléguées consignées, PRD et architecture approuvés explicitement (`pp.sh approve`, journal des accords).
- Hook `doc-status-guard` (PostToolUse, fail-open) : un document de cadrage approuvé puis modifié repasse en revue. Installé pour le compte, il tourne dans toutes les sessions, et reste inerte hors d'un projet portant `.plugin-plugin/`.
- Gabarits `templates/PRD.md` et `templates/ARCHITECTURE.md`.
- Point de reprise `.plugin-plugin/checkpoint.md` écrit à chaque étape (`pp.sh checkpoint`), skill `resume` en lecture seule (`pp.sh resume`, dix lignes au plus, incohérences signalées) et hook `checkpoint-reminder` (Stop), qui rappelle une fois un point de reprise périmé.
- Skill `add` (volet skill) et évaluations : `pp.sh check-skill` (analyseur strict d'en-tête), `check-evals` (suite vérifiée sans être lancée), `eval-plan` (sessions, coût, plafond, compte, commande), `eval-run` (rien sans un « oui »), `eval-verdict` (cas réussi par le témoin refusé, Bash sans bwrap bloqué). Suites d'évaluation en JSON, sous-ensemble du YAML.
- Skill `add`, volet hook, et `pp.sh add-hook` : avertissement de portée avant toute écriture, câblage en forme exec, squelette au contrat d'entrée écrit (fail-closed ou fail-open), test d'entrées simulées qui échoue tant que la règle manque, ligne dans `docs/INSTALLATION.md`. `test_paths` contrôle la cohérence du mode et d'`onFailure`, et `shellcheck`.
- Skill `add`, volet agent, et `pp.sh add-agent` / `check-agent` : outils déclarés et connus, jamais `Agent`, relecteur sans écriture, rapport STATUS / FILES_CHANGED / COMMANDS_RUN / OPEN_QUESTIONS ; test de l'agent écrit avant lui ; garde de portée `agent-scope-guard` (PreToolUse, fail-closed) pour un agent qui écrit ou lance Bash. Règles d'en-tête en source unique `tests/headers.sh`, recopiée dans les plugins créés avec `test_headers.sh`.
- Skill `add`, volet MCP, et `pp.sh add-mcp` : déclaration d'un serveur existant dans `.mcp.json` — local par un lanceur bash de `scripts/`, cité par `${CLAUDE_PLUGIN_ROOT}`, ou distant en HTTPS ou WSS —, valeurs de l'utilisateur en `${VAR}`, aucun secret en clair, aucune installation impérative, ni dans la déclaration ni dans le lanceur ; test du serveur écrit avant lui ; variables et doublure `evals/mocks/<serveur>/` documentées dans le README. Règles en source unique `tests/mcp.sh`, appliquées par `test_paths` à tout plugin du modèle. `pp.sh out-of-scope` refuse le code d'un serveur MCP, les channels, les serveurs de langage, les styles de sortie, les commandes classiques, les options de plugin et les dépendances entre plugins, chacun avec sa raison et son déclencheur.
- Skill `release`, sur demande explicite, et `pp.sh release` : répétition de publication qui n'envoie rien. Refus sur un arbre non enregistré, une validation stricte ou une suite rouge, une autre branche que `main`, un plugin hors de la racine de son dépôt, un `origin` étranger, rien depuis la dernière étiquette ; marketplace et dépôt lus sur GitHub par `gh api` ; version proposée selon la nature du changement (composant retiré : majeure, ajouté : mineure, sinon correctif ; `--bump` plus fort seulement) ; entrée du CHANGELOG rédigée, suite et étiquette (`claude plugin tag --dry-run`) éprouvées sur une copie jetable ; coût en contexte par composant, alerte au-delà de 1 000 tokens ; chaque geste listé avec sa commande exacte ; commande d'installation ou de mise à jour. Gestes locaux `pp.sh release-write` (version et CHANGELOG) et `pp.sh marketplace-entry` (entrée de la marketplace `soon`).
- Publication sous accord, `pp.sh publish` et `pp.sh mount` : le plan prouvé par la répétition est figé, puis annoncé étape par étape — les gestes locaux jusqu'à un geste GitHub —, chacune avec ses commandes exactes et lancée seulement par la commande annoncée, après un « oui » tapé. Hook `consent-capture` (UserPromptSubmit, fail-open) : le « oui » littéral est consigné, toute autre réponse ou trente minutes de silence retirent l'annonce. Hook `gesture-guard` (PreToolUse, fail-closed) : un geste GitHub ne passe qu'une fois, annoncé et accordé ; suppression de dépôt, push forcé, réécriture d'historique, push sur `main` de la marketplace et fusion refusés ; le journal des accords ne s'écrit par aucun outil. Ce qui est fait se lit dans les dépôts : une reprise après une coupure ne refait rien ; chaque geste est journalisé (fait, échoué, refusé, déjà fait, commande qui reprend). La marketplace change par une branche et une PR, jamais sur `main`. `pp.sh resume` signale une publication en cours.
- Skill `check` et `pp.sh check` : les écarts d'un plugin au modèle de plugin-flutter, un par ligne avec sa catégorie, sans rien modifier — manifestes, fichiers à la racine, arborescence (hooks sous `hooks/scripts/`), forme exec des hooks, `timeout` et `onFailure`, en-têtes de skills et d'agents, garde de portée, chemins cités, serveurs MCP, harnais de tests, fichiers parasites, identifiants en clair (ligne seule, jamais l'identifiant). Seuls comptent les fichiers qu'un clone porterait. `add-hook`, `add-agent` et `add-mcp` refusent un plugin qui a des écarts.
- Ajout à un plugin du modèle que plugin-plugin n'a pas créé (plugin-flutter) : le diff ne touche que le composant et son câblage, sans modifier une ligne existante ; tests générés lancés par le harnais du plugin, `tests/headers.sh` posé s'il manque ; un agent qui écrit est refusé quand le plugin a son propre garde de portée ; aucun point de reprise, la suite d'origine comparée avant et après.
- `pp.sh rebuild` : reconstruit un plugin existant dans un dossier à part — charpente de plugin-plugin, contenu du dernier commit importé tel quel —, rapporte les écarts de charpente, lance la suite de la reconstruction et prouve l'original intact. plugin-flutter reconstruit : aucun écart, sa suite à 100 %, validation stricte sur chaque cible.
- Réécriture de plugin-nixos au modèle, `tests/rewrite/plugin-nixos.sh`, un test de plugin-plugin jamais publié : `rebuild`, puis la forme exec des hooks, l'arborescence `hooks/scripts/` et le harnais du modèle ; suite portée verte, `check` à zéro écart, chaque cas de la suite d'origine gardé, original intact (`test_rewrite_nixos`).
- Coût en contexte : au-delà de 1 000 tokens, la suite de plugin-plugin échoue, celle d'un plugin produit alerte et reste verte (`OVER_BUDGET`, ligne « alertes » du bilan), comme la répétition de publication ; le séparateur de milliers de `claude plugin details` (« ~1,126 tok ») est lu.
- `rebuild` garde les descriptions de la marketplace locale de l'original.
- Un outil sans extension sous `scripts/` (le `nixconf` de plugin-nixos) a les contrôles de tout script — `bash -n`, `shellcheck`, `#!/usr/bin/env bash`, cité par `${CLAUDE_PLUGIN_ROOT}` —, dans `test_paths` comme dans `check`.
- Harnais du modèle : `tests/lib.sh` porte `SCRIPTS`, `bash_input` et `restricted_path`, dont se servent les tests de hooks de plugin-flutter ; le `.gitignore` des plugins créés ignore `tests/.tmp/` ; `test_run_all` contrôle le bilan de `run-all.sh`, plus les messages d'un autre test, et s'arrête avant toute copie s'il n'est pas pointé sur un plugin.
- Évaluations : un cas qui restreint Bash par un motif (`Bash(bash:*)`) ne reçoit que ce motif dans `--allow-tools`, jamais Bash entier.
- Skill `create` et `pp.sh create` : plugin dédié créé depuis un cadrage approuvé — nom vérifié sur GitHub (marketplace `soon`, dépôt `soonlysoul/<nom>`), dossier hors cadrage refusé sans y toucher, charpente du modèle, `git init`, et sa propre suite lancée, verte dès la création.
