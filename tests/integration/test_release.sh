#!/usr/bin/env bash
# pp.sh release, the rehearsal of a publication, on a plugin created by pp.sh create: refused on a
# dirty tree, a red strict validation or suite (US-23); version proposed by the nature of the
# change, CHANGELOG entry drafted, tag checked by claude plugin tag --dry-run (US-22); marketplace
# read on GitHub through gh api (US-28); context cost per component, alert above 1 000 tokens
# (US-25); every gesture listed with its exact command and none run — the gh and git push stubs
# log nothing, the plugin is left identical (US-24); the install or update command (US-29).
# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
# shellcheck source=../helpers/plugin.sh
source "$(dirname "${BASH_SOURCE[0]}")/../helpers/plugin.sh"
SUITE=test_release
# shellcheck source=../helpers/release.sh
source "$(dirname "${BASH_SOURCE[0]}")/../helpers/release.sh"

echo "# refus (US-23), plugin identique"
p=$(copy dirty)
printf 'retouche\n' >>"$p/README.md"
refused "changement non enregistré" "$p" 1 'refusé : changements non enregistrés.*README\.md'
p=$(copy untracked)
printf 'brouillon\n' >"$p/notes.txt"
refused "fichier non suivi" "$p" 1 'refusé : changements non enregistrés.*notes\.txt'
p=$(copy invalid)
jq '. + {bogus: 1}' "$p/.claude-plugin/plugin.json" >"$p/manifest.tmp" && mv "$p/manifest.tmp" "$p/.claude-plugin/plugin.json"
commit "$p" "chore: champ inconnu"
refused "validation stricte rouge" "$p" 1 "refusé : la validation stricte n'est pas verte"
p=$(copy red)
cat >"$p/tests/static/test_rouge.sh" <<'EOF'
#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
SUITE=test_rouge
fail "toujours rouge"
finish
EOF
commit "$p" "test: toujours rouge"
refused "suite rouge" "$p" 1 "refusé : la suite du plugin n'est pas verte \(exit 1\)"
# A script of scripts/ ships only with the component that cites it (MODEL.md, R12; US-39).
# outil <dir> [mark]: scripts/outil.sh, with a # CALLER: mark when one is given, committed.
outil() {
  local mark=""
  trial "$1" && mkdir -p "$1/scripts" || return 1
  [[ -z ${2:-} ]] || mark="# CALLER: $2"$'\n'
  printf '#!/usr/bin/env bash\n# outil: prints its name.\n%secho outil\n' "$mark" >"$1/scripts/outil.sh"
  commit "$1" "feat: scripts/outil.sh"
}
p=$(copy building)
outil "$p" skills/demo/SKILL.md
refused "script en construction, marqué" "$p" 1 \
  'refusé : script en construction, que rien ne cite : scripts/outil\.sh \(appelant annoncé : skills/demo/SKILL\.md\) ; un script ne se publie pas sans le composant qui l.appelle\. Rien n.a été envoyé\.'
