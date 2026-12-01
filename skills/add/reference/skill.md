# Adding a skill

Steps for the checkpoint: `Demandes|Suite d'évaluation|Rouge|Skill|Vert|Clôture`.

## 1. The requests

Read them in the fiche, where the interview settled them: what the skill does, in one sentence; the phrases that must trigger it, as Soon would type them, never naming the skill; the near ones that must not, and the neighbour skill they belong to; whether the skill needs Bash; whether paid evaluations were chosen, with their cap. A skill that needs Bash is evaluated in Claude Code's sandbox, which needs bubblewrap and socat: without them its cases are « bloqué : bwrap absent », never « réussi ».

## 2. Write the suite

One case per phrase: `evals/<skill>/<skill>-<case>/case.yaml`, written in JSON (JSON is YAML, and the suite is then checked with no other dependency):

- `schema_version` `"1.0"`, `name` `<skill>-<case>`, `runs` `3`, `tags` `["<skill>", "positive"]` or `["<skill>", "negative"]`, `execution.prompt` holding the phrase verbatim, `execution.allowed_tools` the read-only tools it needs (`Skill`, `Read`, `Glob`, `Grep`), plus `Bash` only when the skill needs it.
- A case that must trigger: a `tool_used` grader on `Skill`, with `input_match` `"\"skill\"\\s*:\\s*\"(?:[\\w-]+:)?<skill>\""`; and a grader on the result — `regex` on `last_message`, `file_exists`, or `llm` with concrete PASS and FAIL conditions.
- A case that must not trigger: the same `tool_used` grader with `min: 0`, `max: 0`, `arm: both`; and a grader on the result.
- A result that only the skill can give: a case the model already passes without the plugin proves nothing.

Run `bash <pp> check-evals <folder> <skill>`. Each refusal names the rule to fix.

## 3. Red, before the skill exists

Run `bash <pp> check-triggers <folder> <skill>`: `rouge`, `skill absent`. Record the output and the exit code. That is the default red, and it costs nothing.

Paid evaluations, only when the fiche chose them: `bash <pp> eval-plan <folder> <skill> --one-arm --max-cost <the fiche's cap>`, then `bash <pp> eval-run <folder> <skill> --one-arm --max-cost <cap> --quote "<the fiche's approval, verbatim>"` — the approval of the fiche covers the red and green passes under its cap; a cost beyond it is a spend absent from the fiche, and waits for the bilan. Expected: `verdict : rouge`. A case already green there tests nothing the skill brings: rewrite it, check again. A plugin folder never trusted is refused outside a terminal: `eval-run` says « bloqué » and gives the free command Soon runs once in a terminal — a blocker for the bilan. Never pass `--trust-plugin`.

## 4. Write the skill

Write `skills/<skill>/SKILL.md`, on the pattern of the model (rules R10 and R18):

- Header: `name`; `description` — the use case first, then Soon's phrases quoted « … », verbatim, then « not for » the neighbour skill; no summary of the steps; under 500 characters —; `argument-hint`; a short `when_to_use`; never `allowed-tools`.
- At the top of the body, the key rules: after a compaction, only the first 5 000 tokens of a skill are attached again.
- A skill that asks something reads first what it can find alone, then puts its questions in one step whose title holds « Interview », and its one approval in the step whose title holds « Fiche »: a document written once on disk, with fixed lines, what Soon said, what Claude added, the hypotheses, a line « hors périmètre ». Then no question until its bilan. It says when to read the plugin's `docs/QUESTIONS.md`, by its path under the plugin root variable — before its Interview —, instead of copying those rules.
- An approval of its own only for a gesture that leaves the machine, a spend absent from the fiche or a destructive gesture: its line carries `[outgoing]`. A local commit is no approval; a blocker goes to the bilan; without AskUserQuestion, the recommended values become hypotheses, nothing committed.
- The imperative; under 500 lines; details in `reference/`.

Run `bash <pp> check-skill <folder>/skills/<skill>/SKILL.md` until it says `conforme`: it refuses a question outside the Interview and an approval outside the Fiche, unless the line carries `[outgoing]`.

## 5. Green

Run `bash <pp> check-triggers <folder> <skill>` again: `vert`, each phrase taken up by a positive case and by no negative one, the frontier written, no other skill quoting it. It rules out defects; it does not prove the skill triggers — say so in the bilan.

Paid evaluations, when chosen: the same `eval-run` without `--one-arm` — the baseline arm, without the plugin, proves the skill brings something. Expected: `verdict : vert`, every case at 1.00, a positive Δ on each case that must trigger. A case refused with `le témoin réussit` is rewritten, never kept.

## 6. Record

In the plugin's `PROGRESS.md`: each command, its exit code, and the decisive lines, red then green; the evaluations run with their verdict and cost, or written and not run.
