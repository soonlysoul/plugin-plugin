---
name: new
description: "Start a new plugin of Soon's model, from the need to a green, committed plugin. Use when Soon wants one, or to resume it: « je veux un plugin qui… », « crée un plugin pour… », « reprends le plugin en cours »; not for adding a component (add), checking (check) or publishing (release)."
argument-hint: "[dossier cible] [besoin en une phrase]"
when_to_use: "Before the plugin exists, or to resume it."
---

# A new plugin

Address the user in French unless they write in another language.

**Key rules — they hold after a compaction too.**

- One path: inventory, without a question; the Interview, 5 to 8 questions; the Fiche, `docs/FICHE.md`, and its one approval; then the chain, with no question until the bilan. Read `${CLAUDE_PLUGIN_ROOT}/docs/QUESTIONS.md` before the Interview.
- The fiche on disk is the resume point: a filled line is never asked again.
- After the approval: scaffold, then each component in the fiche's order, red then green; a local commit after each green suite, made without an approval; never a push, never a release.
- A blocker — the same command failing twice the same way, a missing prerequisite — stops the chain: `checkpoint block`, then the bilan. An open question a subagent hands back waits for the bilan.
- Without AskUserQuestion (a subagent, `claude -p`): take every recommended value as a hypothesis, generate with `create --hypotheses`, commit nothing.
- PRD and ARCHITECTURE are written only when Soon wants them, from `${CLAUDE_PLUGIN_ROOT}/templates/PRD.md` and `${CLAUDE_PLUGIN_ROOT}/templates/ARCHITECTURE.md`; the approved fiche stands for both.

The tool of every step is `${CLAUDE_PLUGIN_ROOT}/scripts/pp.sh`, written `<pp>` below.

## 0. Inventory — no question

Take the target folder from the arguments: a new folder beside the other plugins, `~/Documents/plugins/<name>` once the name is known. When it holds `docs/FICHE.md`, this is a resumption: run `bash <pp> resume <folder>` and continue where it says — the lines `fiche : … à demander` go to step 1, a complete `BROUILLON` fiche to step 2, an approved one with steps left to step 3, from its `étape suivante`; skip `checkpoint start`, which would wipe the steps done.

Otherwise run `bash <pp> inventory`: the plugins already there, the names taken in `soon`, the hooks set on each event, the skills installed. Keep it for the interview: a name already taken is never proposed; a hook on the same event and tools, or a skill quoting the same words, is named in the fiche.

## 1. Interview

Read `${CLAUDE_PLUGIN_ROOT}/docs/QUESTIONS.md`. Run `bash <pp> fiche-init <folder>`, then fill each line of `docs/FICHE.md` with Edit as soon as it is settled, its source first: `[dit]` Soon said it, `[ajouté]` Claude proposed it and Soon let it stand, `[hypothèse]` chosen without Soon. `bash <pp> fiche-check <folder>` lists the lines left: the interview asks those, and stops when it says `fiche : complète`. A need given as argument fills `besoin`: confirm it instead of asking.

In this order, one question per call:

1. The need, who has it — in text.
2. What stays out of scope, and the success criteria — in text.
3. The components, proposed from the need: a deterministic check is a hook (or a script a hook or skill calls), a judgment is a skill, a bounded task delegated is an agent, an existing server is an MCP server. Run `bash <pp> fiche-add <folder> --kind <kind> --name <name>` for each, a script before its caller. Out of the model: MCP server code, channels, language servers, output styles, classic commands, plugin options, plugin dependencies — `bash <pp> out-of-scope <kind>` gives the reason and what would reopen it.
4. The name, two or three `plugin-<domaine>` checked by `bash <pp> check-name <name>` and absent from the inventory; and the language of identifiers, English recommended.
5. For each hook: its event, its tools, fail-open or fail-closed, its context; one example it must catch and one it must let through, Soon's words — they become the inputs of its red test. Then copy the `portée` line that `fiche-check` gives: the text of `add-hook --dry-run`.
6. For each agent: its model, its tools, the folders it writes.
7. For each skill: the phrases that must trigger it and the near ones that must not, verbatim — they go into its description and its eval cases —, the neighbour skill it is not, and whether it needs Bash.
8. Paid evaluations: « Non » recommended — the static trigger check is free. Quote in the question the estimate `fiche-check` gives: one case per quoted phrase, three runs, the green pass at two arms and the red at one, at `eval-plan`'s rate. When Soon chooses them, those sessions and that range, the cap and the paying account go on the line; a cap under the green pass's low estimate is refused.

« ça suffit, génère »: each line left takes its recommended value, `bash <pp> delegate <folder> --question "<line>" --choice "<value>" --reason "<reason>"`, marked `[hypothèse]`. At ten questions, say so and propose it.

## 2. Fiche — one approval

When `fiche-check` says `complète`, present the fiche: what Soon said (`[dit]`), what Claude added (`[ajouté]`), the hypotheses, the out-of-scope line, the components with their parameters and each hook's scope, the paid-evaluation choice, the planned commits and the criteria. Then ask for its approval in AskUserQuestion, « Approuver la fiche ? », « Non » then « Oui », and stop.

- « Oui »: `bash <pp> approve <folder>/docs/FICHE.md --quote '<the answer, verbatim>'`, each `'` written `'\''`. It covers every step up to the bilan, and the paid passes under the cap of the fiche.
- « Non », or a note: correct the lines it names, present the fiche again; no new interview.
- The fiche is changed with Edit or Write only: approved then modified, it goes back to `REVUE` on its own (hook `doc-status-guard`), and is approved again before the chain.

## 3. Chain — no question until the bilan

Run `bash <pp> checkpoint <folder> start --skill new --steps "Charpente|<n. kind name, in the fiche's order>|Contrôles|Bilan"`; after each step, `… checkpoint <folder> done <n> --command "<command>" --exit <code>`.

1. **Charpente.** Write the description from the fiche (rule R18): the use case, then Soon's phrases quoted « … », then « not for » the neighbour; no summary of the steps; under 500 characters. Run `bash <pp> create <folder> --name <name> --description '<description>'` — with `--hypotheses` when the fiche is not approved. Then `git -C <folder> add -A && git -C <folder> commit -m "feat: charpente de <name>"`.
2. **Each component**, in the fiche's order: follow `${CLAUDE_PLUGIN_ROOT}/skills/add/reference/<kind>.md` — its step 1 is answered in the fiche —; record the red then the green output in `PROGRESS.md`, command and exit code. Once `bash tests/run-all.sh` is green, commit the component alone with the message the fiche plans.
3. **Contrôles.** `bash <pp> check <folder>`, `bash tests/run-all.sh`, `bash <pp> check-triggers <folder> <skill>` for each skill, `bash <pp> cost <folder>` — each command and its exit code kept for the bilan. A cost alert goes to the bilan with `bash <pp> economy <folder>`; no cut is applied.

A refusal or a red suite that a second try does not change: `bash <pp> checkpoint <folder> block "<reason>"` — the reason lands in the fiche's Suivi too —, stop the chain, go to the bilan. Never fix a file of the scaffold by hand: that fix belongs in plugin-plugin.

## 4. Bilan

In French, from what is on disk:

- what is done, component by component, with its commit and its cost (permanent, on invoke);
- the red then green outputs: command, exit code, the decisive line;
- the hypotheses taken, from the fiche;
- the evaluations: run, with verdict and cost; or written and checked by `check-evals`, not run — the static trigger check rules out defects, it does not prove the skill triggers;
- the blockers, from the fiche's Suivi;
- the next step: `/plugin-plugin:release <folder>`, when Soon wants to publish.
