#!/usr/bin/env bash
# The fiche, docs/FICHE.md: written once on disk by pp.sh fiche-init, a component section added by
# fiche-add, its fixed lines filled one by one, each marked [dit], [ajouté] or [hypothèse].
# fiche-check lists what the interview has still to ask and says « complète » only once every line
# is filled; a hook's scope line is the text of add-hook --dry-run, which needs no plugin. Approved
# by pp.sh approve, the fiche keeps its section Suivi — where checkpoint block notes a blocker — out
# of its fingerprint; doc-status-guard sends it back to REVUE when anything else changes.
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
SUITE=test_fiche
PP="$PLUGIN_ROOT/scripts/pp.sh"
GUARD="$PLUGIN_ROOT/hooks/scripts/doc-status-guard.sh"

work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT

run_pp() {
  PP_OUTPUT=$("$BASH" "$PP" "$@" 2>&1)
  PP_STATUS=$?
}
expect_pp() {
  if [[ $PP_STATUS == "$2" ]]; then pass "$1"; else fail "$1" "attendu exit $2, obtenu $PP_STATUS ; sortie : ${PP_OUTPUT:0:400}"; fi
}
expect_output() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then pass "$1"; else fail "$1" "motif absent : $2 ; sortie : ${PP_OUTPUT:0:400}"; fi
}
expect_no_output() {
  if ! grep -qE -- "$2" <<<"$PP_OUTPUT"; then pass "$1"; else fail "$1" "motif présent : $2 ; sortie : ${PP_OUTPUT:0:400}"; fi
}
sum() { sha256sum "$1" | cut -d' ' -f1; }
# set_line <fiche> <key> <value>: the first empty line « - key : … » set to « - key : value ».
set_line() {
  KEY=$2 VALUE=$3 awk '!done && $0 == "- " ENVIRON["KEY"] " : …" { print "- " ENVIRON["KEY"] " : " ENVIRON["VALUE"]; done = 1; next } { print }' \
    "$1" >"$1.tmp" && mv "$1.tmp" "$1"
}
guard_edit() {
  jq -nc --arg f "$1" '{session_id: "t", hook_event_name: "PostToolUse", tool_name: "Edit", tool_input: {file_path: $f}}' |
    bash "$GUARD" >/dev/null 2>&1
}

dir="$work/plugin-essai"
fiche="$dir/docs/FICHE.md"

echo "# fiche-init : une fiche à lignes fixes, écrite une fois"
run_pp fiche-init "$dir"
expect_pp "fiche-init, dossier absent : exit 0" 0
[[ -d $dir/.plugin-plugin && -f $dir/.plugin-plugin/approvals.log ]] && pass "fiche-init : l'état du projet est créé" || fail "fiche-init : l'état du projet est créé"
[[ -f $fiche ]] && pass "fiche-init : docs/FICHE.md écrit" || fail "fiche-init : docs/FICHE.md écrit" "$PP_OUTPUT"
grep -qx '\*\*Statut : BROUILLON\*\*' "$fiche" && pass "fiche-init : statut BROUILLON" || fail "fiche-init : statut BROUILLON"
for key in "besoin" "pour qui" "hors périmètre" "critères de succès" "nom" "langue des identifiants" "évaluations payantes"; do
  grep -qxF -- "- $key : …" "$fiche" && pass "ligne fixe vide : $key" || fail "ligne fixe vide : $key"
done
for section in "## Plugin" "## Composants" "## Commits prévus" "## Suivi"; do
  grep -qxF -- "$section" "$fiche" && pass "section : $section" || fail "section : $section"
done
grep -qF '[dit]' "$fiche" && grep -qF '[ajouté]' "$fiche" && grep -qF '[hypothèse]' "$fiche" \
  && pass "fiche-init : les trois sources expliquées" || fail "fiche-init : les trois sources expliquées"
before=$(sum "$fiche")
run_pp fiche-init "$dir"
expect_pp "fiche-init, fiche présente : refusé" 1
expect_output "fiche-init, fiche présente : la fiche est le point de reprise" 'existe déjà.*fiche-check'
[[ $(sum "$fiche") == "$before" ]] && pass "fiche-init, fiche présente : fiche identique" || fail "fiche-init, fiche présente : fiche identique"

echo "# fiche-check : ce que l'interview doit encore demander"
run_pp fiche-check "$dir"
expect_pp "fiche vide : exit 1" 1
for key in "besoin" "pour qui" "hors périmètre" "critères de succès" "nom" "langue des identifiants" "évaluations payantes"; do
  expect_output "fiche vide : « $key » à demander" "à demander : $key\$"
