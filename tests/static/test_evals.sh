#!/usr/bin/env bash
# Eval suites, checked without running them (check-evals), announced before any launch
# (eval-plan), launched only on a literal « oui » (eval-run), and judged (eval-verdict): a
# positive case the baseline passes is refused; a case that needs Bash without bwrap is blocked.
# The command grants each gated tool the cases declare and no other, and passes --scaffold only
# when a case has a scaffold_script, named in the announcement; a pass the CLI warns about —
# a case run unstaged, a tool not granted, cases sharing a name — or whose scaffold failed is
# blocked, never counted, and stopped at the first warning. The cases are counted as the CLI
# counts them, under the whole plugin folder: a copy of a case outside evals/<skill>/ is refused
# before anything runs. A gated tool reaches only the cases that declare it: one pass per case
# when their grants differ.
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
SUITE=test_evals
PP="$PLUGIN_ROOT/scripts/pp.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# A claude stub: auth status names the account; plugin eval writes STUB_RESULT (a JSON file)
# as aggregate-result.json in --output-dir. Every call is logged to STUB_LOG.
mkdir "$work/stub" "$work/sandbox"
cat >"$work/stub/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_LOG:-/dev/null}"
case " $* " in
  " auth status "*) echo '{"loggedIn": true, "authMethod": "claude.ai", "email": "compte@example.invalid", "subscriptionType": "pro"}' ;;
  *" plugin eval "*)
    if [[ ${STUB_UNTRUSTED:-0} == 1 ]]; then
      echo "Error: $4 is not a trusted plugin directory, and this run cannot stop to ask you about it (no interactive terminal, or --json / CI)." >&2
      exit 1
    fi
    [[ -z ${STUB_PIDS:-} ]] || printf '%s\n' "$$" >>"$STUB_PIDS"
    [[ -z ${STUB_NOTICE:-} ]] || printf '%s\n' "$STUB_NOTICE" >&2
    # A pass that goes on after its warning, through a child, as the CLI runs its sessions: what
    # follows must never be reached, and the child must die with it.
    if [[ -n ${STUB_SLOW:-} ]]; then
      sleep "$STUB_SLOW" &
      [[ -z ${STUB_PIDS:-} ]] || printf '%s\n' "$!" >>"$STUB_PIDS"
      wait
      echo "suite du passage après l'avertissement"
    fi
    out="" case=""
    while [[ $# -gt 0 ]]; do
      [[ $1 == --output-dir ]] && out=$2
      [[ $1 == --case ]] && case=$2
      shift
    done
    # A pass limited to one case reports that case alone, as the CLI does.
    mkdir -p "$out" && jq --arg c "$case" 'if ($c | test("\\*")) then . else .cases |= map(select(.name == $c)) end' \
      "${STUB_RESULT:?}" >"$out/aggregate-result.json" ;;
  *) echo "claude stub: unexpected arguments: $*" >&2; exit 3 ;;
esac
EOF
chmod +x "$work/stub/claude"
for tool in bwrap socat; do printf '#!/usr/bin/env bash\n' >"$work/sandbox/$tool"; chmod +x "$work/sandbox/$tool"; done
NOSANDBOX=$(path_without bwrap socat)
STUBPATH="$work/stub:$NOSANDBOX"

MATCH='\"skill\"\\s*:\\s*\"(?:[\\w-]+:)?demo\"'
POSITIVE='{"schema_version": "1.0", "name": "demo-positive", "runs": 3,
  "execution": {"prompt": "Fais la chose.", "allowed_tools": ["Skill", "Read"]},
  "graders": [{"name": "skill-fired", "type": "tool_used", "tool": "Skill", "input_match": "'$MATCH'"},
              {"name": "result", "type": "regex", "target": "last_message", "pattern": "fait"}]}'
NEGATIVE='{"schema_version": "1.0", "name": "demo-negative", "runs": 3,
  "execution": {"prompt": "Autre chose.", "allowed_tools": ["Skill", "Read"]},
  "graders": [{"name": "skill-not-fired", "type": "tool_used", "tool": "Skill", "input_match": "'$MATCH'", "min": 0, "max": 0, "arm": "both"},
              {"name": "result", "type": "regex", "pattern": "fait", "match": "not_contains"}]}'