p=$(copy orphan)
outil "$p"
refused "script que rien ne cite, sans marque" "$p" 1 'refusé : script en construction, que rien ne cite : scripts/outil\.sh ;'
p=$(copy cited)
trial "$p" && printf '\nRun `bash "${CLAUDE_PLUGIN_ROOT}/scripts/outil.sh"`.\n' >>"$p/skills/demo/SKILL.md"
outil "$p"
run_release "$p"
expect_exit "script cité par un skill : la répétition passe" 0
mkdir -p "$work/nested/$NAME"
git -C "$work/nested" init -q -b main
git -C "$base" archive HEAD | tar -x -C "$work/nested/$NAME"
commit "$work/nested" "chore: un dépôt qui contient le plugin"
refused "plugin hors de la racine de son dépôt" "$work/nested/$NAME" 1 "n'est pas la racine de son dépôt git"
p=$(copy branch)
trial "$p" && git -C "$p" switch -q -c feat/essai
refused "autre branche que main" "$p" 1 'refusé : on publie depuis main.*feat/essai'
p=$(copy tagged)
trial "$p" && git -C "$p" tag -a "$NAME--v0.1.0" -m "$NAME 0.1.0"
refused "rien depuis la dernière étiquette" "$p" 1 "refusé : rien à publier depuis $NAME--v0\.1\.0"
p=$(copy elsewhere)
trial "$p" && git -C "$p" remote add origin "https://github.com/autrui/$NAME.git"
refused "origin ailleurs que sur le dépôt du plugin" "$p" 1 "refusé : origin pointe vers https://github.com/autrui/$NAME\.git"
p=$(copy offline)
refused "GitHub illisible" "$p" 2 'bloqué : GitHub illisible' -- STUB_GH_FAIL=1
no_gh=$(path_without gh)
refused "gh absent" "$p" 2 'bloqué : gh introuvable' -- PATH="$work/stub-nogh:$no_gh"
rm -rf "$no_gh"
refused "claude plugin tag --dry-run refuse" "$p" 1 "refusé : claude plugin tag --dry-run refuse l'étiquette : ✘ Tag \"$NAME--v0\.1\.0\" already exists" \
  -- STUB_TAG_REFUSE="Tag \"$NAME--v0.1.0\" already exists locally."
refused "--bump inconnu" "$p" 1 'refusé : --bump' --bump huge
refused "--bump à la première publication" "$p" 1 'refusé : première publication' --bump minor

echo "# refus : documents et description (US-36, US-35)"
p=$(copy noversion)
sed -i -E 's/^Version \*\*[0-9.]+\*\*/Version inconnue/' "$p/README.md"
commit "$p" "docs: version retirée du README"
refused "README sans ligne de version" "$p" 1 'refusé : README\.md n.a pas de ligne « Version \*\*X\.Y\.Z\*\* »'
p=$(copy unnamed)
bare_skill "$p" secret
commit "$p" "feat: skill secret, absent du README"
refused "README qui ne nomme pas un composant" "$p" 1 'refusé : le README ne nomme pas : skill secret ;'
p=$(copy nodesc)
describe "$p" 'del(.description)'
refused "description absente" "$p" 1 'refusé : description absente de \.claude-plugin/plugin\.json'
p=$(copy multiline)
describe "$p" '.description = "Deux\nlignes."'
refused "description sur deux lignes" "$p" 1 'refusé : la description de plugin\.json tient sur plusieurs lignes'
p=$(copy longdesc)
describe "$p" '.description = ([range(351)] | map("x") | join(""))'
refused "description au-delà de 350 caractères" "$p" 1 'refusé : description de plugin\.json de 351 caractères, au-delà des 350 que GitHub accepte'
p=$(copy accents)
describe "$p" '.description = ([range(350)] | map("é") | join(""))'
run_release "$p"
expect_exit "350 caractères accentués : acceptés, comptés en caractères" 0

echo "# première publication : la répétition"
p=$(copy first)
before=$(tree_sum "$p")
rm -f "$work/gh-gestures.log" "$work/gh-reads.log" "$work/push.log" "$work/tag.log"
run_release "$p"
expect_exit "répétition : exit 0" 0
tag_calls=$(cat "$work/tag.log" 2>/dev/null)
[[ $(grep -c . <<<"$tag_calls") == 1 && $tag_calls == "plugin tag --dry-run /"* && $tag_calls != *" $p" ]] \
  && pass "claude plugin tag --dry-run lancé une fois, sur la copie jetable" || fail "claude plugin tag --dry-run lancé une fois, sur la copie jetable" "$tag_calls"