done
expect_output "fiche vide : aucun composant" 'aucun composant'
expect_no_output "fiche vide : aucune estimation des évaluations sans phrase citée" 'estimation'
expect_no_output "fiche vide : jamais complète" '^fiche : complète'
[[ $(sum "$fiche") == "$before" ]] && pass "fiche-check n'écrit rien" || fail "fiche-check n'écrit rien"

echo "# fiche-add : la section d'un composant"
run_pp fiche-add "$dir" --kind skill --name demo
expect_pp "fiche-add skill : exit 0" 0
grep -qxF '### 1. skill demo' "$fiche" && pass "fiche-add : section numérotée" || fail "fiche-add : section numérotée" "$(cat "$fiche")"
for key in "usage" "phrases qui le déclenchent" "phrases voisines qui ne le déclenchent pas" "frontière" "Bash"; do
  grep -qxF -- "- $key : …" "$fiche" && pass "skill : ligne $key" || fail "skill : ligne $key"
done
run_pp fiche-add "$dir" --kind hook --name garde-push
expect_pp "fiche-add hook : exit 0" 0
for key in "événement" "outils" "mode" "contexte" "exemple attrapé" "exemple ignoré" "portée"; do
  grep -qxF -- "- $key : …" "$fiche" && pass "hook : ligne $key" || fail "hook : ligne $key"
done
grep -qE '^- 1\. skill demo : ' "$fiche" && grep -qE '^- 2\. hook garde-push : ' "$fiche" \
  && pass "fiche-add : un commit prévu par composant" || fail "fiche-add : un commit prévu par composant" "$(sed -n '/^## Commits/,/^## Suivi/p' "$fiche")"
awk '/^### 2\. hook garde-push$/ { h = NR } /^## Commits prévus$/ { c = NR } /^## Suivi$/ { s = NR } END { exit !(h && h < c && c < s) }' "$fiche" \
  && pass "fiche-add : sections dans l'ordre, Suivi en dernier" || fail "fiche-add : sections dans l'ordre, Suivi en dernier"
before=$(sum "$fiche")
run_pp fiche-add "$dir" --kind skill --name demo
expect_pp "fiche-add, nom déjà pris : refusé" 1
run_pp fiche-add "$dir" --kind widget --name x
expect_pp "fiche-add, sorte inconnue : refusé" 1
expect_output "fiche-add, sorte inconnue : les sortes nommées" 'skill.*hook.*agent'
run_pp fiche-add "$dir" --kind agent --name Mauvais_Nom
expect_pp "fiche-add, nom hors kebab-case : refusé" 1
[[ $(sum "$fiche") == "$before" ]] && pass "fiche-add refusé : fiche identique" || fail "fiche-add refusé : fiche identique"
run_pp fiche-add "$work/ailleurs" --kind skill --name demo
expect_pp "fiche-add sans fiche : refusé" 1

echo "# fiche-check : sources, nom, évaluations, portée"
set_line "$fiche" "besoin" "[dit] bloquer un push direct sur main"
set_line "$fiche" "pour qui" "Soon"
run_pp fiche-check "$dir"
expect_output "ligne sans source : relevée" 'sans source : pour qui'
sed -i 's/^- pour qui : Soon$/- pour qui : [dit] Soon/' "$fiche"
set_line "$fiche" "hors périmètre" "[ajouté] les autres dépôts"
set_line "$fiche" "critères de succès" "[dit] un push sur main est refusé"
set_line "$fiche" "nom" "[dit] Plugin_Essai"
set_line "$fiche" "langue des identifiants" "[hypothèse] anglais"
set_line "$fiche" "évaluations payantes" "[dit] Oui, 4 sessions"
run_pp fiche-check "$dir"
expect_output "nom hors règle : relevé" 'nom : .*soulignés|nom : .*majuscules'
expect_output "évaluations payantes sans plafond : relevé" 'évaluations payantes : .*plafond'
sed -i 's/^- nom : .*/- nom : [dit] plugin-essai/; s/^- évaluations payantes : .*/- évaluations payantes : [dit] Non/' "$fiche"
for key in "usage" "phrases qui le déclenchent" "phrases voisines qui ne le déclenchent pas" "frontière" "Bash"; do
  set_line "$fiche" "$key" "[ajouté] valeur de $key"
