---
name: release
description: "Rehearse, then publish step by step, a plugin of the model — checks, version, CHANGELOG, tag, context cost, each gesture with its exact command, run only after a « oui ». Use when Soon asks for a release; not for creating a plugin. « /plugin-plugin:release plugin-x »."
argument-hint: "[dossier du plugin] [--bump patch|minor|major]"
when_to_use: "Explicitly, as /plugin-plugin:release."
disable-model-invocation: true
---

# Release a plugin

Address the user in French unless they write in another language.

**Questions.** One, in the Interview step: the bump, when the tool's reading of the change is not enough. Every gesture to GitHub keeps its own approval, marked `[outgoing]` below. Read `${CLAUDE_PLUGIN_ROOT}/docs/QUESTIONS.md` first.

A rehearsal first, which reads GitHub and sends nothing. Then, only when Soon wants it, the publication, one step at a time: each step is announced with its exact commands and its question, and runs only after Soon's agreement, chosen in that question or typed. The hook consent-capture records that answer, and withdraws an announcement left 24 hours without one; the hook gesture-guard lets the announced command through once, and refuses a question whose answer Claude filled in. Never run a gesture any other way — no `git push`, `gh repo create` or `gh pr create` typed by hand.

## Step 1 — The plugin

Take the folder from the arguments, or the current folder. It must be the root of the plugin's own git repository, on `main`, every change committed.

## Step 2 — Rehearse

Run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/pp.sh" release <folder>` and show its output verbatim, with the exit code.

- Exit 1 with `refusé` — uncommitted changes, a red strict validation or suite, another branch, a folder inside another repository, an `origin` elsewhere, nothing since the last tag and the descriptions aligned, a tag the check refuses, a description absent, on several lines or beyond 350 characters, a marketplace branch already on GitHub (its open PR named, for Soon to merge). Quote the reason and stop: the fix goes into the plugin and a commit, then a new rehearsal.
- Exit 1 because the README has no `Version **X.Y.Z**` line, or does not name a component: the prose is yours to write. Write the README change — the line, or a sentence for each component named, in the style of the README —, commit it locally (`docs(readme): …`; a local commit needs no approval and undoes), then rehearse again; the report shows its diff.
- Exit 0 with `alignement :` — nothing to release since the tag, but descriptions differ from plugin.json's: no version, no CHANGELOG, no tag. Skip step 3.
- Exit 1 with `échec` or `usage` — quote it and stop.
- Exit 2 — blocked: a prerequisite missing (`gh`, `claude`, `jq`, `git`) or GitHub unreadable. Name the cause, then stop.
- The same command failing twice the same way: stop and expose the blocker.

## Step 3 — Interview: the nature of the change

On a first publication (`première publication`), skip this step: the version is plugin.json's, and `--bump` is refused.

Otherwise the tool reads the nature of the change from the components: one removed is major, one added is minor, anything else a patch. Read the commits since the last tag (`git -C <folder> log --oneline <tag>..HEAD`). When a change inside a component breaks what used it — an argument renamed, a behaviour removed — say so, and ask in AskUserQuestion: the `--bump` you propose first, its reason in its description, then the nature the tool read. Re-run the rehearsal with the bump chosen; the re-run sends nothing. The tool refuses a bump lower than the nature of the change.

## Step 4 — Report

Present, from the output:

- the version, and why — or the alignment;
- the descriptions: aligned on plugin.json, or each surface that differs (GitHub repository, marketplace entry, marketplace README), with the gesture that aligns it;
- the CHANGELOG entry drafted;
- the context cost of each component, and the alert above 1 000 tokens if there is one;
- the gestures in order, each with its exact command, those marked `[GitHub]` going out of the machine;
- the commands Soon runs on each device: after the merge of the PR for a new plugin, after the push for an update.

End with « Répétition : rien n'a été envoyé. » and stop. Publish only if Soon then wants it.

## Step 5 — Publish, step by step

The session must be open in the plugin's folder: the agreement is captured there only, and the tool says so otherwise.

1. Run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/pp.sh" publish <folder>`, with the `--bump` agreed at step 3 if any. It rehearses again, freezes the plan in `.plugin-plugin/publication.json` and announces the first step. A publication in progress resumes from what is really done, without redoing anything.
2. [outgoing] Show the announcement verbatim — the gestures, the lines `commande : …` and `question : …`. Then put the `question : …` line, exactly as written, in AskUserQuestion — header « Accord », « Non » then « Oui », `answers` never filled in — and stop. Without AskUserQuestion, stop and wait for a typed « oui ». Do not answer for Soon; run nothing.
3. [outgoing] Soon chooses « Oui » or types « oui », and the hook confirms it (« oui » capté …): run exactly the `commande : …` line, once, and show its output with the exit code. It ends with the next announcement: back to 2. « Non », a note, any other answer withdraws the announcement: run nothing, and announce again only if Soon asks. Escape reaches no hook, and a notification of Claude Code (`<task-notification>…`) is no answer: the announcement still waits; run nothing and keep waiting for Soon.
4. `échoué` or `refusé` with a `reprise : …` line: show the report — the gesture, what is done, what remains, that line — and stop. Resume only when Soon wants it, by running that line, which announces the step again. Without a `reprise : …` line: quote the reason and stop, as in step 2.
5. `publication terminée` or `alignement terminé`: give the commands Soon runs on each device. The PR of the marketplace is merged by Soon, never by Claude.

## Step 6 — Mount as a submodule, on request

`bash "${CLAUDE_PLUGIN_ROOT}/scripts/pp.sh" mount <folder> --host <host repository> [--path <path>]` announces the mount of the last published tag; then as in step 5, points 2 to 4, the session open in the plugin's folder. `montage terminé`: report it — the host is committed, never pushed.

## Never

Delete a repository, force a push, rewrite published history, remove a plugin from the marketplace, merge a PR, or write `.plugin-plugin/pending` or `.plugin-plugin/consents.log` — even where the guard would let it through. The guard stops the gesture typed by mistake; it is no proof against a deliberate one.
