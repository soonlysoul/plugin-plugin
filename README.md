# plugin-plugin

Plugin Claude Code qui construit des plugins Claude Code à un modèle qui lui est propre, écrit règle par règle dans [docs/MODEL.md](docs/MODEL.md) : cadrage, création d'un plugin dédié et vert, composants ajoutés en TDD (skills avec leur évaluation, agents, hooks, déclaration d'un serveur MCP, scripts), publication dans la marketplace `soon` sous accord explicite, ré-audit après une mise à jour de Claude Code, reprise depuis le disque.

Version **0.1.10**. Le périmètre et l'ordre de construction sont fixés par [docs/PRD.md](docs/PRD.md) et [docs/PLAN.md](docs/PLAN.md) ; le modèle de plugin, par [docs/MODEL.md](docs/MODEL.md) ; la construction, par [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) ; l'avancement, par [PROGRESS.md](PROGRESS.md). Installation, usage, sécurité et dépannage : [docs/](docs/INSTALLATION.md). Claude Code **2.1.295 ou plus** requis (forme exec des hooks).

| Composant | Rôle |
| --- | --- |
| Skill `reaudit` | Sur demande (`/plugin-plugin:reaudit`) : les faits de la plateforme à revérifier depuis une mise à jour de Claude Code, les formats de composants changés, les faits que la validation stricte contredit |
| Skill `frame` | Cadre un nouveau plugin : une question à la fois, recommandation motivée, PRD et architecture approuvés explicitement avant tout fichier du plugin |
| Skill `create` | Crée le plugin dédié depuis le cadrage approuvé : nom vérifié sur GitHub, charpente du modèle, `git init`, suite du plugin créé lancée et verte |
| Skill `resume` | Reprend un travail interrompu depuis le disque — point de reprise, git, état du dépôt — en dix lignes au plus, sans rien modifier avant l'accord |
| Skill `add` | Ajoute un composant à un plugin du modèle, test vu en échec avant de passer ; un skill avec sa suite d'évaluation, annoncée et lancée seulement sur un « oui », un hook testé sur entrées simulées, après l'avertissement de portée, un agent aux outils déclarés, tenu à sa portée par un garde, la déclaration d'un serveur MCP existant, sans rien installer ni écrire de secret, ou un script de `scripts/`, construit avant le composant qui l'appellera ; un composant hors périmètre est refusé, avec sa raison et ce qui le rouvrirait |
| Skill `check` | Liste les écarts d'un plugin au modèle — manifestes, fichiers à la racine, arborescence, forme des hooks, composants, harnais, fichiers parasites, identifiants en clair — sans rien modifier ; `add` refuse un plugin qui en a, et n'écrit dans un plugin qu'il n'a pas créé que le composant et son câblage |
| Skill `release` | Sur demande (`/plugin-plugin:release`) : répète la publication d'un plugin du modèle sans rien envoyer — refus si l'arbre, la validation stricte ou la suite ne sont pas verts, ou si le README ne porte pas la version ou ne nomme pas un composant, version selon la nature du changement, entrée du CHANGELOG, étiquette vérifiée, coût en contexte par composant, descriptions du dépôt GitHub et de la marketplace alignées sur `plugin.json`, chaque geste avec sa commande exacte, commande d'installation ; sans rien à publier, l'alignement seul — puis, à la demande, publie étape par étape, chacune lancée seulement après un « Oui », choisi dans sa question ou tapé, reprise sans rien refaire après une coupure ; monte un plugin publié en sous-module d'un dépôt hôte |
| Hook `consent-capture` | La réponse à une étape annoncée est le seul accord, tapée juste après ou choisie dans `AskUserQuestion` à la question annoncée : un « oui » littéral, ou « Oui » sans note, est consigné au journal des accords, toute autre réponse retire l'annonce ; inerte hors d'un projet géré ou sans annonce |
| Hook `gesture-guard` | Dans un dépôt de plugin géré ou une copie de la marketplace `soon`, un geste GitHub ne passe qu'une fois, s'il est la commande annoncée et accordée ; les gestes destructifs (suppression de dépôt, push forcé, réécriture d'historique, push sur `main` de la marketplace, fusion) sont refusés même accordés, comme une question `AskUserQuestion` dont Claude a rempli la réponse ; inerte ailleurs, mais présent dans toutes les sessions une fois le plugin installé |
| Hook `doc-status-guard` | Un document de cadrage approuvé puis modifié repasse en revue ; inerte hors d'un projet portant `.plugin-plugin/`, mais présent dans toutes les sessions une fois le plugin installé |
| Hook `artifact-check` | Un artefact d'un plugin — manifestes, `hooks.json`, `.mcp.json`, cas d'évaluation, en-tête d'un skill ou d'un agent — écrit avec un défaut de forme est signalé aussitôt, pour être corrigé ; ailleurs, en silence, sous 10 ms |
| `scripts/pp.sh` | L'outil déterministe appelé par les skills, testé sans session |
| `scripts/facts/` | La base de faits datée et versionnée, ses sondes et les instantanés de formats |

## Essai local

Prérequis : Claude Code ≥ 2.1.295, `git`, `jq`.

Depuis la racine d'un clone de ce dépôt :

```bash
claude --plugin-dir .
```

Depuis la marketplace `soon` : voir [docs/INSTALLATION.md](docs/INSTALLATION.md).

## Tests

```bash
bash tests/run-all.sh
```

Suite déterministe : bash et jq, sans réseau, sans session, sans quota. Elle lance les tests statiques, `claude plugin validate --strict` sur chaque cible (la marketplace, `plugin.json`, puis `skills/` et `agents/` s'ils existent) et mesure le coût en contexte permanent du plugin. Au-delà de 1 000 tokens, la suite de plugin-plugin échoue ; celle d'un plugin qu'il produit l'alerte et reste verte (`OVER_BUDGET` dans `tests/run-all.sh`).

| Code de sortie | Sens |
| --- | --- |
| 0 | tout passe |
| 1 | au moins une étape échoue |
| 2 | un prérequis manque (`jq`, ou `claude` pour la validation et le coût) : l'étape est bloquée, jamais comptée réussie |

Aucun test ne lit un autre plugin : un plugin change avec le temps, et le modèle n'en dépend pas. `check` se prouve sur plugin-plugin lui-même et sur des copies faussées ; l'ajout à un plugin que plugin-plugin n'a pas créé et la reconstruction, sur un plugin d'essai que la suite écrit elle-même (`tests/helpers/foreign.sh`). `tests/static/test_independence.sh` le garantit.

## Reconstruire un plugin existant

```bash
bash scripts/pp.sh rebuild <dépôt d'origine> build/rebuild/<nom>
```

La charpente que plugin-plugin produit — manifestes, licence, `.gitignore`, `tests/lib.sh`, `tests/run-all.sh` —, puis tout le reste du dernier commit de l'original, tel quel. L'outil rapporte chaque écart entre sa charpente et celle de l'original, lance la suite de la reconstruction, et prouve l'original intact (HEAD, `git status`, empreintes). Il n'écrit que dans un dossier absent ou vide. Amener ensuite la reconstruction au modèle — ce que `check` y relève — est une réécriture que Soon décide.

## Licence

MIT — voir [LICENSE](LICENSE).
