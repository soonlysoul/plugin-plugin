#!/usr/bin/env bash
# pp.sh create: refuses a name out of the rule or already taken (marketplace soon, GitHub
# repository, both read through a gh stub), a folder holding anything but an approved framing and
# Claude Code's local settings; leaves a refused folder identical byte for byte; creates a plugin
# whose own suite and strict validation pass with no hand edit, local settings left as they were.
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
SUITE=test_create
PP="$PLUGIN_ROOT/scripts/pp.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# A gh stub: the marketplace soon lists plugin-alpha and plugin-beta; the repository
# soonlysoul/plugin-taken-repo exists; STUB_GH_FAIL=1 makes every call fail like a network error,
# STUB_GH_REPO_FAIL=1 only the repository lookups.
mkdir "$work/stub"
cat >"$work/stub/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_GH_LOG:-/dev/null}"
if [[ ${STUB_GH_FAIL:-0} == 1 ]]; then echo "error connecting to api.github.com" >&2; exit 1; fi
case "$*" in
  "api repos/soonlysoul/claude-plugins/contents/.claude-plugin/marketplace.json"*)
    printf '%s' '{"name":"soon","owner":{"name":"Soon"},"plugins":[{"name":"plugin-alpha","source":{"source":"github","repo":"soonlysoul/plugin-alpha"}},{"name":"plugin-beta","source":{"source":"github","repo":"soonlysoul/plugin-beta"}}]}' ;;
  "api repos/soonlysoul/plugin-taken-repo"*) echo '{"full_name":"soonlysoul/plugin-taken-repo"}' ;;
  "api repos/soonlysoul/"*) if [[ ${STUB_GH_REPO_FAIL:-0} == 1 ]]; then echo "error connecting to api.github.com" >&2; exit 1; fi ;;&
  "api repos/soonlysoul/"*) echo '{"message":"Not Found","status":"404"}'; echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
  *) echo "gh stub: unexpected arguments: $*" >&2; exit 3 ;;
esac
EOF
chmod +x "$work/stub/gh"
STUBPATH="$work/stub:$PATH"

# framed <dir> [draft]: a folder holding an approved framing, or a draft one.
framed() {
  mkdir -p "$1/docs"
  bash "$PP" init-state "$1" >/dev/null
  printf '# PRD — essai\n\n**Statut : BROUILLON**\n\nUn plugin d essai.\n' >"$1/docs/PRD.md"
  printf '# Architecture — essai\n\n**Statut : BROUILLON**\n\nAucun composant.\n' >"$1/docs/ARCHITECTURE.md"
  if [[ ${2:-} != draft ]]; then
    bash "$PP" approve "$1/docs/PRD.md" --quote "je valide" >/dev/null
    bash "$PP" approve "$1/docs/ARCHITECTURE.md" --quote "je valide" >/dev/null
  fi
}
# tree_sum <dir>: fingerprint of every path and every file content under <dir>.
tree_sum() {
  (cd "$1" && find . -print0 | sort -z | xargs -0 -I{} sh -c 'printf "%s\n" "{}"; [ -f "{}" ] && sha256sum < "{}"' | sha256sum | cut -d' ' -f1)
}
run_create() {
  local dir=$1 name=$2
  shift 2
  PP_OUTPUT=$(env "$@" "$BASH" "$PP" create "$dir" --name "$name" --description "Plugin d'essai." 2>&1)
  PP_STATUS=$?
}
# refused <label> <dir> <name> <exit> <pattern> [env...]: refused with that exit code and reason,
# the folder identical.
refused() {
  local label=$1 dir=$2 name=$3 code=$4 pattern=$5 before
  shift 5
  before=$(tree_sum "$dir")
  run_create "$dir" "$name" "$@"
  if [[ $PP_STATUS == "$code" ]] && grep -qE -- "$pattern" <<<"$PP_OUTPUT"; then pass "$label : refusé, raison nommée"
  else fail "$label : refusé, raison nommée" "exit $PP_STATUS ; sortie : ${PP_OUTPUT:0:300}"; fi
  [[ $(tree_sum "$dir") == "$before" ]] && pass "$label : dossier identique" || fail "$label : dossier identique"
}