expect_line "annonce : rien n'est envoyé" "^répétition de publication : $NAME — rien n'est envoyé$"
expect_line "dépôt propre, sur main" '^dépôt : .*, branche main, arbre propre$'
expect_line "version de première publication" '^version : 0\.1\.0 \(première publication, version de plugin\.json\)$'
expect_line "coût permanent et seuil (US-25)" '^coût en contexte : ~[0-9]+ tokens permanents \(seuil 1000\)$'
expect_line "coût du composant demo" "^  - demo : ~[0-9.]+k? permanent, ~[0-9.]+k? à l'appel$"
refuse_line "aucune alerte sous le seuil" '^alerte'
expect_line "validation stricte de l'état étiqueté" '^validation stricte : ok \., ok \.claude-plugin/plugin\.json, ok skills$'
expect_line "suite du plugin verte" '^suite du plugin : exit 0 \(réussies : [0-9]+, échouées : 0'
expect_line "entrée du CHANGELOG datée" "^  ## \[0\.1\.0\] — $TODAY$"
expect_line "coût inscrit dans l'entrée" '^  Coût en contexte permanent : ~[0-9]+ tokens — demo ~[0-9.]+k?\.$'
expect_line "étiquette vérifiée par claude plugin tag --dry-run" "^étiquette : $NAME--v0\.1\.0, vérifiée par claude plugin tag --dry-run \(exit 0\)$"
expect_line "marketplace lue sur GitHub (US-28)" "^marketplace soon \(GitHub\) : $NAME absent, PR d'ajout$"
expect_line "dépôt lu sur GitHub" "^dépôt soonlysoul/$NAME \(GitHub\) : absent, à créer$"
expect_line "entrée de marketplace validée" "^marketplace modifiée : validation stricte ok$"
grep -q '^api repos/soonlysoul/claude-plugins/contents/.claude-plugin/marketplace.json ' "$work/gh-reads.log" 2>/dev/null \
  && pass "la marketplace est lue par gh api" || fail "la marketplace est lue par gh api" "$(cat "$work/gh-reads.log" 2>&1)"
grep -qx "api repos/soonlysoul/$NAME" "$work/gh-reads.log" 2>/dev/null \
  && pass "le dépôt est cherché par gh api" || fail "le dépôt est cherché par gh api" "$(cat "$work/gh-reads.log" 2>&1)"
keys=$(gesture_keys)
want="write commit tag repo origin push-main push-tag clone branch entry market-commit push-branch pr"
[[ $keys == "$want" ]] && pass "gestes ordonnés, chacun avec sa commande (US-24)" || fail "gestes ordonnés, chacun avec sa commande (US-24)" "obtenu : $keys"
expect_line "étiquette annoncée exactement" "^  3\. \[local\] étiquette : claude plugin tag $p$"
expect_line "PR : coût par composant (US-25)" '^  [0-9]+\. \[GitHub\] PR de marketplace : .*Coût en contexte permanent : ~[0-9]+ tokens — demo ~'
expect_line "annonce : aucun geste exécuté" '^répétition terminée : 13 gestes listés, aucun exécuté$'
expect_line "installation après la fusion (US-29)" '^  claude plugin marketplace update soon$'
expect_line "commande d'installation" "^  claude plugin install $NAME@soon$"
nothing_sent "première publication"
[[ $(tree_sum "$p") == "$before" ]] && pass "plugin identique après la répétition" || fail "plugin identique après la répétition"
[[ -z $(git -C "$p" tag -l) ]] && pass "aucune étiquette posée" || fail "aucune étiquette posée" "$(git -C "$p" tag -l)"

echo "# les gestes locaux annoncés sont exacts"
mapfile -t local_gestures < <(gestures | head -n 3)
for command in "${local_gestures[@]}"; do
  if PATH="$STUBPATH" bash -c "$command" >/dev/null 2>&1; then pass "lancé tel quel : ${command:0:60}"; else fail "lancé tel quel : $command"; fi