# suite <plugin> <case json>...: evals/demo/<name>/case.yaml for each case.
suite() {
  local plugin="$work/$1" json name
  shift
  mkdir -p "$plugin/evals/demo"
  for json in "$@"; do
    name=$(jq -r '.name // "sans-nom"' <<<"$json" 2>/dev/null || echo brut)
    mkdir -p "$plugin/evals/demo/$name"
    printf '%s\n' "$json" >"$plugin/evals/demo/$name/case.yaml"
  done
  printf '%s' "$plugin"
}
run_pp() {
  local -a args=()
  while [[ $# -gt 0 && $1 != -- ]]; do args+=("$1"); shift; done
  [[ ${1:-} == -- ]] && shift
  PP_OUTPUT=$(env "$@" "$BASH" "$PP" "${args[@]}" 2>&1)
  PP_STATUS=$?
}
expect_pp() {
  if [[ $PP_STATUS == "$2" ]]; then pass "$1"; else fail "$1" "attendu exit $2, obtenu $PP_STATUS ; sortie : $(tr '\n' '|' <<<"$PP_OUTPUT" | head -c 400)"; fi
}
expect_output() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then pass "$1"; else fail "$1" "motif absent : $2 ; sortie : $(tr '\n' '|' <<<"$PP_OUTPUT" | head -c 400)"; fi
}
refuse_output() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then fail "$1" "motif présent : $2"; else pass "$1"; fi
}
with() { jq -c "$2" <<<"$1"; }

echo "# check-evals : une suite valide"
good=$(suite good "$POSITIVE" "$NEGATIVE")
run_pp check-evals "$good" demo
expect_pp "suite au modèle : exit 0" 0
expect_output "le bilan compte cas positifs et négatifs" '^conforme : 2 cas \(1 positif, 1 négatif\), 3 exécutions par cas au moins$'

echo "# check-evals : chaque règle manquante est nommée"
# refused <label> <pattern> <case json>...
refused() {
  local label=$1 pattern=$2 plugin
  shift 2
  plugin=$(suite "case-$RANDOM$RANDOM" "$@")
  run_pp check-evals "$plugin" demo
  if [[ $PP_STATUS == 1 ]] && grep -qE -- "$pattern" <<<"$PP_OUTPUT"; then pass "$label : refusé, règle nommée"
  else fail "$label : refusé, règle nommée" "exit $PP_STATUS ; $(tr '\n' '|' <<<"$PP_OUTPUT" | head -c 300)"; fi
}
refused "schema_version absent" 'schema_version' "$(with "$POSITIVE" 'del(.schema_version)')" "$NEGATIVE"
refused "schema_version 1.1" 'schema_version "1\.0"' "$(with "$POSITIVE" '.schema_version = "1.1"')" "$NEGATIVE"
refused "aucun cas négatif" 'aucun cas négatif' "$POSITIVE"
refused "aucun cas positif" 'aucun cas positif' "$NEGATIVE"
refused "aucun correcteur de résultat" 'correcteur de résultat' "$(with "$POSITIVE" '.graders |= map(select(.type == "tool_used"))')" "$NEGATIVE"
refused "regex sur la trace seulement" 'correcteur de résultat' "$(with "$POSITIVE" '.graders[1].target = "trace"')" "$NEGATIVE"
refused "deux exécutions" 'trois exécutions' "$(with "$POSITIVE" '.runs = 2')" "$NEGATIVE"
refused "exécutions non déclarées" 'trois exécutions' "$(with "$POSITIVE" 'del(.runs)')" "$NEGATIVE"
refused "nom sans le préfixe du skill" 'préfixe demo-' "$(with "$POSITIVE" '.name = "positive"')" "$NEGATIVE"
refused "négatif sans arm: both" 'arm: both' "$POSITIVE" "$(with "$NEGATIVE" 'del(.graders[0].arm)')"
refused "prompt absent" 'prompt' "$(with "$POSITIVE" 'del(.execution.prompt)')" "$NEGATIVE"
plugin=$(suite yaml "$NEGATIVE")
mkdir -p "$plugin/evals/demo/demo-positive"
printf 'schema_version: "1.0"\nname: demo-positive\n' >"$plugin/evals/demo/demo-positive/case.yaml"
run_pp check-evals "$plugin" demo
[[ $PP_STATUS == 1 && $PP_OUTPUT == *JSON* ]] && pass "case.yaml hors JSON : refusé, règle nommée" \
  || fail "case.yaml hors JSON : refusé, règle nommée" "exit $PP_STATUS ; ${PP_OUTPUT:0:300}"