echo "# nom hors règle"
framed "$work/rule"
refused "majuscules" "$work/rule" Plugin-Essai 1 'majuscules' PATH="$STUBPATH"
refused "soulignés" "$work/rule" plugin_essai 1 'soulignés' PATH="$STUBPATH"
refused "préfixe absent" "$work/rule" alpha-forge 1 'préfixe plugin-' PATH="$STUBPATH"
refused "domaine vide" "$work/rule" plugin- 1 'domaine vide' PATH="$STUBPATH"

echo "# nom déjà pris"
refused "dans la marketplace soon" "$work/rule" plugin-alpha 1 'déjà dans la marketplace soon' PATH="$STUBPATH"
refused "dépôt GitHub existant" "$work/rule" plugin-taken-repo 1 'le dépôt soonlysoul/plugin-taken-repo existe' PATH="$STUBPATH"
refused "GitHub illisible" "$work/rule" plugin-essai 2 'bloqué : GitHub' PATH="$STUBPATH" STUB_GH_FAIL=1
refused "dépôt illisible, marketplace lisible" "$work/rule" plugin-essai 2 'bloqué : GitHub illisible \(gh api repos/soonlysoul/plugin-essai\)' PATH="$STUBPATH" STUB_GH_REPO_FAIL=1
no_gh=$(path_without gh)
refused "gh absent" "$work/rule" plugin-essai 2 'bloqué : gh introuvable' PATH="$no_gh"
rm -rf "$no_gh"

echo "# dossier cible"
framed "$work/extra"
printf 'travail existant\n' >"$work/extra/notes.txt"
refused "fichier hors cadrage" "$work/extra" plugin-essai 1 'notes\.txt' PATH="$STUBPATH"
# Claude Code's local settings (plugins enabled for this folder) sit beside the framing; any other
# file of .claude/, its shared settings included, is outside it.
framed "$work/local-extra"
mkdir "$work/local-extra/.claude"
printf '{"enabledPlugins":{"plugin-plugin@soon":true}}\n' >"$work/local-extra/.claude/settings.local.json"
printf 'travail existant\n' >"$work/local-extra/notes.txt"
refused "réglages locaux et fichier hors cadrage : seul le fichier est nommé" "$work/local-extra" plugin-essai 1 \
  'hors cadrage : notes\.txt ; rien' PATH="$STUBPATH"
framed "$work/shared"
mkdir "$work/shared/.claude"
printf '{}\n' >"$work/shared/.claude/settings.json"
refused "réglages partagés de Claude Code" "$work/shared" plugin-essai 1 'hors cadrage : \.claude/settings\.json ; rien' \
  PATH="$STUBPATH"
framed "$work/draft" draft
refused "cadrage en brouillon" "$work/draft" plugin-essai 1 'cadrage non approuvé : docs/PRD\.md \(BROUILLON\)' PATH="$STUBPATH"
framed "$work/forged" draft
sed -i 's/^\*\*Statut : BROUILLON\*\*$/**Statut : APPROUVÉ** le 2026-10-19 (« je valide »)./' "$work/forged/docs/PRD.md" "$work/forged/docs/ARCHITECTURE.md"
refused "approbation écrite à la main" "$work/forged" plugin-essai 1 'cadrage non approuvé : docs/PRD\.md' PATH="$STUBPATH"
run_create "$work/nope" plugin-essai PATH="$STUBPATH"
[[ $PP_STATUS == 1 && $PP_OUTPUT == *"cadrage non approuvé"* && ! -e $work/nope ]] \
  && pass "dossier sans cadrage : refusé, rien n'est créé" || fail "dossier sans cadrage : refusé, rien n'est créé" "exit $PP_STATUS ; ${PP_OUTPUT:0:200}"

