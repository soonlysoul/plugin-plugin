#!/usr/bin/env bash
# pp.sh inventory: before the interview, without a question and writing nothing — the plugins of a
# folder of plugins, the names taken in the marketplace soon (read on GitHub, through a gh stub),
# the hooks installed by event and the skills installed (an account of doubles, CLAUDE_CONFIG_DIR).
# pp.sh check-triggers: the static trigger check of a skill, free — red while the skill is absent;
# green once each phrase its description quotes is taken up by a positive case and by no negative
# one, its frontier written, and no other skill of the plugin or of an installed plugin quoting it.
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
# shellcheck source=../helpers/plugin.sh
source "$(dirname "${BASH_SOURCE[0]}")/../helpers/plugin.sh"
SUITE=test_triggers
PP="$PLUGIN_ROOT/scripts/pp.sh"

work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT
gh_stub "$work/stub"
mkdir -p "$work/fail"
printf '#!/usr/bin/env bash\necho "error connecting to api.github.com" >&2\nexit 1\n' >"$work/fail/gh"
chmod +x "$work/fail/gh"

run_pp() {
  PP_OUTPUT=$(env "${ENVS[@]}" "$BASH" "$PP" "$@" 2>&1)
  PP_STATUS=$?
}
expect_pp() {
  if [[ $PP_STATUS == "$2" ]]; then pass "$1"; else fail "$1" "attendu exit $2, obtenu $PP_STATUS ; sortie : ${PP_OUTPUT:0:500}"; fi
}
expect_output() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then pass "$1"; else fail "$1" "motif absent : $2 ; sortie : $(tr '\n' '|' <<<"$PP_OUTPUT" | head -c 700)"; fi
}
refuse_output() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then fail "$1" "motif présent : $2 ; sortie : $(tr '\n' '|' <<<"$PP_OUTPUT" | head -c 500)"; else pass "$1"; fi
}
tree_sum() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1); }
# skill <dir> <name> <description>
skill() {
  mkdir -p "$1/skills/$2"
  printf -- '---\nname: %s\ndescription: "%s"\n---\n\nCorps.\n' "$2" "$3" >"$1/skills/$2/SKILL.md"
}
# case_of <plugin> <skill> <case> <positive|negative> <prompt>
case_of() {
  mkdir -p "$1/evals/$2/$3"
  jq -n --arg n "$3" --arg tag "$4" --arg s "$2" --arg p "$5" \
    '{schema_version: "1.0", name: $n, tags: [$s, $tag], execution: {prompt: $p}}' >"$1/evals/$2/$3/case.yaml"
}

# An account of doubles: one plugin installed, with two hooks and a skill; an account hook in its
# settings; the installed copy of the plugin under check, whose phrases are its own.
account="$work/compte"
inst="$account/plugins/cache/soon/plugin-voisin/1.0.0"
mkdir -p "$inst/.claude-plugin" "$inst/hooks"
echo '{"name": "plugin-voisin"}' >"$inst/.claude-plugin/plugin.json"
cat >"$inst/hooks/hooks.json" <<'EOF'
{"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "bash", "args": ["${CLAUDE_PLUGIN_ROOT}/hooks/scripts/garde.sh"]}]}],
           "Stop": [{"hooks": [{"type": "command", "command": "bash", "args": ["${CLAUDE_PLUGIN_ROOT}/hooks/scripts/rappel.sh"]}]}]}}
EOF
skill "$inst" deploie "Déploie l'application. Use when Soon says « déploie l'appli ». Not for a build."
self="$account/plugins/cache/soon/plugin-essai/0.1.0"
mkdir -p "$self/.claude-plugin"
echo '{"name": "plugin-essai"}' >"$self/.claude-plugin/plugin.json"
skill "$self" range "Range les notes. Use when Soon says « range mes notes ». Not for deleting."
jq -n --arg a "$inst" --arg b "$self" \
  '{version: 2, plugins: {"plugin-voisin@soon": [{scope: "user", installPath: $a}], "plugin-essai@soon": [{scope: "user", installPath: $b}]}}' \
  >"$account/plugins/installed_plugins.json"
echo '{"hooks": {"UserPromptSubmit": [{"hooks": [{"type": "command", "command": "bash ~/bin/note.sh"}]}]}}' >"$account/settings.json"
ENVS=(PATH="$work/stub:$PATH" CLAUDE_CONFIG_DIR="$account")

