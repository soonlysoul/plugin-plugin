#!/usr/bin/env bash
# pp.sh cost: the cost of each component, permanent and on invoke, as claude plugin details reports
# it (a stub here, printing its real form), with an alert beyond 150 and 5 000 tokens and beyond
# 500 characters of description; a skill set to disable-model-invocation is said out of context.
# pp.sh economy: precise cuts proposed — a description down to its phrases and frontier, a long
# section moved to reference/, a paragraph repeated across skills shared, a skill nobody's words
# trigger turned into a reference file — none applied, each with the proof it needs.
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
SUITE=test_cost
PP="$PLUGIN_ROOT/scripts/pp.sh"

work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT

run_pp() {
  PP_OUTPUT=$(env "${ENVS[@]}" "$BASH" "$PP" "$@" 2>&1)
  PP_STATUS=$?
}
expect_pp() {
  if [[ $PP_STATUS == "$2" ]]; then pass "$1"; else fail "$1" "attendu exit $2, obtenu $PP_STATUS ; sortie : ${PP_OUTPUT:0:500}"; fi
}
expect_output() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then pass "$1"; else fail "$1" "motif absent : $2 ; sortie : $(tr '\n' '|' <<<"$PP_OUTPUT" | head -c 900)"; fi
}
refuse_output() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then fail "$1" "motif présent : $2"; else pass "$1"; fi
}
tree_sum() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1); }

# A claude stub: plugin details in its real form, from the rows in $STUB_ROWS.
mkdir -p "$work/stub"
cat >"$work/stub/claude" <<'EOF'
#!/usr/bin/env bash
[[ " $* " == *" plugin details "* ]] || { echo "claude stub: $*" >&2; exit 3; }
printf 'plugin-essai 0.1.0\n\nProjected token cost\n  Always-on:   ~%s tok   added to every session\n\n' "$STUB_TOTAL"
printf 'Per-component (rounded)\n  component  always-on  on-invoke\n'
printf '%s\n' "$STUB_ROWS" | sed 's/^/  /'
printf '\n  On-invoke cost is paid each time a skill or agent fires.\n'
EOF
chmod +x "$work/stub/claude"

p="$work/plugin-essai"
mkdir -p "$p/.claude-plugin" "$p/skills/range" "$p/skills/publie" "$p/skills/aide" "$p/agents"
echo '{"name": "plugin-essai"}' >"$p/.claude-plugin/plugin.json"
long=$(printf 'Range les notes de Soon, une à une, en lisant chaque fichier puis en le classant par date et par sujet, puis en écrivant un index. %.0s' 1 2 3 4 5)
shared="Questions : une à la fois, par AskUserQuestion, l'option recommandée en tête, marquée (Recommandé), sa raison dans sa description ; une question ouverte reste en texte."
section=$(for i in $(seq 1 60); do printf 'Ligne %d du détail de la procédure.\n' "$i"; done)
printf -- '---\nname: range\ndescription: "%s Use when Soon says « range mes notes ». Not for deleting."\n---\n\n# Range\n\n%s\n\n## Étapes\n\nUne étape.\n\n## Détail des formats\n\n%s\n' \
  "$long" "$shared" "$section" >"$p/skills/range/SKILL.md"
printf -- '---\nname: publie\ndescription: "Publie. Use when Soon says « publie-le ». Not for checking."\ndisable-model-invocation: true\n---\n\n# Publie\n\n%s\n' \
  "$shared" >"$p/skills/publie/SKILL.md"
