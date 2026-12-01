---
name: add
description: "Add one component to an existing plugin of Soon's model — skill, hook, agent, script, existing MCP server — test first, then committed. Use when Soon wants a new component in such a plugin: « ajoute un hook à plugin-… », « ajoute un agent à plugin-… », « ajoute un script à plugin-… »; not for a new plugin (new) nor checking one (check)."
argument-hint: "[dossier du plugin] [type] [nom]"
when_to_use: "In a plugin at the model of docs/MODEL.md."
---

# Add a component

Address the user in French unless they write in another language.

**Key rules — they hold after a compaction too.**

- The path of `new`, smaller: a short Interview, a mini-fiche, one approval, then the chain with no question until the bilan. Read `${CLAUDE_PLUGIN_ROOT}/docs/QUESTIONS.md` before the Interview.
- The component is written test first: red, then green, both outputs recorded in the plugin's `PROGRESS.md` with the command and the exit code. A local commit after the green suite, made without an approval; never a push.
- A blocker — the same command failing twice the same way, a missing prerequisite — stops the chain and goes to the bilan.
- Without AskUserQuestion (a subagent, `claude -p`): the recommended values become hypotheses, the component is written, nothing is committed.

The tool of every step is `${CLAUDE_PLUGIN_ROOT}/scripts/pp.sh`, written `<pp>` below.

## 1. The plugin — no question

Take the plugin folder, the kind and the name from the arguments. Run `bash <pp> check <folder>`: with any gap, relay them and stop — plugin-plugin adds only to a plugin at the model. A kind out of the model — MCP server code, a channel, a language server, an output style, a classic command, a plugin option, a dependency between plugins —: `bash <pp> out-of-scope <kind>` gives the refusal, the reason and what would reopen it; relay it and stop. Run `bash <pp> inventory`: a hook already set on the same event and tools, a skill quoting the same words, go into the mini-fiche.

A folder without `.plugin-plugin/` holds a plugin plugin-plugin did not create: run its suite first, `bash tests/run-all.sh` in its folder, and keep the suites that pass, the baseline; its mini-fiche goes into its `PROGRESS.md`, under « Mini-fiche — <kind> <name> », with the same lines — `init-state` would add files outside the component.

## 2. Interview

Read `${CLAUDE_PLUGIN_ROOT}/docs/QUESTIONS.md`. In a managed plugin, `bash <pp> fiche-add <folder> --kind <kind> --name <name>` when it holds `docs/FICHE.md`, else `bash <pp> fiche-init <folder> --mini` first; `bash <pp> fiche-check <folder>` lists the lines left. The kind, when the arguments do not give it, is the first question: the one the need calls for — a deterministic check is a hook or a script, a judgment a skill, a bounded task an agent, an existing server an MCP server. Then only the lines of that kind — for a hook, its event, tools, mode, context and one example caught and one ignored; for an agent, its model, tools and write folders; for a skill, the phrases that must trigger it and the near ones that must not, and its Bash need —, what stays out of scope, and paid evaluations (« Non » recommended; the estimate `fiche-check` gives, quoted in the question). Each answer goes on its line with Edit, its source first.

## 3. Fiche — one approval

Present the mini-fiche, then ask for its approval in AskUserQuestion, « Ajouter <kind> <name> ? », « Non » then « Oui », and stop. On « Oui », in a managed plugin: `bash <pp> approve <folder>/docs/FICHE.md --quote '<the answer, verbatim>'`; elsewhere, the answer is quoted in the mini-fiche of `PROGRESS.md`. « Non », or a note: correct the lines, present it again.

## 4. Chain — no question until the bilan

Where there is `.plugin-plugin/`: `bash <pp> checkpoint <folder> start --skill add --steps "<the steps of the kind's reference>"`; after each step, `… checkpoint <folder> done <n> --command "<command>" --exit <code>`; on a blocker, `… checkpoint <folder> block "<reason>"`.

- **Skill**: `${CLAUDE_PLUGIN_ROOT}/skills/add/reference/skill.md`.
- **Hook**: `${CLAUDE_PLUGIN_ROOT}/skills/add/reference/hook.md`.
- **Agent**: `${CLAUDE_PLUGIN_ROOT}/skills/add/reference/agent.md`.
- **MCP server**: `${CLAUDE_PLUGIN_ROOT}/skills/add/reference/mcp.md`.
- **Script** of `scripts/`: `${CLAUDE_PLUGIN_ROOT}/skills/add/reference/script.md`.

Follow it — its step 1 is answered in the mini-fiche. Then run `bash tests/run-all.sh` in the plugin's folder and `bash <pp> cost <folder>`, and for a skill `bash <pp> check-triggers <folder> <skill>`. With a baseline, a suite that passed and fails now, other than the component's own test, holds what the component changed: a blocker for the bilan — that test belongs to the plugin, not to the component. Add the component under « Ajouté » in the « en cours » section at the top of its `CHANGELOG.md` — above a dated section, open `## [à venir] — en cours` first —, then commit the component alone: `feat(<kind>): <name>`.

## 5. Bilan

The component and its commit; red then green, each command with its exit code; its cost, permanent and on invoke, with any alert; the hypotheses; the evaluations run, or written and not run — the static trigger check rules out defects, it does not prove the skill triggers —; the blockers.
