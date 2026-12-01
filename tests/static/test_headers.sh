#!/usr/bin/env bash
# Skill and agent headers, read by a deliberately strict parser (tests/headers.sh). A plugin agent
# whose frontmatter does not parse loads with every field ignored, hence with every tool and no
# message, and the official validator accepts it: this test is the guard. Structure only: known
# keys, name, tools declared and known, never Agent, a reviewer without Write nor Edit, the
# report format, 1 536 characters, under 500 lines, no $0-$9.
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
SUITE=test_headers
HEADERS="$PLUGIN_ROOT/tests/headers.sh"

if [[ ! -f $HEADERS ]]; then
  fail "tests/headers.sh présent" "absent : $HEADERS"
  finish
  exit
fi
# shellcheck source=../headers.sh
source "$HEADERS"

echo "# l'analyseur strict refuse les en-têtes cassés"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf -- '---\nname: ok\ndescription: Un en-tête valide.\ntools: Read, Grep\n---\nCorps\n' >"$work/valid.md"
printf -- '---\nname: x\ndescription: [unclosed\n---\n' >"$work/bracket.md"
printf -- '---\nname: x\ndescription: Use when: anything\n---\n' >"$work/colon.md"
printf -- '---\nname: x\ntools:\n  - Read\n---\n' >"$work/list.md"
printf -- '---\nname: x\nname: y\n---\n' >"$work/duplicate.md"
printf -- '---\nname: x\ndescription: "unbalanced\n---\n' >"$work/quote.md"
printf -- '---\nname: x\ndescription: no end\n' >"$work/unclosed.md"
printf -- 'name: x\n---\n' >"$work/noopen.md"
read_frontmatter "$work/valid.md" && [[ ${FM[tools]} == "Read, Grep" ]] \
  && pass "un en-tête valide est lu" || fail "un en-tête valide est lu" "$FM_ERROR"
for broken in bracket colon list duplicate quote unclosed noopen; do
  if read_frontmatter "$work/$broken.md"; then fail "refuse $broken"; else pass "refuse $broken ($FM_ERROR)"; fi
done

echo "# R10 : une question dans l'interview, un accord sur la fiche, [outgoing] pour ce qui sort"
mkdir -p "$work/r10/demo"
r10() {
  printf -- '---\nname: demo\ndescription: "Démo."\n---\n\n%s\n' "$1" >"$work/r10/demo/SKILL.md"
  R10_ERRORS=$(skill_structure_errors "$work/r10/demo/SKILL.md")
}
clean() { r10 "$2"; [[ -z $R10_ERRORS ]] && pass "$1" || fail "$1" "$R10_ERRORS"; }
flagged() { r10 "$2"; grep -qE -- "$3" <<<"$R10_ERRORS" && pass "$1" || fail "$1" "attendu : $3 ; obtenu : ${R10_ERRORS:-rien}"; }
clean "question dans l'étape Interview" $'# Demo\n\n## 2. Interview\n\nAsk one question per call with AskUserQuestion.'
clean "question dans une sous-section de l'Interview" $'## 2. Interview\n\n### The name\n\nAsk for the name.'
clean "accord dans l'étape Fiche" $'## 3. Fiche\n\nAsk for the one approval: « Non » then « Oui ».'
clean "aucune question" $'## 1. Build\n\nRun the suite, then commit.'
clean "une ligne qui dit de ne pas demander" $'## 4. Chain\n\nNever ask until the bilan. Without AskUserQuestion, take the recommended values.'
clean "un geste qui sort, marqué [outgoing]" $'## 6. Publish\n\n[outgoing] Ask Soon « Oui » for each GitHub gesture.'
flagged "question hors de l'interview" $'## 4. Chain\n\nAsk Soon which name to use.' "^ligne 8 : question hors de l'étape Interview"
flagged "accord après la fiche" $'## 3. Fiche\n\nOne approval.\n\n## 5. Commit\n\nAsk « Oui » before committing.' "^ligne 12 : accord \\(« Oui »\\) hors de l'étape Fiche"
flagged "question avant toute étape" $'**Questions.** Put a choice in AskUserQuestion.' "^ligne 6 : question hors de l'étape Interview"
flagged "« Oui » dans l'interview : un accord hors de la fiche" $'## 2. Interview\n\nAsk « Oui » to go on.' "accord \\(« Oui »\\) hors de l'étape Fiche"
flagged "le défaut cite la marque qui l'exempte" $'## 4. Chain\n\nAsk Soon.' '\[outgoing\]'

echo "# skills et agents du plugin"
shopt -s nullglob
for file in "$PLUGIN_ROOT"/skills/*/SKILL.md; do
  errors=$(skill_structure_errors "$file")
  [[ -z $errors ]] && pass "${file#"$PLUGIN_ROOT"/}" || fail "${file#"$PLUGIN_ROOT"/}" "$(tr '\n' ' ' <<<"$errors")"
done
for file in "$PLUGIN_ROOT"/agents/*.md; do
  errors=$(agent_structure_errors "$file")
  [[ -z $errors ]] && pass "${file#"$PLUGIN_ROOT"/}" || fail "${file#"$PLUGIN_ROOT"/}" "$(tr '\n' ' ' <<<"$errors")"
done
shopt -u nullglob

finish