run_pp check-evals "$work/nothing" demo
expect_pp "suite absente : refusé" 1

echo "# check-evals : les suites de plugin-plugin"
# Every skill of plugin-plugin has its suite, conforming.
for skill in $(cd "$PLUGIN_ROOT/skills" && ls -d -- */ | tr -d /); do
  run_pp check-evals "$PLUGIN_ROOT" "$skill"
  expect_pp "evals/$skill conforme" 0
done

echo "# eval-plan : l'annonce avant tout lancement"
log="$work/claude.log"
run_pp eval-plan "$good" demo -- PATH="$STUBPATH" STUB_LOG="$log"
expect_pp "eval-plan : exit 0" 0
expect_output "nombre de sessions" '^sessions : 12 \(2 cas × 3 exécutions × 2 bras\)$'
expect_output "fourchette de coût" '^coût estimé : 1,56 à 2,76 USD \(0,13 à 0,23 USD par session, mesuré le 2026-10-19\)$'
expect_output "plafond par défaut" '^plafond : 3 USD$'
expect_output "compte qui paie" '^compte qui paie : compte@example\.invalid \(pro\), annoncé par claude auth status'
expect_output "commande exacte, rapport local, plafonnée" "^commande : claude plugin eval .+ --case 'demo-\\*' --no-publish --max-cost-usd 3 --output-dir .+$"
refuse_output "jamais --trust-plugin" 'trust-plugin'
refuse_output "aucun outil accordé sans besoin" 'allow-tools'
refuse_output "aucun scaffold_script : pas de --scaffold" '--scaffold'
refuse_output "aucun scaffold_script : rien n'en est annoncé" '^scaffold :'
expect_output "accord : le passage seul" '^accord : seul un « oui » lance ce passage\.$'
grep -qF 'plugin eval' "$log" 2>/dev/null && fail "eval-plan ne lance rien" "$(cat "$log")" || pass "eval-plan ne lance rien"
run_pp eval-plan "$good" demo --max-cost 5 -- PATH="$STUBPATH"
expect_output "plafond modifiable" '^plafond : 5 USD$'
expect_output "plafond modifiable : dans la commande" '--max-cost-usd 5 '
run_pp eval-plan "$good" demo --max-cost 1 -- PATH="$STUBPATH"
expect_output "estimation au-delà du plafond : avertie" 'au-delà du plafond'
for cap in 0 abc -2; do
  run_pp eval-plan "$good" demo --max-cost "$cap" -- PATH="$STUBPATH"
  expect_pp "plafond « $cap » : refusé" 1
done
run_pp eval-plan "$(suite bad-plan "$POSITIVE")" demo -- PATH="$STUBPATH"
expect_pp "suite non conforme : rien n'est annoncé" 1

run_pp eval-plan "$good" demo --one-arm -- PATH="$STUBPATH"
expect_output "un seul bras : sessions divisées par deux" '^sessions : 6 \(2 cas × 3 exécutions × 1 bras\)$'
expect_output "un seul bras : --ablation none dans la commande" ' --ablation none '

echo "# eval-plan : les cas comptés comme le CLI les compte"
# claude plugin eval takes every case.yaml under the plugin folder, git-ignored folders included,
# and runs each copy (fact eval-cases-discovered-under-plugin).
copied=$(suite copied "$POSITIVE" "$NEGATIVE")
mkdir -p "$copied/build/mutants/p1/evals/demo/demo-positive"
cp "$copied/evals/demo/demo-positive/case.yaml" "$copied/build/mutants/p1/evals/demo/demo-positive/"
: >"$log"
run_pp eval-plan "$copied" demo -- PATH="$STUBPATH" STUB_LOG="$log"
expect_pp "une copie d'un cas sous build/ : refusé" 1
expect_output "la copie nommée, avec son nom de cas" '^refusé : .*build/mutants/p1/evals/demo/demo-positive/case\.yaml.*demo-positive'
refuse_output "copie : rien n'est annoncé" '^(sessions|commande) :'
run_pp eval-run "$copied" demo --quote "oui" -- PATH="$STUBPATH" STUB_LOG="$log" STUB_RESULT="$work/green.json"
expect_pp "eval-run sur ce dossier : refusé" 1
grep -qF 'plugin eval' "$log" 2>/dev/null && fail "eval-run sur ce dossier : rien n'est lancé" "$(cat "$log")" \
  || pass "eval-run sur ce dossier : rien n'est lancé"