done
[[ $(jq -r .version "$p/.claude-plugin/plugin.json") == 0.1.0 ]] && pass "plugin.json : 0.1.0" || fail "plugin.json : 0.1.0"
grep -qx "## \[0.1.0\] — $TODAY" "$p/CHANGELOG.md" && pass "CHANGELOG : [0.1.0] — $TODAY" || fail "CHANGELOG : [0.1.0] — $TODAY"
grep -q 'en cours' "$p/CHANGELOG.md" && fail "CHANGELOG : plus de section en cours" || pass "CHANGELOG : plus de section en cours"
[[ $(git -C "$p" tag -l) == "$NAME--v0.1.0" ]] && pass "étiquette $NAME--v0.1.0 posée" || fail "étiquette $NAME--v0.1.0 posée" "$(git -C "$p" tag -l)"
[[ -z $(git -C "$p" status --porcelain) ]] && pass "arbre propre après le commit de version" || fail "arbre propre après le commit de version" "$(git -C "$p" status --porcelain)"

echo "# release-write"
p=$(copy write)
run_write() { PP_OUTPUT=$(PATH="$STUBPATH" "$BASH" "$PP" release-write "$@" 2>&1); PP_STATUS=$?; }
run_write "$p" --version 0.1
expect_exit "version hors SemVer : refusé" 1
run_write "$p" --version 0.2.0
expect_exit "release-write : exit 0" 0
changed=$(git -C "$p" diff --numstat -- .claude-plugin/plugin.json | cut -f1-2)
[[ $changed == $'1\t1' ]] && pass "plugin.json : seule la ligne de version change" || fail "plugin.json : seule la ligne de version change" "$changed"
[[ $(jq -r .version "$p/.claude-plugin/plugin.json") == 0.2.0 ]] && pass "plugin.json : 0.2.0" || fail "plugin.json : 0.2.0"
grep -qx "## \[0.2.0\] — $TODAY" "$p/CHANGELOG.md" && pass "section en cours datée : [0.2.0] — $TODAY" || fail "section en cours datée : [0.2.0] — $TODAY"
grep -qF 'Version **0.2.0**' "$p/README.md" && pass "README : Version **0.2.0** (US-36)" || fail "README : Version **0.2.0** (US-36)" "$(grep -m 1 'Version' "$p/README.md")"
changed=$(git -C "$p" diff --numstat -- README.md | cut -f1-2)
[[ $changed == $'1\t1' ]] && pass "README : seule la ligne de version change" || fail "README : seule la ligne de version change" "$changed"
[[ -z $(git -C "$p" diff --name-only -- .claude-plugin/marketplace.json) ]] && pass "marketplace locale déjà alignée : inchangée" \
  || fail "marketplace locale déjà alignée : inchangée" "$(git -C "$p" diff -- .claude-plugin/marketplace.json)"
expect_line "release-write nomme le README" '^écrit : .*, README\.md \(Version \*\*0\.2\.0\*\*\)$'
snapshot=$(tree_sum "$p")
run_write "$p" --version 0.2.0
[[ $PP_STATUS == 0 && $(tree_sum "$p") == "$snapshot" ]] && pass "release-write rejoué : rien ne change" || fail "release-write rejoué : rien ne change" "exit $PP_STATUS"
p=$(published write-old)
run_write "$p" --version 0.1.0
expect_exit "version déjà étiquetée : refusé" 1
expect_line "raison : version pas plus récente" 'refusé : 0\.1\.0 .*plus récente.*0\.1\.0'
p=$(copy write-local)
trial "$p" && jq '.plugins[0].description = "Ancienne."' "$p/.claude-plugin/marketplace.json" >"$p/m.tmp" && mv "$p/m.tmp" "$p/.claude-plugin/marketplace.json"
commit "$p" "chore: marketplace locale en retard"
run_write "$p" --version 0.2.0
expect_exit "marketplace locale divergente : exit 0" 0
[[ $(jq -r '.plugins[0].description' "$p/.claude-plugin/marketplace.json") == "Plugin d'essai." ]] \
  && pass "marketplace locale : la description de plugin.json (US-35)" || fail "marketplace locale : la description de plugin.json (US-35)"