done
set_line "$fiche" "événement" "[dit] PreToolUse"
set_line "$fiche" "outils" "[dit] Bash"
set_line "$fiche" "mode" "[ajouté] fail-closed, un push doit être arrêté"
set_line "$fiche" "contexte" "[ajouté] un dépôt dont la branche est main"
set_line "$fiche" "exemple attrapé" "[dit] git push origin main"
set_line "$fiche" "exemple ignoré" "[dit] git push origin feat/x"
run_pp fiche-check "$dir"
expect_pp "portée vide : incomplète" 1
expect_output "portée vide : le texte à écrire, celui de add-hook --dry-run" 'portée.*avertissement : installé pour le compte'
expect_output "portée vide : les fichiers qu'il écrirait" 'écrirait : hooks/scripts/garde-push\.sh'
scope=$(grep -oE 'portée : \[ajouté\] .*' <<<"$PP_OUTPUT" | head -n 1)
sed -i "s|^- portée : …$|- ${scope//|/\\|}|" "$fiche"
run_pp fiche-check "$dir"
expect_pp "fiche remplie : complète, exit 0" 0
expect_output "fiche remplie : complète" '^fiche : complète'
sed -i 's/^- mode : .*/- mode : [ajouté] fail-open/' "$fiche"
run_pp fiche-check "$dir"
expect_output "mode changé : la portée ne suit plus, relevée" 'portée.*fail-open'
sed -i 's/^- mode : .*/- mode : [ajouté] fail-closed, un push doit être arrêté/; s/^- événement : .*/- événement : [dit] PostToolUse/' "$fiche"
run_pp fiche-check "$dir"
expect_output "PostToolUse fail-closed : le refus de add-hook, relevé" 'PostToolUse ne peut pas bloquer'
sed -i 's/^- événement : .*/- événement : [dit] PreToolUse/' "$fiche"
run_pp fiche-check "$dir"
expect_pp "rétablie : complète" 0

echo "# fiche-check : le coût des évaluations, compté sur les phrases citées"
# One case per quoted phrase, three runs each: the green pass at two arms, the red at one; the rate
# of eval-plan. A plugin-research fiche counted « 8 à 10 sessions, plafond 2 USD » for 8 cases:
# 72 sessions, and the chain could run none of them (2026-12-01).
sed -i 's/^- phrases qui le déclenchent : .*/- phrases qui le déclenchent : [dit] « bloque le push », « pas de push sur main », « garde la branche »/;
  s/^- phrases voisines qui ne le déclenchent pas : .*/- phrases voisines qui ne le déclenchent pas : [ajouté] « pousse ma branche »/' "$fiche"
run_pp fiche-check "$dir"
expect_pp "phrases citées, évaluations « Non » : complète" 0
sed -i 's/^- évaluations payantes : .*/- évaluations payantes : …/' "$fiche"
run_pp fiche-check "$dir"
expect_output "évaluations à demander : l'estimation, comptée sur les phrases" 'évaluations payantes — estimation.*4 cas.*24 sessions.*3,12 à 5,52 USD'
expect_output "évaluations à demander : avec la passe rouge, 9 sessions par cas" '36 sessions.*4,68 à 8,28 USD'
sed -i 's/^- évaluations payantes : .*/- évaluations payantes : [dit] Oui, 4 sessions, 0,30 à 0,90 USD, plafond 2 USD, compte de ce poste/' "$fiche"
run_pp fiche-check "$dir"
expect_pp "plafond sous la passe verte : incomplète" 1
expect_output "plafond sous la passe verte : relevé, avec l'estimation" 'évaluations payantes : plafond 2 USD sous .*24 sessions.*3,12 à 5,52 USD'
sed -i 's/plafond 2 USD/plafond 2,5 USD/' "$fiche"
run_pp fiche-check "$dir"
expect_output "plafond décimal sous la passe verte : relevé" 'plafond 2,5 USD sous'
sed -i 's/plafond 2,5 USD/plafond 3,5 USD/' "$fiche"
run_pp fiche-check "$dir"
expect_pp "plafond entre les deux estimations de la passe verte : complète, l'avertissement est celui d'eval-plan" 0
sed -i 's/plafond 3,5 USD/plafond 9 USD/' "$fiche"
run_pp fiche-check "$dir"
expect_pp "plafond au-dessus de la passe verte : complète" 0
expect_no_output "plafond suffisant : aucune estimation en écart" 'estimation|sous '
sed -i 's/^- évaluations payantes : .*/- évaluations payantes : [dit] Non/' "$fiche"
run_pp fiche-check "$dir"
expect_pp "rétablie, évaluations « Non » : complète" 0