stray=$(suite stray "$POSITIVE" "$NEGATIVE")
mkdir -p "$stray/evals/autre/demo-errant"
with "$NEGATIVE" '.name = "demo-errant"' >"$stray/evals/autre/demo-errant/case.yaml"
run_pp eval-plan "$stray" demo -- PATH="$STUBPATH"
expect_pp "un cas d'une autre suite, nommé demo-… : refusé" 1
expect_output "le cas errant nommé" 'evals/autre/demo-errant/case\.yaml'
twins=$(suite twins "$POSITIVE" "$NEGATIVE")
mkdir -p "$twins/evals/demo/demo-jumeau"
cp "$twins/evals/demo/demo-positive/case.yaml" "$twins/evals/demo/demo-jumeau/"
run_pp eval-plan "$twins" demo -- PATH="$STUBPATH"
expect_pp "deux cas du même nom dans la suite : refusé" 1
expect_output "le nom partagé dit" 'demo-positive'
elsewhere=$(suite elsewhere "$POSITIVE" "$NEGATIVE")
mkdir -p "$elsewhere/build/temoin/evals/x/x-one"
with "$POSITIVE" '.name = "x-one"' >"$elsewhere/build/temoin/evals/x/x-one/case.yaml"
run_pp eval-plan "$elsewhere" demo -- PATH="$STUBPATH"
expect_pp "un cas d'un autre nom sous build/ : sans effet, exit 0" 0
expect_output "un cas d'un autre nom : les sessions de la suite seule" '^sessions : 12 '

echo "# eval-plan : Bash sans bwrap"
bash_case=$(with "$POSITIVE" '.name = "demo-shell" | .execution.allowed_tools += ["Bash"]')
shell=$(suite shell "$bash_case" "$NEGATIVE")
run_pp eval-plan "$shell" demo -- PATH="$STUBPATH"
expect_pp "Bash sans bwrap ni socat : exit 2" 2
expect_output "Bash sans bwrap : bloqué, cas nommé" '^bloqué : bwrap absent \(demo-shell exige Bash\)'
run_pp eval-plan "$shell" demo -- PATH="$work/stub:$work/sandbox:$NOSANDBOX"
expect_pp "Bash avec bwrap et socat : exit 0" 0
expect_output "Bash accordé à son cas, et lui seul" "^commande : .* --case demo-shell .* --allow-tools Bash "
expect_output "le cas sans Bash a son passage, sans droit" "^commande : .* --case demo-negative --no-publish --max-cost-usd 3 --output-dir "
refuse_output "aucun passage ne porte Bash et le cas sans Bash" "--case demo-negative .*--allow-tools"
expect_output "deux passages annoncés, un par cas" "^passages : 2, un par cas"

