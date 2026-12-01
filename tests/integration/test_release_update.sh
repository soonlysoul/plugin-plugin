#!/usr/bin/env bash
# pp.sh release after a first publication: a component added (minor), descriptions that diverge
# (US-35), only an alignment (US-37), a component removed or an instruction fixed, a hook moved
# from the shell form to the exec form, the cost alert (US-25). Every gesture listed, none run;
# the plugin left identical. The setting is tests/helpers/release.sh, shared with test_release.sh.
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
# shellcheck source=../helpers/plugin.sh
source "$(dirname "${BASH_SOURCE[0]}")/../helpers/plugin.sh"
SUITE=test_release_update
# shellcheck source=../helpers/release.sh
source "$(dirname "${BASH_SOURCE[0]}")/../helpers/release.sh"

echo "# composant ajouté après une publication"
p=$(published minor)
demo_skill "$p" extra
commit "$p" "feat: ajouter le skill extra"
before=$(tree_sum "$p")
rm -f "$work/gh-gestures.log" "$work/push.log"
run_release "$p" -- STUB_REPOS="$NAME" STUB_LISTED="$NAME"
expect_exit "répétition : exit 0" 0
expect_line "version mineure, depuis l'étiquette" "^version : 0\.1\.0 → 0\.2\.0 \(mineure : composant ajouté : skill extra ; depuis $NAME--v0\.1\.0\)$"
expect_line "entrée nouvelle" "^  ## \[0\.2\.0\] — $TODAY$"
expect_line "composant ajouté au CHANGELOG" '^  - Skill `extra`\.$'
expect_line "dépôt déjà présent" "^dépôt soonlysoul/$NAME \(GitHub\) : présent$"
expect_line "plugin déjà dans la marketplace" "^marketplace soon \(GitHub\) : $NAME présent, aucune PR$"
keys=$(gesture_keys)
[[ $keys == "write commit tag push-main push-tag" ]] && pass "gestes d'une mise à jour" || fail "gestes d'une mise à jour" "obtenu : $keys"
expect_line "descriptions déjà alignées" '^descriptions : alignées sur plugin\.json$'
expect_line "commit de version : README et marketplace locale compris" "^  2\. \[local\] commit de version : git -C $p commit -m .* -- \.claude-plugin/plugin\.json CHANGELOG\.md README\.md$"
expect_line "mise à jour sur chaque appareil (US-29)" "^  claude plugin update $NAME@soon$"
nothing_sent "mise à jour"
[[ -z $(git --git-dir="$work/minor/remotes/$NAME.git" for-each-ref) ]] && pass "dépôt distant (nu) vide" || fail "dépôt distant (nu) vide"
[[ $(tree_sum "$p") == "$before" ]] && pass "plugin identique après la répétition" || fail "plugin identique après la répétition"
run_release "$p" --bump major -- STUB_REPOS="$NAME" STUB_LISTED="$NAME"
expect_line "--bump plus fort : imposé, nature rappelée" "^version : 0\.1\.0 → 1\.0\.0 \(majeure, imposée par --bump ; la nature du changement donne mineure : composant ajouté : skill extra ; depuis $NAME--v0\.1\.0\)$"
refused "--bump plus faible que la nature du changement" "$p" 1 'refusé : --bump patch est plus faible que la nature du changement \(mineure' --bump patch -- STUB_REPOS="$NAME" STUB_LISTED="$NAME"