echo "# création"
target="$work/plugin-essai"
framed "$target"
framing_before=$( (cd "$target" && sha256sum docs/PRD.md docs/ARCHITECTURE.md .plugin-plugin/approvals.log) )
# As in every folder of ~/Documents/plugins: plugin-plugin enabled for this folder only.
mkdir "$target/.claude"
printf '{"enabledPlugins":{"plugin-plugin@soon":true}}\n' >"$target/.claude/settings.local.json"
local_before=$(sha256sum <"$target/.claude/settings.local.json")
log="$work/gh.log"
# VERSION, KEYWORDS and the marketplace's descriptions from the environment never reach a created
# plugin (rebuild sets them).
run_create "$target" plugin-essai PATH="$STUBPATH" STUB_GH_LOG="$log" VERSION=9.9.9 KEYWORDS='["fuite"]' \
  MARKET_DESCRIPTION=fuite ENTRY_DESCRIPTION=fuite
if [[ $PP_STATUS == 0 ]]; then pass "create : exit 0"; else fail "create : exit 0" "exit $PP_STATUS ; sortie : $(tail -n 15 <<<"$PP_OUTPUT" | tr '\n' '|')"; fi
grep -qF 'api repos/soonlysoul/claude-plugins/contents/.claude-plugin/marketplace.json' "$log" 2>/dev/null \
  && pass "la marketplace est lue sur GitHub par gh api" || fail "la marketplace est lue sur GitHub par gh api"
grep -qE '^api repos/soonlysoul/plugin-essai( |$)' "$log" 2>/dev/null && pass "le dépôt soonlysoul/plugin-essai est cherché" \
  || fail "le dépôt soonlysoul/plugin-essai est cherché"
grep -qE 'suite du plugin créé : exit 0' <<<"$PP_OUTPUT" && pass "create lance la suite du plugin créé, qui passe" \
  || fail "create lance la suite du plugin créé, qui passe" "$(tail -n 5 <<<"$PP_OUTPUT" | tr '\n' '|')"
for file in .claude-plugin/plugin.json .claude-plugin/marketplace.json LICENSE README.md CHANGELOG.md PROGRESS.md .gitignore \
  docs/INSTALLATION.md docs/USER_GUIDE.md docs/SECURITY.md docs/TROUBLESHOOTING.md docs/QUESTIONS.md \
  tests/lib.sh tests/headers.sh tests/mcp.sh tests/run-all.sh tests/static/test_manifest.sh tests/static/test_paths.sh \
  tests/static/test_run_all.sh tests/static/test_headers.sh; do
  [[ -f $target/$file ]] && pass "créé : $file" || fail "créé : $file"
done
jq -e '.name == "plugin-essai" and .version == "0.1.0" and .description == "Plugin d'"'"'essai." and .author == {name: "Soon"}
       and .license == "MIT" and .homepage == "https://github.com/soonlysoul/plugin-essai" and .repository == .homepage
       and (has("keywords") | not)' \
  "$target/.claude-plugin/plugin.json" >/dev/null 2>&1 && pass "plugin.json au modèle, sans e-mail" \
  || fail "plugin.json au modèle, sans e-mail" "$(cat "$target/.claude-plugin/plugin.json" 2>&1 | head -c 300)"
cmp -s "$target/docs/QUESTIONS.md" "$PLUGIN_ROOT/docs/QUESTIONS.md" && pass "les consignes de questions, écrites une fois, posées telles quelles (R10)" \
  || fail "les consignes de questions, écrites une fois, posées telles quelles (R10)"
grep -q '@' "$target/.claude-plugin/plugin.json" 2>/dev/null && fail "aucune adresse e-mail dans plugin.json" || pass "aucune adresse e-mail dans plugin.json"
jq -e '.description == "Local marketplace for the plugin-essai Claude Code plugin." and .plugins[0].description == "Plugin d'"'"'essai."' \
  "$target/.claude-plugin/marketplace.json" >/dev/null 2>&1 && pass "marketplace.json décrite par la charpente" \
  || fail "marketplace.json décrite par la charpente" "$(jq -c . "$target/.claude-plugin/marketplace.json" 2>&1 | head -c 300)"