changed=$(git -C "$p" diff --numstat -- .claude-plugin/marketplace.json | cut -f1-2)
[[ $changed == $'1\t1' ]] && pass "marketplace locale : seule la description change" || fail "marketplace locale : seule la description change" "$changed"
expect_line "release-write nomme la marketplace locale" '^écrit : .*, \.claude-plugin/marketplace\.json \(description\)$'
p=$(copy write-noversion)
sed -i -E 's/^Version \*\*[0-9.]+\*\*/Version inconnue/' "$p/README.md"
commit "$p" "docs: version retirée du README"
before=$(tree_sum "$p")
run_write "$p" --version 0.2.0
expect_exit "release-write, README sans ligne de version : refusé" 1
expect_line "release-write : raison nommée" 'refusé : .*README\.md n.a pas de ligne « Version \*\*X\.Y\.Z\*\* »'
[[ $(tree_sum "$p") == "$before" ]] && pass "release-write refusé : plugin identique" || fail "release-write refusé : plugin identique"

# After a release, add opens « ## [à venir] — en cours » above the dated section.
p=$(published unreleased)
awk '/^## \[/ && !done { print "## [à venir] — en cours\n\n### Ajouté\n\n- Skill `extra`, entrée écrite par add.\n"; done = 1 } { print }' \
  "$p/CHANGELOG.md" >"$p/changelog.tmp" && mv "$p/changelog.tmp" "$p/CHANGELOG.md"
demo_skill "$p" extra
commit "$p" "feat: ajouter le skill extra"
run_write "$p" --version 0.2.0
expect_exit "section à venir : exit 0" 0
section=$(awk '/^## \[0\.2\.0\] — / { on = 1 } on && /^## \[0\.1\.0\]/ { exit } on' "$p/CHANGELOG.md")
grep -qx "## \[0.2.0\] — $TODAY" <<<"$section" && grep -qxF -- '- Skill `extra`, entrée écrite par add.' <<<"$section" \
  && pass "section à venir datée, ses entrées gardées" || fail "section à venir datée, ses entrées gardées" "$(tr '\n' '|' <<<"$section")"
[[ $(grep -c '^### Ajouté$' <<<"$section") == 1 ]] && pass "aucune entrée rédigée en double" || fail "aucune entrée rédigée en double" "$(tr '\n' '|' <<<"$section")"
[[ $(grep -c "^## \[0\.1\.0\] — $TODAY$" "$p/CHANGELOG.md") == 1 ]] && ! grep -q 'en cours' "$p/CHANGELOG.md" \
  && pass "section publiée intacte, plus de section en cours" || fail "section publiée intacte, plus de section en cours"

echo "# marketplace-entry"
mkdir -p "$work/market/.claude-plugin"
PATH="$STUBPATH" gh api repos/soonlysoul/claude-plugins/contents/.claude-plugin/marketplace.json >"$work/market/.claude-plugin/marketplace.json"
PATH="$STUBPATH" gh api repos/soonlysoul/claude-plugins/contents/README.md >"$work/market/README.md"
cp "$work/market/README.md" "$work/readme-before.md"
run_entry() { PP_OUTPUT=$("$BASH" "$PP" marketplace-entry "$@" 2>&1); PP_STATUS=$?; }
row="| \`$NAME\` | Plugin d'essai. | [soonlysoul/$NAME](https://github.com/soonlysoul/$NAME) |"
install="claude plugin install $NAME@soon --scope user"
run_entry "$work/market" --name "$NAME" --description "Plugin d'essai."
expect_exit "marketplace-entry : exit 0" 0
jq -e --arg n "$NAME" '.plugins[-1] == {name: $n, source: {source: "github", repo: "soonlysoul/\($n)"}, description: "Plugin d'"'"'essai."}
                       and (.plugins | length) == 3' "$work/market/.claude-plugin/marketplace.json" >/dev/null \
  && pass "entrée au format de la marketplace soon" || fail "entrée au format de la marketplace soon" "$(jq -c '.plugins[-1]' "$work/market/.claude-plugin/marketplace.json")"