narrow_case=$(with "$POSITIVE" '.name = "demo-narrow" | .execution.allowed_tools += ["Bash(bash:*)"]')
narrow=$(suite narrow "$narrow_case" "$NEGATIVE")
run_pp eval-plan "$narrow" demo -- PATH="$work/stub:$work/sandbox:$NOSANDBOX"
expect_pp "Bash restreint par un motif : exit 0" 0
expect_output "le motif du cas est accordé tel quel" '--allow-tools [^ ]*bash:[^ ]* '
refuse_output "un cas restreint n'accorde jamais Bash entier" '--allow-tools Bash '
# Bash entire first, then more narrow grants than a pipe holds: Bash is granted, and it alone.
many_case=$(with "$POSITIVE" '.name = "demo-many" | .execution.allowed_tools += ["Bash"] + [range(10000) | "Bash(c\(.):*)"]')
many=$(suite many "$many_case" "$NEGATIVE")
run_pp eval-plan "$many" demo -- PATH="$work/stub:$work/sandbox:$NOSANDBOX"
expect_pp "Bash entier parmi 10 000 motifs : exit 0" 0
expect_output "Bash entier parmi 10 000 motifs : Bash seul accordé" '--allow-tools Bash --output-dir '
# PowerShell is the other shell claude plugin eval confines (fact eval-sandbox-shell-only).
ps_case=$(with "$POSITIVE" '.name = "demo-ps" | .execution.allowed_tools += ["PowerShell"]')
run_pp eval-plan "$(suite ps "$ps_case" "$NEGATIVE")" demo -- PATH="$STUBPATH"
expect_pp "PowerShell sans bwrap ni socat : exit 2" 2
expect_output "PowerShell sans bwrap : bloqué, cas nommé" '^bloqué : bwrap absent \(demo-ps exige PowerShell\)'

echo "# eval-plan : chaque outil gardé que les cas déclarent, et aucun autre"
# expect_grants <label> <expected>: the arguments of --allow-tools in the announced command,
# as it prints them (printf %q), exactly.
expect_grants() {
  local shown
  shown=$(sed -n 's/^commande : .* --allow-tools \(.*\) --output-dir .*/\1/p' <<<"$PP_OUTPUT" | paste -sd'|' -)
  if [[ $shown == "$2" ]]; then pass "$1"; else fail "$1" "accordé : « $shown », attendu : « $2 »"; fi
}
# Gated: every tool but those claude plugin eval always gives a case (fact eval-gated-tools).
writer=$(with "$POSITIVE" '.name = "demo-writer" | .execution.allowed_tools += ["Glob", "Grep", "Write", "Edit", "AskUserQuestion", "TodoWrite"]')
notebook=$(with "$NEGATIVE" '.name = "demo-notebook" | .execution.allowed_tools += ["NotebookRead", "NotebookEdit", "WebFetch(domain:example.org)", "mcp__srv__lookup", "Agent", "Write"]')
gated=$(suite gated "$writer" "$notebook")
run_pp eval-plan "$gated" demo -- PATH="$STUBPATH"
expect_pp "Write et Edit sans Bash : exit 0, sans bwrap ni socat" 0
expect_grants "chaque outil gardé à son seul cas, une fois ; aucun outil toujours permis" \
  'NotebookEdit WebFetch\(domain:example.org\) Write mcp__srv__lookup|Edit Write'
wide=$(with "$POSITIVE" '.name = "demo-wide" | .execution.allowed_tools += ["Write(docs/**)", "Edit(docs/**)"]')
wider=$(with "$NEGATIVE" '.name = "demo-wider" | .execution.allowed_tools += ["Write"]')
run_pp eval-plan "$(suite wide "$wide" "$wider")" demo -- PATH="$STUBPATH"
expect_grants "chaque cas garde ses motifs ; un autre cas qui veut Write entier ne les élargit pas" 'Edit\(docs/\*\*\) Write\(docs/\*\*\)|Write'
whole=$(with "$POSITIVE" '.name = "demo-whole" | .execution.allowed_tools += ["Write(docs/**)", "Write"]')
run_pp eval-plan "$(suite whole "$whole" "$NEGATIVE")" demo -- PATH="$STUBPATH"
expect_grants "un cas veut Write entier et un motif : Write seul" 'Write'
same=$(with "$NEGATIVE" '.execution.allowed_tools += ["Write"]')
run_pp eval-plan "$(suite same "$(with "$POSITIVE" '.execution.allowed_tools += ["Write"]')" "$same")" demo -- PATH="$STUBPATH"
expect_output "mêmes outils gardés partout : un seul passage, toute la suite" "^commande : .* --case 'demo-\\*' .* --allow-tools Write --output-dir "
refuse_output "mêmes outils gardés : aucune ligne de passages" '^passages :'