printf -- '---\nname: aide\ndescription: "Les formats de date, lus par range."\n---\n\n# Aide\n\nLes formats.\n' >"$p/skills/aide/SKILL.md"
printf -- '---\nname: relecteur\ndescription: "Relit."\ntools: Read\nmodel: sonnet\n---\n\nRelis.\n' >"$p/agents/relecteur.md"
ENVS=(PATH="$work/stub:$PATH" STUB_TOTAL=480 "STUB_ROWS=range          ~210      ~5.2k
publie         ~120       ~900
aide            ~40       ~300
relecteur      ~110      ~1.1k")

echo "# cost : par composant, avec ses alertes"
before=$(tree_sum "$p")
run_pp cost "$p"
expect_pp "cost : exit 0, des alertes ne bloquent pas" 0
expect_output "le total de plugin details" '^coût : plugin-essai — permanent ~480 tokens selon plugin details'
expect_output "le total réellement en contexte, disable-model-invocation déduit" '~360 en contexte'
expect_output "skill au-delà de 150 permanents : alerte" '^- skill range : permanent ~210 — alerte : au-delà de 150'
expect_output "skill au-delà de 5 000 à l'appel : alerte" '^- skill range : .*à l.appel ~5200 — alerte : au-delà de 5000'
expect_output "description au-delà de 500 caractères : alerte" '^- skill range : .*description [0-9]+ caractères — alerte : au-delà de 500'
expect_output "skill hors contexte : dit" '^- skill publie : permanent ~120, hors contexte \(disable-model-invocation\)'
refuse_output "skill hors contexte : pas d'alerte permanente" 'skill publie : permanent ~120 — alerte'
expect_output "agent compté" '^- agent relecteur : permanent ~110'
expect_output "le budget rappelé" 'budget : 150 tokens permanents, 5000 à l.appel'
expect_output "les alertes comptées" '^alertes : 3$'
[[ $(tree_sum "$p") == "$before" ]] && pass "cost n'écrit rien" || fail "cost n'écrit rien"
ENVS=(PATH="$work/nothing")
mkdir -p "$work/nothing"
for tool in jq bash sed awk grep cat head tr sort paste cut dirname basename wc mktemp find env; do
  command -v "$tool" >/dev/null && ln -sf "$(command -v "$tool")" "$work/nothing/$tool"
done
run_pp cost "$p"
expect_pp "claude absent : bloqué, exit 2" 2
ENVS=(PATH="$work/stub:$PATH" STUB_TOTAL=480 "STUB_ROWS=range          ~210      ~5.2k
publie         ~120       ~900
aide            ~40       ~300
relecteur      ~110      ~1.1k")

echo "# economy : des coupes proposées, aucune appliquée"
run_pp economy "$p"
expect_pp "economy : exit 0" 0
expect_output "description longue : réduite à ses phrases et sa frontière" '^- description de range : [0-9]+ caractères.*phrases.*frontière'
expect_output "description : seule une évaluation réelle la prouve, l'original reste sinon" 'description de range : .*évaluation réelle.*original'
expect_output "section longue : vers reference/" "^- corps de range : section « Détail des formats » \\([0-9]+ lignes\\) vers skills/range/reference/"
expect_output "paragraphe répété : partagé" '^- paragraphe répété dans publie, range : « Questions : une à la fois'
expect_output "skill sans phrase de Soon : un fichier de référence" '^- skill aide : aucune phrase de Soon.*fichier de référence'
expect_output "la condition de chaque coupe" 'la suite et check-triggers restent verts'
expect_output "aucune appliquée" '^économie : [0-9]+ coupes proposées, aucune appliquée$'
[[ $(tree_sum "$p") == "$before" ]] && pass "economy n'écrit rien" || fail "economy n'écrit rien"
q="$work/plugin-sobre"
mkdir -p "$q/.claude-plugin" "$q/skills/court"
echo '{"name": "plugin-sobre"}' >"$q/.claude-plugin/plugin.json"
printf -- '---\nname: court\ndescription: "Court. Use when Soon says « fais court ». Not for long."\n---\n\nCorps.\n' >"$q/skills/court/SKILL.md"
ENVS=(PATH="$work/stub:$PATH" STUB_TOTAL=40 "STUB_ROWS=court           ~40       ~100")
run_pp economy "$q"
expect_output "plugin sobre : rien à couper" '^économie : 0 coupe proposée, aucune appliquée$'

finish