added=$(diff "$work/readme-before.md" "$work/market/README.md" | grep -E '^[<>]')
[[ $added == "> $row"$'\n'"> $install" ]] && pass "README : la ligne du plugin et sa commande d'installation, rien d'autre (US-35)" \
  || fail "README : la ligne du plugin et sa commande d'installation, rien d'autre (US-35)" "$(tr '\n' '|' <<<"$added")"
[[ $(grep -n -A1 -F '| `plugin-beta` |' "$work/market/README.md" | tail -n 1) == *"-$row" ]] \
  && pass "README : la ligne à la fin du tableau" || fail "README : la ligne à la fin du tableau"
[[ $(grep -n -A1 -Fx 'claude plugin install plugin-beta@soon --scope user' "$work/market/README.md" | tail -n 1) == *"-$install" ]] \
  && pass "README : la commande à la suite des autres, dans le premier bloc" || fail "README : la commande à la suite des autres, dans le premier bloc"
expect_line "marketplace-entry nomme le README" "^écrit : $work/market/README\.md \(ligne de $NAME, commande d'installation\)$"
run_entry "$work/market" --name plugin-alpha --description "Doublon."
expect_exit "nom déjà présent : refusé" 1
expect_line "nom déjà présent : --update proposé" 'refusé : plugin-alpha est déjà dans .* ; --update pour aligner sa description'
cp "$work/market/README.md" "$work/readme-before.md"
run_entry "$work/market" --name "$NAME" --description "Nouvelle | description." --update
expect_exit "marketplace-entry --update : exit 0" 0
jq -e --arg n "$NAME" '(.plugins | length) == 3 and (.plugins[-1] == {name: $n, source: {source: "github", repo: "soonlysoul/\($n)"}, description: "Nouvelle | description."})' \
  "$work/market/.claude-plugin/marketplace.json" >/dev/null \
  && pass "--update : la description de l'entrée, rien d'autre" || fail "--update : la description de l'entrée, rien d'autre" "$(jq -c '.plugins[-1]' "$work/market/.claude-plugin/marketplace.json")"
changed=$(diff "$work/readme-before.md" "$work/market/README.md" | grep -E '^[<>]')
[[ $changed == "< $row"$'\n'"> | \`$NAME\` | Nouvelle \\| description. | [soonlysoul/$NAME](https://github.com/soonlysoul/$NAME) |" ]] \
  && pass "--update : la ligne remplacée en place, la barre échappée" || fail "--update : la ligne remplacée en place, la barre échappée" "$(tr '\n' '|' <<<"$changed")"
[[ $(grep -cFx "$install" "$work/market/README.md") == 1 ]] && pass "--update : la commande d'installation n'est pas doublée" \
  || fail "--update : la commande d'installation n'est pas doublée"
run_entry "$work/market" --name plugin-absent --description "x" --update
expect_exit "--update d'un plugin absent : refusé" 1
expect_line "--update d'un plugin absent : raison nommée" "refusé : plugin-absent n'est pas dans .*marketplace\.json"
mkdir -p "$work/market-notable/.claude-plugin"
cp "$work/market/.claude-plugin/marketplace.json" "$work/market-notable/.claude-plugin/"
printf '# Marketplace\n\nSans tableau.\n' >"$work/market-notable/README.md"
before=$(tree_sum "$work/market-notable")
run_entry "$work/market-notable" --name plugin-autre --description "x"
expect_exit "README sans tableau des plugins : refusé" 1
expect_line "README sans tableau : raison nommée" 'refusé : .*README\.md : pas de tableau des plugins'
[[ $(tree_sum "$work/market-notable") == "$before" ]] && pass "README sans tableau : rien d'écrit, ni l'entrée" || fail "README sans tableau : rien d'écrit, ni l'entrée"
rm "$work/market-notable/README.md"
run_entry "$work/market-notable" --name plugin-autre --description "x"
expect_exit "README absent : refusé" 1
run_entry "$work/nowhere" --name "$NAME" --description "x"
expect_exit "marketplace absente : refusé" 1

finish
