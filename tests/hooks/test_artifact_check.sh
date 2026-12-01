#!/usr/bin/env bash
# artifact-check (PostToolUse, Edit|Write, fail-open): on an artifact of a plugin — the JSON of its
# manifests, of hooks/hooks.json, of .mcp.json and of its eval cases, the header of a skill or an
# agent — a defect of form exits 2, the reason on stderr, for Claude to fix at once. Anywhere else,
# in silence, with bash builtins only: installed for the account, it sees every write of every
# session. Its median outside an artifact is measured: above 10 ms, this test fails, and the hook
# is to be removed (choice of Soon, 2026-12-01).
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
SUITE=test_artifact_check
HOOK="$PLUGIN_ROOT/hooks/scripts/artifact-check.sh"

if [[ ! -f $HOOK ]]; then
  fail "hooks/scripts/artifact-check.sh présent" "absent : $HOOK"
  finish
  exit
fi

work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT
# write_input <tool> <file>: what Claude Code gives the hook after an Edit or a Write.
write_input() {
  jq -nc --arg t "$1" --arg f "$2" \
    '{session_id: "test", cwd: "/tmp", hook_event_name: "PostToolUse", tool_name: $t,
      tool_input: {file_path: $f, content: "x"}, tool_response: {filePath: $f, success: true}}'
}
quiet() {
  if [[ $HOOK_STATUS == 0 && -z $HOOK_STDERR && -z $HOOK_STDOUT ]]; then pass "$1"; else fail "$1" "exit $HOOK_STATUS ; ${HOOK_STDERR:0:300}"; fi
}
defect() {
  if [[ $HOOK_STATUS == 2 ]] && grep -qE -- "$2" <<<"$HOOK_STDERR"; then pass "$1"
  else fail "$1" "attendu exit 2 et « $2 », obtenu exit $HOOK_STATUS ; stderr : ${HOOK_STDERR:0:300}"; fi
}

p="$work/plugin-essai"
mkdir -p "$p/.claude-plugin" "$p/hooks" "$p/skills/demo" "$p/agents" "$p/evals/demo/demo-direct"
echo '{"name": "plugin-essai"}' >"$p/.claude-plugin/plugin.json"
no_jq=$(mktemp -d)

echo "# hors d'un artefact : en silence, en builtins seuls"
echo "notes" >"$work/notes.md"
run_hook "$HOOK" "$(write_input Write "$work/notes.md")"
quiet "un fichier quelconque"
mkdir -p "$work/projet/skills/x"
printf -- '---\nname: [cassé\n---\n' >"$work/projet/skills/x/SKILL.md"
run_hook "$HOOK" "$(write_input Write "$work/projet/skills/x/SKILL.md")"
quiet "un SKILL.md hors d'un plugin"
echo '{cassé' >"$work/projet/.mcp.json"
run_hook "$HOOK" "$(write_input Edit "$work/projet/.mcp.json")"
quiet "le .mcp.json d'un projet, pas d'un plugin"
run_hook "$HOOK" "pas du json"
quiet "entrée illisible"
run_hook "$HOOK" "$(write_input Write "$work/notes.md")" PATH="$no_jq"
quiet "sans aucune commande dans le PATH : les builtins suffisent"
echo '{"x": ' >"$p/notes.json"
run_hook "$HOOK" "$(write_input Write "$p/notes.json")"
quiet "un JSON du plugin qui n'est pas un artefact"

echo "# un artefact au défaut de forme : exit 2, la raison"
echo '{"name": "plugin-essai",}' >"$p/.claude-plugin/plugin.json"
run_hook "$HOOK" "$(write_input Edit "$p/.claude-plugin/plugin.json")"
defect "plugin.json illisible" 'artifact-check.*\.claude-plugin/plugin\.json.*JSON'
echo '{"name": "plugin-essai"}' >"$p/.claude-plugin/plugin.json"
run_hook "$HOOK" "$(write_input Edit "$p/.claude-plugin/plugin.json")"
quiet "plugin.json lisible : en silence"
echo '{"plugins": [' >"$p/.claude-plugin/marketplace.json"
run_hook "$HOOK" "$(write_input Write "$p/.claude-plugin/marketplace.json")"
defect "marketplace.json illisible" 'marketplace\.json.*JSON'
echo '{"hooks": {"PreToolUse": [}}' >"$p/hooks/hooks.json"
run_hook "$HOOK" "$(write_input Write "$p/hooks/hooks.json")"
defect "hooks.json illisible" 'hooks/hooks\.json.*JSON'
echo '{"mcpServers": {' >"$p/.mcp.json"
run_hook "$HOOK" "$(write_input Write "$p/.mcp.json")"
defect ".mcp.json du plugin illisible" '\.mcp\.json.*JSON'
printf 'schema_version: 1.0\nname: demo-direct\n' >"$p/evals/demo/demo-direct/case.yaml"
run_hook "$HOOK" "$(write_input Write "$p/evals/demo/demo-direct/case.yaml")"
defect "cas d'évaluation hors JSON" 'case\.yaml.*JSON'
echo '{"schema_version": "1.0", "name": "demo-direct"}' >"$p/evals/demo/demo-direct/case.yaml"
run_hook "$HOOK" "$(write_input Write "$p/evals/demo/demo-direct/case.yaml")"
quiet "cas d'évaluation en JSON : en silence"
printf -- '---\nname: demo\ndescription: Use when: anything\n---\n\nCorps.\n' >"$p/skills/demo/SKILL.md"
run_hook "$HOOK" "$(write_input Edit "$p/skills/demo/SKILL.md")"
defect "en-tête de skill illisible par l'analyseur strict" 'skills/demo/SKILL\.md.*en-tête'
printf -- '---\nname: demo\ndescription: "Démo."\n---\n\nCorps.\n' >"$p/skills/demo/SKILL.md"
run_hook "$HOOK" "$(write_input Edit "$p/skills/demo/SKILL.md")"
quiet "en-tête de skill lisible : en silence"
printf -- '---\nname: relecteur\ntools:\n  - Read\n---\n' >"$p/agents/relecteur.md"
run_hook "$HOOK" "$(write_input Write "$p/agents/relecteur.md")"
defect "en-tête d'agent illisible" 'agents/relecteur\.md.*en-tête'
run_hook "$HOOK" "$(write_input Write "$p/agents/relecteur.md")" PATH="$no_jq"
quiet "dans un artefact, jq absent : fail-open, en silence"

echo "# médiane hors d'un artefact"
input=$(write_input Write "$work/notes.md")
times=()
for _ in $(seq 1 21); do
  start=$(date +%s%N)
  printf '%s' "$input" | "$BASH" "$HOOK" >/dev/null 2>&1
  times+=($((($(date +%s%N) - start) / 1000)))
done
median=$(printf '%s\n' "${times[@]}" | sort -n | sed -n 11p)
((median < 10000)) && pass "médiane hors d'un artefact : $((median / 1000)),$(printf '%03d' $((median % 1000))) ms, sous 10 ms" \
  || fail "médiane hors d'un artefact sous 10 ms" "$((median / 1000)) ms : au-delà, le hook est retiré (choix de Soon)"
rm -rf "$no_jq"

finish