personal=$(grep -rnE --exclude-dir=.git '/home/|/Users/|/nix/store/' "$target" 2>/dev/null)
[[ -z $personal ]] && pass "aucun chemin personnel ni du store dans ce qui est produit" \
  || fail "aucun chemin personnel ni du store dans ce qui est produit" "$personal"
[[ -e $target/CLAUDE.md ]] && fail "aucun CLAUDE.md à la racine" || pass "aucun CLAUDE.md à la racine"
[[ $( (cd "$target" && sha256sum docs/PRD.md docs/ARCHITECTURE.md .plugin-plugin/approvals.log) ) == "$framing_before" ]] \
  && pass "le cadrage approuvé est laissé intact" || fail "le cadrage approuvé est laissé intact"
[[ $(git -C "$target" symbolic-ref --short HEAD 2>/dev/null) == main ]] && pass "git initialisé, branche main" \
  || fail "git initialisé, branche main"
[[ $(sha256sum <"$target/.claude/settings.local.json" 2>/dev/null) == "$local_before" ]] \
  && pass "les réglages locaux de Claude Code sont laissés intacts" || fail "les réglages locaux de Claude Code sont laissés intacts"
git -C "$target" check-ignore -q .claude/settings.local.json 2>/dev/null \
  && pass "les réglages locaux de Claude Code restent hors de git (.gitignore)" \
  || fail "les réglages locaux de Claude Code restent hors de git (.gitignore)"

echo "# le plugin créé, sans retouche"
suite_output=$(cd "$work" && bash "$target/tests/run-all.sh" 2>&1)
suite_status=$?
[[ $suite_status == 0 ]] && pass "bash tests/run-all.sh du plugin créé : exit 0" \
  || fail "bash tests/run-all.sh du plugin créé : exit 0" "exit $suite_status ; $(tail -n 12 <<<"$suite_output" | tr '\n' '|')"
grep -qx 'échouées : 0' <<<"$suite_output" && pass "son bilan compte zéro échec" || fail "son bilan compte zéro échec"
grep -qx 'OVER_BUDGET=alert' "$target/tests/run-all.sh" 2>/dev/null \
  && pass "au-delà du budget de contexte, sa suite alerte sans échouer" || fail "au-delà du budget de contexte, sa suite alerte sans échouer"
for target_name in . .claude-plugin/plugin.json; do
  grep -qE "^  ok +${target_name//./\\.}$" <<<"$suite_output" && pass "sa validation stricte passe : $target_name" \
    || fail "sa validation stricte passe : $target_name"
done
check_output=$("$BASH" "$PP" check "$target" 2>&1)
[[ $? == 0 ]] && grep -q '^écarts : 0' <<<"$check_output" && pass "pp.sh check : aucun écart au modèle" \
  || fail "pp.sh check : aucun écart au modèle" "$(tr '\n' '|' <<<"$check_output" | head -c 400)"
refused "plugin déjà créé" "$target" plugin-essai 1 'hors cadrage' PATH="$STUBPATH"

echo "# la description rendue telle quelle"
# From bash 5.2, an & in the replacement of a pattern substitution stands for the matched text.
amp="$work/plugin-amp"
framed "$amp"
PP_OUTPUT=$(env PATH="$STUBPATH" "$BASH" "$PP" create "$amp" --name plugin-amp --description 'Notes & brouillons, a\b compris.' 2>&1)
grep -qxF 'Notes & brouillons, a\b compris.' "$amp/README.md" 2>/dev/null \
  && pass "README : la description telle quelle, & compris" \
  || fail "README : la description telle quelle, & compris" "$(sed -n 3p "$amp/README.md" 2>&1)"