echo "# eval-plan : scaffold_script"
staged=$(with "$POSITIVE" '.name = "demo-staged" | .context = {scaffold_script: "setup.sh"}')
prepared=$(with "$NEGATIVE" '.name = "demo-prepared" | .context = {scaffold_script: "prepare.sh"}')
run_pp eval-plan "$(suite staged "$staged" "$NEGATIVE")" demo -- PATH="$STUBPATH"
expect_pp "un cas a un scaffold_script : exit 0" 0
expect_output "un scaffold_script : --scaffold dans la commande" '^commande : .* --scaffold --output-dir '
expect_output "l'annonce nomme le cas et son script, lancé sous le compte de Soon" \
  '^scaffold : --scaffold ; le scaffold_script de 1 cas tourne sous le compte de Soon : demo-staged \(evals/demo/demo-staged/setup\.sh\)$'
expect_output "accord : le « oui » couvre aussi le scaffold_script" '^accord : seul un « oui » lance ce passage, scaffold_script compris\.$'
run_pp eval-plan "$(suite staged-two "$staged" "$prepared")" demo -- PATH="$STUBPATH"
expect_output "deux scaffold_script : chaque cas nommé avec le sien" \
  '^scaffold : --scaffold ; les scaffold_script de 2 cas tournent sous le compte de Soon : demo-prepared \(evals/demo/demo-prepared/prepare\.sh\), demo-staged \(evals/demo/demo-staged/setup\.sh\)$'
# A staged case that writes and runs a script of the plugin.
staged_writer=$(with "$staged" '.execution.allowed_tools += ["Write", "Edit", "Bash"]')
writers=$(suite writers "$staged_writer" "$NEGATIVE")
run_pp eval-plan "$writers" demo -- PATH="$work/stub:$work/sandbox:$NOSANDBOX"
expect_output "scaffold, Bash, Write et Edit : la commande les porte tous" '^commande : .* --scaffold --allow-tools Bash Edit Write --output-dir '

echo "# eval-run : rien ne part sans « oui »"
cat >"$work/green.json" <<'EOF'
{"schemaVersion": 1, "partial": false, "costUsd": 2.1, "claudeVersion": "2.1.296",
 "cases": [{"name": "demo-positive", "aggregates": {"score": 1.0, "delta": 0.67}, "arms": {"with": [{"error": null}], "without": [{"error": null}]}},
           {"name": "demo-negative", "aggregates": {"score": 1.0, "delta": 0.0}, "arms": {"with": [{"error": null}], "without": [{"error": null}]}}]}
EOF
for answer in "ok" "oui mais vite" "" "d'accord"; do
  : >"$log"
  run_pp eval-run "$good" demo --quote "$answer" -- PATH="$STUBPATH" STUB_LOG="$log" STUB_RESULT="$work/green.json"
  [[ $PP_STATUS == 1 && $PP_OUTPUT == *refusé* ]] && pass "« $answer » : refusé" || fail "« $answer » : refusé" "exit $PP_STATUS ; ${PP_OUTPUT:0:200}"
  grep -qF 'plugin eval' "$log" && fail "« $answer » : rien n'est lancé" || pass "« $answer » : rien n'est lancé"
done
: >"$log"
run_pp eval-run "$good" demo --quote "Oui" -- PATH="$STUBPATH" STUB_LOG="$log" STUB_RESULT="$work/green.json"
expect_pp "« Oui » : lancé, verdict vert, exit 0" 0
line=$(grep -F 'plugin eval' "$log")
[[ $line == *"--no-publish"* && $line == *"--max-cost-usd 3"* && $line != *"trust-plugin"* && $line == *"--case demo-*"* ]] \
  && pass "la commande lancée est celle annoncée" || fail "la commande lancée est celle annoncée" "$line"
expect_output "le verdict suit le lancement" '^verdict : vert'

run_pp eval-run "$good" demo --quote "oui" -- PATH="$STUBPATH" STUB_UNTRUSTED=1 STUB_RESULT="$work/green.json"
expect_pp "dossier non approuvé : exit 2" 2
expect_output "dossier non approuvé : bloqué, et la commande gratuite qui l'approuve" "^bloqué : .+ n'est pas un dossier de confiance.+--case 'aucun-\\*'.+--max-cost-usd 0\\.01"

