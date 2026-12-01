#!/usr/bin/env bash
# artifact-check — PostToolUse hook for Edit and Write.
# On an artifact of a plugin — .claude-plugin/plugin.json and marketplace.json, hooks/hooks.json,
# .mcp.json and evals/<skill>/<case>/case.yaml, which must parse as JSON; the header of
# skills/<skill>/SKILL.md or agents/<agent>.md, which must parse under the strict reader of
# tests/headers.sh — a defect of form exits 2, the reason on stderr: Claude reads it and fixes the
# file at once, instead of meeting it at the suite. A plugin is a folder holding
# .claude-plugin/plugin.json.
# Its context is tested first, with bash builtins only: installed for the account, it sees every
# write of every session, and outside an artifact it exits 0 in silence; its test measures its
# median there, under 10 ms. It assumes no order among the hooks of an event.
# Fail-open: an internal problem (jq missing, an unreadable input or file) exits 0 in silence;
# hooks.json sets "onFailure": "continue".

# 1. Context, with builtins only.
IFS= read -r -d '' input || true
[[ $input =~ \"file_path\"[[:space:]]*:[[:space:]]*\"(([^\"\\]|\\.)*)\" ]] || exit 0
file=${BASH_REMATCH[1]}
file=${file//\\\//\/}
file=${file//\\\"/\"}
file=${file//\\\\/\\}
case $file in
  */.claude-plugin/plugin.json | */.claude-plugin/marketplace.json) root=${file%/.claude-plugin/*} kind=json ;;
  */hooks/hooks.json) root=${file%/hooks/hooks.json} kind=json ;;
  */.mcp.json) root=${file%/.mcp.json} kind=json ;;
  */evals/*/*/case.yaml) root=${file%/evals/*/*/case.yaml} kind=json ;;
  */skills/*/SKILL.md) root=${file%/skills/*/SKILL.md} kind=header ;;
  */agents/*.md) root=${file%/agents/*.md} kind=header ;;
  *) exit 0 ;;
esac
rel=${file#"$root"/}
# One level only: skills/<skill>/SKILL.md, agents/<agent>.md, evals/<skill>/<case>/case.yaml.
case $rel in
  skills/*/*/* | agents/*/* | evals/*/*/*/*) exit 0 ;;
esac
[[ -f $root/.claude-plugin/plugin.json && -f $file ]] || exit 0

# 2. Decision: an internal problem still exits 0.
command -v jq >/dev/null 2>&1 || exit 0
if [[ $kind == json ]]; then
  if ! error=$(jq empty "$file" 2>&1); then
    printf 'artifact-check : %s : JSON illisible — %s. À corriger avant de s%sen servir.\n' "$rel" "${error:0:200}" "'" >&2
    exit 2
  fi
else
  # shellcheck source=../../tests/headers.sh
  source "${BASH_SOURCE[0]%/*}/../../tests/headers.sh" 2>/dev/null || exit 0
  if ! read_frontmatter "$file"; then
    printf "artifact-check : %s : en-tête illisible par l'analyseur strict — %s. Un en-tête cassé se charge sans ses champs : à corriger.\n" "$rel" "$FM_ERROR" >&2
    exit 2
  fi
fi
exit 0