echo "# test_paths : un outil sans extension sous scripts/ (décision a)"
# A tool named without .sh gets the tests of every other script (decision a); a
# data file there, without a shebang, is not a script.
tool_copy="$work/outil/plugin-essai"
mkdir -p "$work/outil" && cp -a "$target" "$tool_copy"
mkdir -p "$tool_copy/scripts" "$tool_copy/skills/demo"
printf '#!/usr/bin/env bash\necho ok\n' >"$tool_copy/scripts/outil"
printf 'Notes de l outil.\n' >"$tool_copy/scripts/LISEZMOI"
printf -- '---\nname: demo\ndescription: "Démo."\n---\n\nbash "${CLAUDE_PLUGIN_ROOT}/scripts/outil"\n' >"$tool_copy/skills/demo/SKILL.md"
# The copy's own test_paths, never the plugin a mutated run points PLUGIN_UNDER_TEST at.
paths_of() { PATHS_OUTPUT=$(env -u PLUGIN_UNDER_TEST "$BASH" "$tool_copy/tests/static/test_paths.sh" 2>&1); PATHS_STATUS=$?; }
paths_of
[[ $PATHS_STATUS == 0 ]] && grep -qE '^  ok +scripts/outil : bash -n$' <<<"$PATHS_OUTPUT" && grep -qE '^  ok +outil est cité par' <<<"$PATHS_OUTPUT" \
  && pass "outil sans extension : contrôlé comme un script, et vert" \
  || fail "outil sans extension : contrôlé comme un script, et vert" "exit $PATHS_STATUS ; $(grep -E 'outil|ÉCHEC' <<<"$PATHS_OUTPUT" | tr '\n' '|')"
grep -q 'LISEZMOI' <<<"$PATHS_OUTPUT" && fail "fichier de données sans shebang sous scripts/ : pas un script" "$(grep LISEZMOI <<<"$PATHS_OUTPUT")" \
  || pass "fichier de données sans shebang sous scripts/ : pas un script"
printf '#!/usr/bin/env bash\nif then\n' >"$tool_copy/scripts/outil"
paths_of
grep -qE '^  ÉCHEC +scripts/outil : bash -n$' <<<"$PATHS_OUTPUT" && pass "outil sans extension qui ne se lit pas : bash -n échoue" \
  || fail "outil sans extension qui ne se lit pas : bash -n échoue" "$(grep outil <<<"$PATHS_OUTPUT" | tr '\n' '|')"
printf '#!/bin/sh\necho ok\n' >"$tool_copy/scripts/outil"
paths_of
grep -qE '^  ÉCHEC +scripts/outil : #!/usr/bin/env bash$' <<<"$PATHS_OUTPUT" && pass "outil sans extension en #!/bin/sh : refusé" \
  || fail "outil sans extension en #!/bin/sh : refusé" "$(grep outil <<<"$PATHS_OUTPUT" | tr '\n' '|')"
printf '#!/usr/bin/env bash\necho ok\n' >"$tool_copy/scripts/outil"
printf -- '---\nname: demo\ndescription: "Démo."\n---\n\nRien.\n' >"$tool_copy/skills/demo/SKILL.md"
paths_of
grep -qE '^  ÉCHEC +outil est cité par' <<<"$PATHS_OUTPUT" && pass "outil sans extension cité par aucun skill : refusé" \
  || fail "outil sans extension cité par aucun skill : refusé" "$(grep outil <<<"$PATHS_OUTPUT" | tr '\n' '|')"