: >"$log"
run_pp eval-run "$writers" demo --quote "oui" -- PATH="$work/stub:$work/sandbox:$NOSANDBOX" STUB_LOG="$log" STUB_RESULT="$work/green.json"
expect_pp "scaffold et outils gardés : lancé, exit 0" 0
line=$(grep -F 'plugin eval' "$log")
[[ $line == *" --scaffold --allow-tools Bash Edit Write "* ]] && pass "la commande lancée porte --scaffold et les outils gardés" \
  || fail "la commande lancée porte --scaffold et les outils gardés" "$line"

echo "# eval-run : un passage dont le CLI avertit n'est jamais compté"
# The two warnings of claude plugin eval 2.1.330, word for word: a case run in an unstaged
# workspace, a case denied a tool it declares.
UNSTAGED='⚠ case "demo-positive": its scaffold_script is not run without --scaffold (author-supplied bash that runs as you - pass it only for suites you trust); the case runs against an unstaged workspace'
UNGRANTED='  demo-positive: not granted (missing --allow-tools grant, or a malformed entry): Write, Edit'
for warning in "$UNSTAGED" "$UNGRANTED"; do
  label="« ${warning:0:40}… »"
  run_pp eval-run "$good" demo --quote "oui" -- PATH="$STUBPATH" STUB_RESULT="$work/green.json" STUB_NOTICE="$warning"
  expect_pp "$label : exit 2" 2
  expect_output "$label : bloqué, le passage n'est pas compté" "^bloqué : claude plugin eval a averti"
  # The CLI's own output is echoed before: only what follows the refusal counts as cited.
  cited=${PP_OUTPUT#*bloqué : claude plugin eval a averti}
  [[ $cited != "$PP_OUTPUT" && $cited == *"${warning#  }"* ]] && pass "$label : l'avertissement cité par le refus" \
    || fail "$label : l'avertissement cité par le refus" "${PP_OUTPUT:0:400}"
  refuse_output "$label : aucun verdict" '^(verdict|ok|rouge) '
done
run_pp eval-run "$good" demo --quote "oui" -- PATH="$STUBPATH" STUB_RESULT="$work/green.json" \
  STUB_NOTICE="  demo-positive: removed from Claude's tools by the case's disallowed_tools: Agent"
expect_pp "un autre avis du CLI : le verdict suit, exit 0" 0
expect_output "un autre avis du CLI : verdict vert" '^verdict : vert'

echo "# eval-run : arrêté au premier avertissement"
TWINS='⚠ 155 cases share the name "demo-positive"'
for warning in "$TWINS" "$UNSTAGED"; do
  label="« ${warning:0:30}… », passage long"
  pids="$work/pids-$RANDOM"
  start=$SECONDS
  run_pp eval-run "$good" demo --quote "oui" -- PATH="$STUBPATH" STUB_RESULT="$work/green.json" STUB_NOTICE="$warning" STUB_SLOW=8 STUB_PIDS="$pids"
  elapsed=$((SECONDS - start))
  expect_pp "$label : exit 2" 2
  expect_output "$label : bloqué, l'avertissement cité" "^bloqué : claude plugin eval a averti"
  ((elapsed < 6)) && pass "$label : arrêté sans attendre la fin ($elapsed s)" || fail "$label : arrêté sans attendre la fin" "$elapsed s"
  refuse_output "$label : rien de ce qui suit l'avertissement" "suite du passage après"
  alive=0
  while IFS= read -r pid; do kill -0 "$pid" 2>/dev/null && alive=1; done <"$pids"
  ((alive == 0)) && pass "$label : le passage est tué, ses sessions avec lui" || fail "$label : le passage est tué, ses sessions avec lui" "processus encore en vie"
done

echo "# eval-run : un passage par cas quand leurs outils gardés diffèrent"
cat >"$work/shell-green.json" <<'EOF'
{"schemaVersion": 1, "partial": false, "costUsd": 1.2, "claudeVersion": "2.1.333",
 "cases": [{"name": "demo-shell", "aggregates": {"score": 1.0, "delta": 0.67}, "arms": {"with": [{"error": null}], "without": [{"error": null}]}},
           {"name": "demo-negative", "aggregates": {"score": 1.0, "delta": 0.0}, "arms": {"with": [{"error": null}], "without": [{"error": null}]}}]}
EOF
: >"$log"
run_pp eval-run "$shell" demo --quote "oui" -- PATH="$work/stub:$work/sandbox:$NOSANDBOX" STUB_LOG="$log" STUB_RESULT="$work/shell-green.json"
expect_pp "deux passages : exit 0" 0
[[ $(grep -c 'plugin eval' "$log") == 2 ]] && pass "deux passages lancés" || fail "deux passages lancés" "$(cat "$log")"
grep 'plugin eval' "$log" | grep -F -- '--case demo-negative' | grep -qF -- '--allow-tools' \
  && fail "le cas sans Bash ne reçoit pas Bash" "$(cat "$log")" || pass "le cas sans Bash ne reçoit pas Bash"
grep 'plugin eval' "$log" | grep -F -- '--case demo-shell' | grep -qF -- '--allow-tools Bash' \
  && pass "le cas qui déclare Bash le reçoit" || fail "le cas qui déclare Bash le reçoit" "$(cat "$log")"
expect_output "un verdict pour les deux passages" '^verdict : vert'
expect_output "chaque cas jugé" '^ok : demo-shell .*' 
expect_output "chaque cas jugé, l'autre aussi" '^ok : demo-negative '
expect_output "le coût des deux passages réunis" '^coût : 2,40 USD'
grep 'plugin eval' "$log" | sed -n 2p | grep -qE -- '--max-cost-usd 1\.8 ' \
  && pass "le second passage reçoit ce qui reste du plafond" || fail "le second passage reçoit ce qui reste du plafond" "$(cat "$log")"
: >"$log"
run_pp eval-run "$shell" demo --quote "oui" --max-cost 1 -- PATH="$work/stub:$work/sandbox:$NOSANDBOX" STUB_LOG="$log" STUB_RESULT="$work/shell-green.json"
expect_pp "plafond atteint au premier passage : exit 2" 2
[[ $(grep -c 'plugin eval' "$log") == 1 ]] && pass "plafond atteint : le second passage n'est pas lancé" || fail "plafond atteint : le second passage n'est pas lancé" "$(cat "$log")"
expect_output "plafond atteint : dit" 'plafond atteint'

echo "# eval-verdict"
# verdict <label> <exit> <pattern> <jq filter on green.json>
verdict() {
  jq "$4" "$work/green.json" >"$work/result.json"
  run_pp eval-verdict "$good" demo "$work/result.json"
  if [[ $PP_STATUS == "$2" ]] && grep -qE -- "$3" <<<"$PP_OUTPUT"; then pass "$1"
  else fail "$1" "exit $PP_STATUS ; $(tr '\n' '|' <<<"$PP_OUTPUT" | head -c 300)"; fi
}
verdict "positif Δ > 0, tout à 1 : vert" 0 '^verdict : vert' '.'
verdict "positif réussi par le témoin : refusé" 1 '^refusé : le témoin réussit demo-positive \(WITH 1\.00, W/OUT 1\.00\)' '.cases[0].aggregates.delta = 0'
verdict "positif sous le seuil : rouge" 1 '^rouge : demo-positive : WITH 0\.33' '.cases[0].aggregates = {score: 0.33, delta: 0.33}'
verdict "négatif sans écart : accepté" 0 '^verdict : vert' '.cases[1].aggregates.delta = 0'
verdict "sans bras témoin : jugé sur le score seul" 1 '^rouge : demo-positive : WITH 0\.00, Δ —' '.cases[0].aggregates = {score: 0}'
verdict "bac à sable absent : bloqué" 2 '^bloqué : demo-positive : sandbox' '.cases[0].arms.with[0].error = "sandbox unavailable: bubblewrap not found"'
verdict "scaffold_script en échec : bloqué, jamais rouge" 2 '^bloqué : demo-positive : scaffold failed \(exit 1\)' \
  '.cases[0].aggregates = {score: 0, delta: 0} | .cases[0].arms.with[0].error = "scaffold failed (exit 1): mkdir: cannot create directory"'
verdict "passage partiel : dit" 2 '^partiel : cost_ceiling' '.partial = true | .partialReason = "cost_ceiling"'

rm -rf "$NOSANDBOX"
finish
