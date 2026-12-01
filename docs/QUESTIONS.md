# Questions

Read by each skill of this plugin that asks something, before its Interview step (rule R10 of the
model of plugin-plugin). Written once, here; each skill says when to read it.

## When

- Two steps only put questions to Soon: the Interview, and the Fiche, for its one approval. Until
  the bilan, nothing else is asked. A gesture that leaves the machine, a spend absent from the
  fiche or a destructive gesture keeps an approval of its own: its line in the skill carries
  `[outgoing]`.
- What can be found alone is read first, without a question: the folder, git, the installed
  plugins and skills.
- Only a question whose answer changes the result. One per call. Five to eight for a simple
  artifact; at ten, say so, and propose to generate with hypotheses.
- An answered line is never asked again: the fiche on disk is the resume point.
- « ça suffit, génère » ends the interview: each line left takes its recommended value, marked
  `[hypothèse]` in the fiche with its reason, and listed in the bilan.

## How

- A choice among known options: AskUserQuestion, one question per call, two to four options, the
  recommended one first, its label ending « (Recommandé) », its reason in its description.
- The approval: AskUserQuestion, « Non » then « Oui », none recommended, `answers` never filled in
  by Claude. Only « Oui », chosen or typed, with no note, agrees; a note, Escape, a notification of
  Claude Code (`<task-notification>…`) or any other answer does not.
- An open question — the need, what stays out of scope, the success criteria —: in text.
- « Non » or a note on the fiche: correct its lines and present it again; the interview does not
  start over.
- A blocker — the same command failing twice, a missing prerequisite — or an open question a
  subagent hands back is no reason to ask: it is noted, the chain stops or goes on without it, and
  it goes to the bilan.

## Without AskUserQuestion

A subagent, or `claude -p` without a permission host, cannot put a question, and nobody would
answer it. Take the recommended values, record each as a hypothesis, generate, and commit
nothing: the bilan lists the hypotheses for Soon to confirm.