echo "# une fiche à la place du cadrage"
# fiched <dir> [draft|incomplete]: a folder holding a fiche, complete and approved by default.
fiched() {
  local f="$1/docs/FICHE.md"
  bash "$PP" fiche-init "$1" >/dev/null
  bash "$PP" fiche-add "$1" --kind skill --name demo >/dev/null
  sed -i 's/^- nom : …$/- nom : [dit] plugin-fiche/; s/^- évaluations payantes : …$/- évaluations payantes : [dit] Non/' "$f"
  [[ ${2:-} == incomplete ]] || sed -i 's/ : …$/ : [ajouté] une valeur/' "$f"
  [[ ${2:-} == draft || ${2:-} == incomplete ]] || bash "$PP" approve "$f" --quote "Oui" >/dev/null
}
run_create_with() {
  local dir=$1 name=$2
  shift 2
  PP_OUTPUT=$(env PATH="$STUBPATH" "$BASH" "$PP" create "$dir" --name "$name" --description "Plugin d'essai." "$@" 2>&1)
  PP_STATUS=$?
}
fiched "$work/fiche-draft" draft
refused "fiche en brouillon" "$work/fiche-draft" plugin-fiche 1 'fiche non approuvée : docs/FICHE\.md \(BROUILLON\).*--hypotheses' PATH="$STUBPATH"
fiched "$work/fiche-forged" draft
sed -i 's/^\*\*Statut : BROUILLON\*\*$/**Statut : APPROUVÉ** le 2026-12-01 (« Oui »)./' "$work/fiche-forged/docs/FICHE.md"
refused "fiche approuvée à la main" "$work/fiche-forged" plugin-fiche 1 'fiche non approuvée.*journal des accords' PATH="$STUBPATH"
fiched "$work/fiche-name"
refused "nom autre que celui de la fiche" "$work/fiche-name" plugin-autre 1 'la fiche nomme plugin-fiche' PATH="$STUBPATH"
fiched "$work/fiche-incomplete" incomplete
before=$(tree_sum "$work/fiche-incomplete")
run_create_with "$work/fiche-incomplete" plugin-fiche --hypotheses
[[ $PP_STATUS == 1 && $PP_OUTPUT == *"fiche incomplète"* && $(tree_sum "$work/fiche-incomplete") == "$before" ]] \
  && pass "--hypotheses, fiche incomplète : refusé, dossier identique" || fail "--hypotheses, fiche incomplète : refusé, dossier identique" "exit $PP_STATUS ; ${PP_OUTPUT:0:300}"
target="$work/fiche-ok/plugin-fiche"
mkdir -p "$work/fiche-ok"
fiched "$target"
fiche_before=$(sha256sum <"$target/docs/FICHE.md")
run_create_with "$target" plugin-fiche
[[ $PP_STATUS == 0 ]] && pass "fiche approuvée seule : créé" || fail "fiche approuvée seule : créé" "exit $PP_STATUS ; $(tail -n 8 <<<"$PP_OUTPUT" | tr '\n' '|')"
[[ $(sha256sum <"$target/docs/FICHE.md") == "$fiche_before" ]] && pass "la fiche approuvée est laissée intacte" || fail "la fiche approuvée est laissée intacte"
run_pp_check=$("$BASH" "$PP" check "$target" 2>&1)
grep -q '^écarts : 0' <<<"$run_pp_check" && pass "plugin créé d'une fiche : check à zéro écart" \
  || fail "plugin créé d'une fiche : check à zéro écart" "$(tr '\n' '|' <<<"$run_pp_check" | head -c 400)"
target="$work/fiche-hyp/plugin-fiche"
mkdir -p "$work/fiche-hyp"
fiched "$target" draft
run_create_with "$target" plugin-fiche --hypotheses
[[ $PP_STATUS == 0 ]] && pass "--hypotheses, fiche complète non approuvée : créé" || fail "--hypotheses, fiche complète non approuvée : créé" "exit $PP_STATUS ; $(tail -n 8 <<<"$PP_OUTPUT" | tr '\n' '|')"
grep -qE 'hypothèses.*aucun commit' <<<"$PP_OUTPUT" && pass "--hypotheses : le dit, et qu'aucun commit ne suit" \
  || fail "--hypotheses : le dit, et qu'aucun commit ne suit" "${PP_OUTPUT:0:300}"
[[ -z $(git -C "$target" log --oneline 2>/dev/null) ]] && pass "--hypotheses : aucun commit" || fail "--hypotheses : aucun commit"

finish