echo "# descriptions divergentes après une publication (US-35)"
p=$(published describe)
demo_skill "$p" extra
commit "$p" "feat: ajouter le skill extra"
before=$(tree_sum "$p")
rm -f "$work/gh-gestures.log" "$work/push.log"
listed=(STUB_REPOS="$NAME" STUB_LISTED="$NAME")
run_release "$p" -- "${listed[@]}" STUB_REPO_DESCRIPTION="" STUB_ENTRY_DESCRIPTION="Ancienne." STUB_README_DESCRIPTION="Ancienne."
expect_exit "trois surfaces divergentes : exit 0" 0
expect_line "chaque surface divergente nommée" '^descriptions : à aligner sur plugin\.json — dépôt GitHub, entrée de marketplace, README de marketplace$'
keys=$(gesture_keys)
want="write commit tag push-main push-tag describe clone branch entry-update market-commit push-branch pr"
[[ $keys == "$want" ]] && pass "gestes : la mise à jour, puis l'alignement" || fail "gestes : la mise à jour, puis l'alignement" "obtenu : $keys"
expect_line "description du dépôt, celle de plugin.json" "^  6\. \[GitHub\] description du dépôt : gh repo edit soonlysoul/$NAME --description \"Plugin d'essai\.\"$"
expect_line "copie de la marketplace propre à la branche" "^  7\. \[local\] copie de la marketplace : gh repo clone soonlysoul/claude-plugins .*/plugin-plugin-release/$NAME/align-$NAME-0\.2\.0$"
expect_line "branche d'alignement à la version" "^  8\. \[local\] branche de marketplace : git -C .* switch -c align-$NAME-0\.2\.0$"
expect_line "entrée mise à jour, pas ajoutée" "^  9\. \[local\] entrée de marketplace : .* marketplace-entry .* --name $NAME --description \"Plugin d'essai\.\" --update$"
expect_line "PR de mise à jour" "^  12\. \[GitHub\] PR de marketplace : gh pr create --repo soonlysoul/claude-plugins --base main --head align-$NAME-0\.2\.0 --title \"Mettre à jour la description de $NAME 0\.2\.0\""
expect_line "marketplace modifiée : validée" '^marketplace modifiée : validation stricte ok$'
expect_line "mise à jour, puis marketplace rafraîchie" "^  claude plugin update $NAME@soon$"
nothing_sent "descriptions divergentes"
[[ $(tree_sum "$p") == "$before" ]] && pass "plugin identique après la répétition" || fail "plugin identique après la répétition"
run_release "$p" -- "${listed[@]}" STUB_REPO_DESCRIPTION="Ancienne."
expect_line "seul le dépôt diverge : nommé" '^descriptions : à aligner sur plugin\.json — dépôt GitHub$'
keys=$(gesture_keys)
[[ $keys == "write commit tag push-main push-tag describe" ]] && pass "seul le dépôt diverge : un geste de plus" || fail "seul le dépôt diverge : un geste de plus" "obtenu : $keys"
run_release "$p" -- "${listed[@]}" STUB_README_NO_INSTALL=1
expect_line "commande d'installation absente : README à aligner" '^descriptions : à aligner sur plugin\.json — README de marketplace$'
keys=$(gesture_keys)
[[ $keys == "write commit tag push-main push-tag clone branch entry-update market-commit push-branch pr" ]] \
  && pass "commande d'installation absente : une PR" || fail "commande d'installation absente : une PR" "obtenu : $keys"
refused "branche d'alignement déjà sur GitHub, PR ouverte nommée" "$p" 1 \
  "refusé : la branche align-$NAME-0\.2\.0 est déjà sur GitHub \(soonlysoul/claude-plugins\) ; PR ouverte : https://github\.com/soonlysoul/claude-plugins/pull/7" \
  -- "${listed[@]}" STUB_ENTRY_DESCRIPTION="Ancienne." STUB_BRANCHES="align-$NAME-0.2.0" STUB_PR="https://github.com/soonlysoul/claude-plugins/pull/7"

echo "# alignement, rien à publier (US-37)"
p=$(published align)
before=$(tree_sum "$p")
rm -f "$work/gh-gestures.log" "$work/push.log" "$work/tag.log"
run_release "$p" -- "${listed[@]}" STUB_REPO_DESCRIPTION="Ancienne." STUB_ENTRY_DESCRIPTION="Ancienne."
expect_exit "alignement : exit 0" 0
expect_line "alignement annoncé" "^alignement : rien à publier depuis $NAME--v0\.1\.0 ; ni version, ni CHANGELOG, ni étiquette$"
refuse_line "aucune version proposée" '^version : '
expect_line "surfaces nommées" '^descriptions : à aligner sur plugin\.json — dépôt GitHub, entrée de marketplace$'
keys=$(gesture_keys)
[[ $keys == "describe clone branch entry-update market-commit push-branch pr" ]] && pass "alignement : ses seuls gestes" || fail "alignement : ses seuls gestes" "obtenu : $keys"
expect_line "branche d'alignement à la version publiée" "switch -c align-$NAME-0\.1\.0$"
expect_line "PR d'alignement" "--head align-$NAME-0\.1\.0 --title \"Aligner la description de $NAME\" "
expect_line "après la fusion, la marketplace se rafraîchit" '^  claude plugin marketplace update soon$'
refuse_line "aucune mise à jour du plugin sur les appareils" "claude plugin (update|install) $NAME@soon"
expect_line "alignement : gestes listés, aucun exécuté" '^répétition terminée : 7 gestes listés, aucun exécuté$'
nothing_sent "alignement"
[[ ! -s $work/tag.log ]] && pass "alignement : claude plugin tag jamais lancé" || fail "alignement : claude plugin tag jamais lancé" "$(cat "$work/tag.log")"
[[ $(tree_sum "$p") == "$before" ]] && pass "alignement : plugin identique" || fail "alignement : plugin identique"
run_release "$p" -- "${listed[@]}" STUB_REPO_DESCRIPTION="Ancienne."
keys=$(gesture_keys)
[[ $keys == "describe" ]] && pass "alignement du seul dépôt : un geste, aucune PR" || fail "alignement du seul dépôt : un geste, aucune PR" "obtenu : $keys"
expect_line "sans PR : rien à lancer sur les appareils" "^aucune commande sur les appareils : aucune version nouvelle, aucune PR$"
refused "--bump sur un alignement" "$p" 1 "refusé : alignement sans version : --bump ne s'applique pas" --bump patch -- "${listed[@]}" STUB_REPO_DESCRIPTION="Ancienne."
refused "tout aligné : rien à publier" "$p" 1 "refusé : rien à publier depuis $NAME--v0\.1\.0 ; aucun changement depuis cette étiquette, descriptions alignées sur plugin\.json" -- "${listed[@]}"