echo "# inventory : sans question, rien écrit"
plugins="$work/plugins"
mkdir -p "$plugins/plugin-a/.claude-plugin" "$plugins/plugin-b/.claude-plugin" "$plugins/notes"
echo '{"name": "plugin-a"}' >"$plugins/plugin-a/.claude-plugin/plugin.json"
echo '{"name": "plugin-b"}' >"$plugins/plugin-b/.claude-plugin/plugin.json"
before=$(tree_sum "$work")
run_pp inventory "$plugins"
expect_pp "inventory : exit 0" 0
expect_output "les plugins du dossier, et eux seuls" "^plugins de $plugins : plugin-a, plugin-b\$"
expect_output "les noms pris dans soon, lus sur GitHub" '^noms pris dans soon \(GitHub\) : plugin-alpha, plugin-beta$'
expect_output "un hook installé, par événement et filtre" '^- PreToolUse \[Bash\] : plugin-voisin@soon \(garde\.sh\)$'
expect_output "un hook Stop installé" '^- Stop : plugin-voisin@soon \(rappel\.sh\)$'
expect_output "un hook des réglages du compte" '^- UserPromptSubmit : réglages du compte \(bash ~/bin/note\.sh\)$'
expect_output "un skill installé, sa description" "^- plugin-voisin:deploie — Déploie l'application"
[[ $(tree_sum "$work") == "$before" ]] && pass "inventory n'écrit rien" || fail "inventory n'écrit rien"
ENVS=(PATH="$work/fail:$PATH" CLAUDE_CONFIG_DIR="$account")
run_pp inventory "$plugins"
expect_pp "GitHub illisible : l'inventaire continue, exit 0" 0
expect_output "GitHub illisible : dit, le nom revérifié à la création" '^noms pris dans soon \(GitHub\) : illisible'
expect_output "GitHub illisible : le reste est dit" '^- PreToolUse \[Bash\]'
ENVS=(PATH="$work/stub:$PATH" CLAUDE_CONFIG_DIR="$work/compte-vide")
run_pp inventory "$plugins"
expect_pp "compte sans plugin installé : exit 0" 0
expect_output "compte sans plugin installé : aucun hook" '^hooks installés, par événement : aucun$'
ENVS=(PATH="$work/stub:$PATH" CLAUDE_CONFIG_DIR="$account")

echo "# check-triggers : rouge tant que le skill manque"
p="$work/plugin-essai"
mkdir -p "$p/.claude-plugin"
echo '{"name": "plugin-essai"}' >"$p/.claude-plugin/plugin.json"
run_pp check-triggers "$p" range
expect_pp "skill absent : rouge, exit 1" 1
expect_output "skill absent : dit" 'skill absent'

echo "# check-triggers : vert, sans coût"
skill "$p" range "Range les notes de Soon. Use when Soon says « range mes notes » or « trie le carnet ». Not for deleting notes (efface)."
skill "$p" efface "Efface une note. Use when Soon says « efface la note ». Not for sorting (range)."
case_of "$p" range range-direct positive "range mes notes du jour"
case_of "$p" range range-carnet positive "Trie le carnet, s'il te plaît"
case_of "$p" range range-voisin negative "efface la note de lundi"
before=$(tree_sum "$p")
run_pp check-triggers "$p" range
expect_pp "phrases reprises, frontière écrite, nulle part ailleurs : exit 0" 0
expect_output "vert" '^vert'
expect_output "les phrases comptées" '^phrases : 2 '
expect_output "ce qu'il prouve, et ce qu'il ne prouve pas" 'ne prouve pas le déclenchement'
refuse_output "la copie installée du même plugin n'est pas une voisine" 'plugin-essai:range'
[[ $(tree_sum "$p") == "$before" ]] && pass "check-triggers n'écrit rien" || fail "check-triggers n'écrit rien"

echo "# check-triggers : chaque défaut relevé"
skill "$p" range "Range les notes de Soon. Use when Soon wants order."
run_pp check-triggers "$p" range
expect_pp "aucune phrase citée : rouge" 1
expect_output "aucune phrase citée : dit" 'aucune phrase de Soon'
expect_output "sans frontière : dit" 'frontière absente'
skill "$p" range "Range les notes. Use when Soon says « range mes notes » or « classe tout ». Not for deleting notes."
run_pp check-triggers "$p" range
expect_output "phrase sans cas positif : relevée" '« classe tout » : aucun cas positif'
case_of "$p" range range-classe positive "classe tout"
case_of "$p" range range-classe-non negative "classe tout, puis efface"
run_pp check-triggers "$p" range
expect_output "phrase reprise par un cas négatif : relevée" '« classe tout » : reprise par le cas négatif range-classe-non'
rm -r "$p/evals/range/range-classe-non"
skill "$p" efface "Efface une note. Use when Soon says « efface la note » or « classe tout ». Not for sorting."
run_pp check-triggers "$p" range
expect_output "phrase citée par un autre skill du plugin : relevée" '« classe tout » : citée aussi par plugin-essai:efface'
skill "$p" efface "Efface une note. Use when Soon says « efface la note ». Not for sorting."
skill "$p" range "Range les notes. Use when Soon says « range mes notes » or « déploie l'appli ». Not for deleting notes."
case_of "$p" range range-deploie positive "déploie l'appli"
run_pp check-triggers "$p" range
expect_output "phrase citée par un skill installé : relevée" "« déploie l'appli » : citée aussi par le skill installé plugin-voisin:deploie"
expect_pp "phrase citée ailleurs : rouge" 1

echo "# check-triggers : un skill lancé sur demande seulement"
mkdir -p "$p/skills/publie"
printf -- '---\nname: publie\ndescription: "Publie. « /plugin-essai:publie »."\ndisable-model-invocation: true\n---\n\nCorps.\n' >"$p/skills/publie/SKILL.md"
run_pp check-triggers "$p" publie
expect_pp "disable-model-invocation : sans objet, exit 0" 0
expect_output "disable-model-invocation : dit, aucun mot ne le déclenche" 'sans objet.*disable-model-invocation'

finish