echo "# add-hook --dry-run : sans plugin"
run_pp add-hook "$work/pas-encore" --name garde-push --event PreToolUse --matcher Bash --mode fail-closed --dry-run
expect_pp "--dry-run, plugin absent : exit 0" 0
expect_output "--dry-run, plugin absent : l'avertissement de portée" 'avertissement : installé pour le compte'
[[ ! -e $work/pas-encore ]] && pass "--dry-run, plugin absent : rien créé" || fail "--dry-run, plugin absent : rien créé"
run_pp add-hook "$work/pas-encore" --name garde-push --event PreToolUse --matcher Bash --mode fail-closed
expect_pp "sans --dry-run, plugin absent : refusé" 1

echo "# approve : la fiche, son empreinte, son suivi"
run_pp approve "$fiche" --quote "Oui"
expect_pp "approve docs/FICHE.md : exit 0" 0
grep -qE '^\*\*Statut : APPROUVÉ\*\* le [0-9-]{10} \(« Oui »\)\.$' "$fiche" && pass "fiche approuvée, réponse citée" || fail "fiche approuvée, réponse citée" "$(grep Statut "$fiche")"
grep -qE $'\tdocs/FICHE\\.md\t[0-9a-f]{64}\tOui$' "$dir/.plugin-plugin/approvals.log" && pass "accord consigné avec l'empreinte" || fail "accord consigné avec l'empreinte"
run_pp checkpoint "$dir" start --skill new --steps "charpente|skill demo|hook garde-push|contrôles|bilan"
run_pp checkpoint "$dir" block "gh introuvable dans le PATH"
expect_pp "checkpoint block : exit 0" 0
sed -n '/^## Suivi$/,$p' "$fiche" | grep -qE '^- blocage : .*gh introuvable dans le PATH' \
  && pass "checkpoint block : le blocage noté dans le suivi de la fiche" || fail "checkpoint block : le blocage noté dans le suivi de la fiche" "$(sed -n '/^## Suivi$/,$p' "$fiche")"
guard_edit "$fiche"
grep -q '^\*\*Statut : APPROUVÉ\*\*' "$fiche" && pass "suivi modifié : la fiche reste approuvée" || fail "suivi modifié : la fiche reste approuvée" "$(grep Statut "$fiche")"
sed -i 's/^- besoin : .*/- besoin : [dit] bloquer tout push/' "$fiche"
guard_edit "$fiche"
grep -q '^\*\*Statut : REVUE\*\*' "$fiche" && pass "ligne modifiée : la fiche repasse en REVUE" || fail "ligne modifiée : la fiche repasse en REVUE" "$(grep Statut "$fiche")"
run_pp approve "$fiche" --quote "Oui"
run_pp fiche-add "$dir" --kind script --name lire-branche
expect_pp "fiche-add sur une fiche approuvée : exit 0" 0
expect_output "fiche-add sur une fiche approuvée : à réapprouver, dit" 'réapprouver'
grep -q '^\*\*Statut : REVUE\*\*' "$fiche" && pass "fiche-add sur une fiche approuvée : REVUE" || fail "fiche-add sur une fiche approuvée : REVUE" "$(grep Statut "$fiche")"

echo "# fiche-init --mini : un composant dans un plugin existant"
host="$work/plugin-hote"
mkdir -p "$host/.claude-plugin"
echo '{"name": "plugin-hote"}' >"$host/.claude-plugin/plugin.json"
run_pp fiche-init "$host" --mini
expect_pp "fiche-init --mini : exit 0" 0
grep -qE '^- plugin : \[ajouté\] plugin-hote' "$host/docs/FICHE.md" && pass "mini-fiche : le plugin nommé, lu dans plugin.json" || fail "mini-fiche : le plugin nommé, lu dans plugin.json" "$(cat "$host/docs/FICHE.md")"
grep -qxF -- "- hors périmètre : …" "$host/docs/FICHE.md" && grep -qxF -- "- évaluations payantes : …" "$host/docs/FICHE.md" \
  && pass "mini-fiche : hors périmètre et évaluations à demander" || fail "mini-fiche : hors périmètre et évaluations à demander"
grep -qxF -- "- besoin : …" "$host/docs/FICHE.md" && fail "mini-fiche : sans les lignes du plugin neuf" || pass "mini-fiche : sans les lignes du plugin neuf"
run_pp fiche-init "$work/plugin-sans-manifeste" --mini
expect_pp "fiche-init --mini hors plugin : refusé" 1

finish