echo "# composant retiré, consigne corrigée"
p=$(published major)
trial "$p" && git -C "$p" rm -rq skills/demo
trial "$p" && git -C "$p" commit -qm "refactor: retirer le skill demo"
run_release "$p" -- STUB_REPOS="$NAME" STUB_LISTED="$NAME"
expect_line "composant retiré : majeure" "^version : 0\.1\.0 → 1\.0\.0 \(majeure : composant retiré : skill demo ; depuis $NAME--v0\.1\.0\)$"
expect_line "composant retiré au CHANGELOG" '^  - Skill `demo`\.$'
p=$(published patch)
sed -i 's/^Answer with the codename of the project\.$/Answer with the codename of the project, and nothing else./' "$p/skills/demo/SKILL.md"
commit "$p" "fix: consigne de demo précisée"
run_release "$p" -- STUB_REPOS="$NAME" STUB_LISTED="$NAME"
expect_line "consigne corrigée : correctif" "^version : 0\.1\.0 → 0\.1\.1 \(correctif : aucun composant ajouté ni retiré ; depuis $NAME--v0\.1\.0\)$"
expect_line "commits repris au CHANGELOG" '^  - fix: consigne de demo précisée$'

echo "# hook passé de la forme shell à la forme exec"
# As a plugin published before the exec form declared its guard, under a former vX.Y.Z tag: the
# path in quotes inside the command string. Moved to hooks/scripts/ in exec form, it is the same
# component.
p=$(published shellform)
trial "$p" && mkdir -p "$p/hooks" && printf '#!/usr/bin/env bash\nexit 0\n' >"$p/hooks/garde.sh"
printf '\n- Hook `garde`.\n' >>"$p/README.md"
trial "$p" && jq -n '{hooks: {PreToolUse: [{matcher: "Bash", hooks: [{type: "command",
  command: "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/garde.sh\"", timeout: 15}]}]}}' >"$p/hooks/hooks.json"
commit "$p" "feat: garde en forme shell"
trial "$p" && git -C "$p" tag -d "$NAME--v0.1.0" >/dev/null && git -C "$p" tag -a v0.1.0 -m "$NAME 0.1.0"
trial "$p" && mkdir -p "$p/hooks/scripts" && git -C "$p" mv hooks/garde.sh hooks/scripts/garde.sh
trial "$p" && jq -n '{hooks: {PreToolUse: [{matcher: "Bash", hooks: [{type: "command", command: "bash",
  args: ["${CLAUDE_PLUGIN_ROOT}/hooks/scripts/garde.sh"], timeout: 15, onFailure: "block"}]}]}}' >"$p/hooks/hooks.json"
commit "$p" "refactor: garde en forme exec"
run_release "$p" -- STUB_REPOS="$NAME" STUB_LISTED="$NAME"
expect_line "forme shell entre guillemets, puis exec : correctif" "^version : 0\.1\.0 → 0\.1\.1 \(correctif : aucun composant ajouté ni retiré ; depuis v0\.1\.0\)$"
refuse_line "aucun hook retiré au CHANGELOG" '^  - Hook `'

echo "# alerte de coût (US-25)"
# Beyond the budget, a produced plugin's suite alerts and stays green: the rehearsal goes on.
p=$(copy heavy)
run_release "$p" -- STUB_ALWAYS_ON=1.2k
expect_exit "coût au-delà du seuil : la répétition continue, exit 0" 0
expect_line "alerte au-delà de 1 000 tokens" '^alerte : coût permanent ~1200 tokens, au-delà du seuil de 1000$'
expect_line "coût par composant, même en alerte" "^  - demo : ~1\.2k permanent, ~2k à l'appel$"
expect_line "l'alerte de la suite du plugin est comptée" '^suite du plugin : exit 0 \(.*alertes : 1'
run_release "$p" -- STUB_ALWAYS_ON=1,126
expect_line "~1,126 tok : 1126 tokens, séparateur de milliers lu" '^alerte : coût permanent ~1126 tokens, au-delà du seuil de 1000$'

finish
