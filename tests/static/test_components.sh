#!/usr/bin/env bash
# The components plugin-plugin itself ships, and how its hooks are wired. Specific to
# plugin-plugin: not copied into the plugins it creates.
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
SUITE=test_components
HOOKS_JSON="$PLUGIN_ROOT/hooks/hooks.json"

echo "# skills"
for skill in new add check release reaudit; do
  [[ -f $PLUGIN_ROOT/skills/$skill/SKILL.md ]] && pass "skill $skill présent" || fail "skill $skill présent"
done
# frame, create and resume are folded into new (phase 28), their suites into evals/new.
for skill in frame create resume; do
  [[ ! -e $PLUGIN_ROOT/skills/$skill && ! -e $PLUGIN_ROOT/evals/$skill ]] && pass "skill $skill retiré, sa suite aussi" \
    || fail "skill $skill retiré, sa suite aussi"
done
[[ $(ls -d "$PLUGIN_ROOT"/skills/*/ | grep -c '') == 5 ]] && pass "cinq skills, aucun autre" || fail "cinq skills, aucun autre" "$(ls "$PLUGIN_ROOT/skills")"
grep -qx 'disable-model-invocation: true' "$PLUGIN_ROOT/skills/reaudit/SKILL.md" 2>/dev/null \
  && pass "reaudit ne se lance que sur demande explicite" || fail "reaudit ne se lance que sur demande explicite"
grep -qx 'disable-model-invocation: true' "$PLUGIN_ROOT/skills/release/SKILL.md" 2>/dev/null \
  && pass "release ne se lance que sur demande explicite" || fail "release ne se lance que sur demande explicite"

echo "# hooks"
# One line per command hook, fields joined by \x1f (read merges consecutive tabs).
hooks=$(jq -r '.hooks | to_entries[] | .key as $event | .value[] | (.matcher // "") as $m
               | .hooks[] | [$event, $m, (.type // ""), (.command // ""), (.args[0] // ""),
                             (.onFailure // ""), ((.args // []) | length), (.timeout // "")]
               | map(tostring) | join("\u001f")' "$HOOKS_JSON" 2>/dev/null)
# expect_hook <event> <matcher> <script> <onFailure> <timeout>: wired exactly so.
expect_hook() {
  local sep=$'\x1f'
  if grep -qxF "$1$sep$2${sep}command${sep}bash$sep\${CLAUDE_PLUGIN_ROOT}/hooks/scripts/$3$sep$4${sep}1$sep$5" <<<"$hooks"; then
    pass "câblé : $1 [$2] $3 onFailure=$4 timeout=$5"
  else
    fail "câblé : $1 [$2] $3 onFailure=$4 timeout=$5" "hooks : $(tr '\037' ' ' <<<"$hooks")"
  fi
}
expect_hook PostToolUse 'Edit|Write' doc-status-guard.sh continue 10
expect_hook UserPromptSubmit '' consent-capture.sh continue 10
expect_hook PostToolUse 'AskUserQuestion' consent-capture.sh continue 10
expect_hook PreToolUse 'Bash|Edit|Write|AskUserQuestion' gesture-guard.sh block 10
expect_hook PostToolUse 'Edit|Write' artifact-check.sh continue 10
# No Stop hook: the fiche on disk is the resume point, and a reminder at the end of each turn was
# one more interruption (phase 28).
[[ $(jq '.hooks.Stop // [] | length' "$HOOKS_JSON" 2>/dev/null) == 0 ]] \
  && pass "aucun hook Stop" || fail "aucun hook Stop" "$(jq -c '.hooks.Stop' "$HOOKS_JSON" 2>/dev/null)"
[[ ! -e $PLUGIN_ROOT/hooks/scripts/checkpoint-reminder.sh && ! -e $PLUGIN_ROOT/tests/hooks/test_checkpoint_reminder.sh ]] \
  && pass "checkpoint-reminder retiré, script et test" || fail "checkpoint-reminder retiré, script et test"
[[ $(grep -c '' <<<"$hooks") == 5 ]] && pass "cinq hooks câblés, aucun autre" \
  || fail "cinq hooks câblés, aucun autre" "$(tr '\037' ' ' <<<"$hooks")"

finish
