# shellcheck shell=bash
# The setting of the release tests, shared by tests/integration/test_release.sh (the rehearsal of a
# first publication, its refusals, release-write, marketplace-entry) and
# tests/integration/test_release_update.sh (a publication that follows a tag): its stubs, its
# helpers, and the test plugin created by pp.sh create. Split in two files, the suite runs in
# parallel (phase 28). Sourced after tests/lib.sh and tests/helpers/plugin.sh.
PP="$PLUGIN_ROOT/scripts/pp.sh"
NAME=plugin-essai-release
TODAY=$(date +%F)

work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT
# The test works from its throwaway folder, and git never looks for a repository above it: a wrong
# path can then never reach the repository the test is run from.
cd "$work" || exit 2
export GIT_CEILING_DIRECTORIES="$work"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid

# Stubs. gh: a read (gh api without a method or a field) is logged to STUB_GH_READS and answered;
# any other call is a gesture, logged to STUB_GH_LOG and refused. The marketplace soon lists
# plugin-alpha, plugin-beta and the names of STUB_LISTED, these described by
# STUB_ENTRY_DESCRIPTION (« Plugin d'essai. » by default) in its marketplace.json and by
# STUB_README_DESCRIPTION in the table of its README, whose install commands leave them out with
# STUB_README_NO_INSTALL=1; the repositories of STUB_REPOS exist, described by
# STUB_REPO_DESCRIPTION; the branches of STUB_BRANCHES exist in the marketplace, with STUB_PR as
# their open PR; STUB_GH_FAIL=1 fails every read like a network error. git: push is a gesture,
# logged to STUB_PUSH_LOG and refused; anything else is the real git. claude: plugin details
# answers STUB_ALWAYS_ON tokens when it is set; plugin tag is logged to STUB_TAG_LOG, and refused
# with STUB_TAG_REFUSE when it is set; anything else is the real claude.
real_git=$(command -v git) real_claude=$(command -v claude)
mkdir -p "$work/stub" "$work/stub-nogh"
printf '#!/usr/bin/env bash\nsource %q\n' "$PLUGIN_ROOT/tests/helpers/plugin.sh" >"$work/stub/gh"
cat >>"$work/stub/gh" <<'EOF'
essai="Plugin d'essai."
gesture=0
[[ $1 == api ]] || gesture=1
for arg in "$@"; do
  case $arg in -X* | --method* | -f | -F | --field* | --raw-field* | --input*) gesture=1 ;; esac
done
if ((gesture)); then
  printf '%s\n' "$*" >>"${STUB_GH_LOG:-/dev/null}"
  echo "gh stub: gesture refused: $*" >&2
  exit 3
fi
printf '%s\n' "$*" >>"${STUB_GH_READS:-/dev/null}"
if [[ ${STUB_GH_FAIL:-0} == 1 ]]; then echo "error connecting to api.github.com" >&2; exit 1; fi
case $2 in
  repos/soonlysoul/claude-plugins/contents/.claude-plugin/marketplace.json)
    jq -n --arg listed "${STUB_LISTED:-}" --arg d "${STUB_ENTRY_DESCRIPTION-$essai}" \
      '{name: "soon", description: "Plugins Claude Code de Soon.", owner: {name: "Soon"},
      plugins: ((["plugin-alpha", "plugin-beta"] | map({name: ., description: "Plugin \(.)."}))
        + ($listed | split(" ") | map(select(length > 0)) | map({name: ., description: $d}))
        | map({name, source: {source: "github", repo: "soonlysoul/\(.name)"}, description}))}' ;;
  repos/soonlysoul/claude-plugins/contents/README.md)
    {
      printf 'plugin-alpha\tPlugin plugin-alpha.\nplugin-beta\tPlugin plugin-beta.\n'
      for name in ${STUB_LISTED:-}; do printf '%s\t%s\n' "$name" "${STUB_README_DESCRIPTION-$essai}"; done
    } | market_readme | if [[ ${STUB_README_NO_INSTALL:-0} == 1 ]]; then grep -v "install plugin-essai"; else cat; fi ;;
  repos/soonlysoul/claude-plugins/branches/*)
    if [[ " ${STUB_BRANCHES:-} " == *" ${2##*/} "* ]]; then printf '{"name": "%s"}\n' "${2##*/}"
    else echo '{"message": "Branch not found", "status": "404"}'; echo "gh: Branch not found (HTTP 404)" >&2; exit 1; fi ;;
  repos/soonlysoul/claude-plugins/pulls\?*)
    if [[ -n ${STUB_PR:-} ]]; then printf '[{"number": 7, "html_url": "%s"}]\n' "$STUB_PR"; else echo '[]'; fi ;;
  repos/soonlysoul/*)
    if [[ " ${STUB_REPOS:-} " == *" ${2#repos/soonlysoul/} "* ]]; then
      jq -n --arg n "${2#repos/}" --arg d "${STUB_REPO_DESCRIPTION-$essai}" \
        '{full_name: $n, default_branch: "main", visibility: "public", description: $d}'
    else
      echo '{"message": "Not Found", "status": "404"}'
      echo "gh: Not Found (HTTP 404)" >&2
      exit 1
    fi ;;
  *) echo "gh stub: unexpected read: $*" >&2; exit 3 ;;
esac
EOF
cat >"$work/stub/git" <<EOF
#!/usr/bin/env bash
for arg in "\$@"; do
  if [[ \$arg == push ]]; then
    printf '%s\n' "\$*" >>"\${STUB_PUSH_LOG:-/dev/null}"
    echo "git stub: push refused" >&2
    exit 3
  fi
done
exec $(printf %q "$real_git") "\$@"
EOF
cat >"$work/stub/claude" <<EOF
#!/usr/bin/env bash
if [[ -n \${STUB_ALWAYS_ON:-} && " \$* " == *" plugin details "* ]]; then
  printf 'Projected token cost\n  Always-on:   ~%s tok   added to every session\n\n' "\$STUB_ALWAYS_ON"
  printf 'Per-component (rounded)\n  component  always-on  on-invoke\n  demo          ~%s       ~2k\n' "\$STUB_ALWAYS_ON"
  exit 0
fi
if [[ " \$* " == *" plugin tag "* ]]; then
  printf '%s\n' "\$*" >>"\${STUB_TAG_LOG:-/dev/null}"
  if [[ -n \${STUB_TAG_REFUSE:-} ]]; then printf '✘ %s\n' "\$STUB_TAG_REFUSE" >&2; exit 1; fi
fi
exec $(printf %q "$real_claude") "\$@"
EOF
chmod +x "$work/stub/gh" "$work/stub/git" "$work/stub/claude"
ln -s "$work/stub/git" "$work/stub/claude" "$work/stub-nogh/"
STUBPATH="$work/stub:$PATH"

# run_release <dir> [options...] [-- env assignments...]: pp.sh release through the stubs.
run_release() {
  local dir=$1
  local -a opts=()
  shift
  while [[ $# -gt 0 && $1 != -- ]]; do opts+=("$1"); shift; done
  [[ ${1:-} == -- ]] && shift
  PP_OUTPUT=$(env PATH="$STUBPATH" STUB_GH_LOG="$work/gh-gestures.log" STUB_GH_READS="$work/gh-reads.log" \
    STUB_PUSH_LOG="$work/push.log" STUB_TAG_LOG="$work/tag.log" "$@" "$BASH" "$PP" release "$dir" ${opts[@]+"${opts[@]}"} 2>&1)
  PP_STATUS=$?
}
expect_exit() {
  if [[ $PP_STATUS == "$2" ]]; then pass "$1"
  else fail "$1" "attendu exit $2, obtenu $PP_STATUS ; sortie : $(tail -n 12 <<<"$PP_OUTPUT" | tr '\n' '|' | head -c 600)"; fi
}
expect_line() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then pass "$1"
  else fail "$1" "motif absent : $2 ; sortie : $(tr '\n' '|' <<<"$PP_OUTPUT" | head -c 600)"; fi
}
refuse_line() {
  if grep -qE -- "$2" <<<"$PP_OUTPUT"; then fail "$1" "motif présent : $(grep -E -- "$2" <<<"$PP_OUTPUT" | head -n 1)"; else pass "$1"; fi
}
# tree_sum <dir>: fingerprint of every path and every file content under <dir>, .git included.
tree_sum() {
  (cd "$1" && find . -print0 | sort -z | xargs -0 -I{} sh -c 'printf "%s\n" "{}"; [ -f "{}" ] && sha256sum < "{}"' | sha256sum | cut -d' ' -f1)
}
# trial <dir>: true for the root of a repository of this test, under its throwaway folder.
trial() {
  [[ $1 == "$work"/* && $1 != *$'\n'* && -d $1 && $(git -C "$1" rev-parse --show-toplevel 2>/dev/null) == "$1" ]] && return 0
  fail "dépôt d'essai sous le dossier jetable" "refusé : « $1 »"
  return 1
}
commit() { trial "$1" && git -C "$1" add -A && git -C "$1" commit -qm "$2"; }
# demo_skill <plugin> <skill>: a skill whose header holds the structure rules of the model, named
# in the README; bare_skill, the same skill, the README left as it was.
demo_skill() {
  bare_skill "$@" || return 1
  printf '\n- Skill `%s`.\n' "$2" >>"$1/README.md"
}
bare_skill() {
  trial "$1" || return 1
  mkdir -p "$1/skills/$2"
  cat >"$1/skills/$2/SKILL.md" <<EOF
---
name: $2
description: "Give the codename of a project. Use when Soon asks for a codename; not for anything else. « nom de code d'Atlas »."
argument-hint: "[projet]"
when_to_use: "When a codename is asked."
---

# $2

Answer with the codename of the project.
EOF
}
# gestures: the commands of the listed gestures, one per line, in order.
gestures() { sed -n 's/^  [0-9]\{1,2\}\. \[\(local\|GitHub\)\] [^:]* : //p' <<<"$PP_OUTPUT"; }
# gesture_keys: one key per listed gesture, in order.
gesture_keys() {
  local command
  while IFS= read -r command; do
    case $command in
      *" release-write "*" --version "*) echo write ;;
      "git -C "*" commit -m "*" -- "*) echo commit ;;
      "claude plugin tag "*) echo tag ;;
      "gh repo create soonlysoul/$NAME --public --description "*) echo repo ;;
      "git -C "*" remote add origin https://github.com/soonlysoul/$NAME.git") echo origin ;;
      "git -C "*" push origin main") echo push-main ;;
      "git -C "*" push origin refs/tags/$NAME--v"*) echo push-tag ;;
      "gh repo edit soonlysoul/$NAME --description "*) echo describe ;;
      "gh repo clone soonlysoul/claude-plugins "*) echo clone ;;
      "git -C "*" switch -c add-$NAME") echo branch ;;
      "git -C "*" switch -c align-$NAME-"*) echo branch ;;
      *" marketplace-entry "*" --name $NAME --description "*" --update") echo entry-update ;;
      *" marketplace-entry "*" --name $NAME --description "*) echo entry ;;
      "git -C "*" commit -am "*) echo market-commit ;;
      "git -C "*" push origin add-$NAME" | "git -C "*" push origin align-$NAME-"*) echo push-branch ;;
      "gh pr create --repo soonlysoul/claude-plugins --base main --head add-$NAME "*) echo pr ;;
      "gh pr create --repo soonlysoul/claude-plugins --base main --head align-$NAME-"*) echo pr ;;
      *) echo "inconnu[$command]" ;;
    esac
  done < <(gestures) | paste -sd' ' -
}
# nothing_sent <label>: the gh and git push stubs logged no gesture.
nothing_sent() {
  [[ ! -s $work/gh-gestures.log ]] && pass "$1 : aucun geste gh" || fail "$1 : aucun geste gh" "$(head -n 3 "$work/gh-gestures.log")"
  [[ ! -s $work/push.log ]] && pass "$1 : aucun git push" || fail "$1 : aucun git push" "$(head -n 3 "$work/push.log")"
}

echo "# plugin d'essai"
if base=$(new_plugin "$work/base" "$NAME"); then pass "plugin d'essai créé par pp.sh create"; else fail "plugin d'essai créé par pp.sh create"; fi
demo_skill "$base" demo
commit "$base" "chore: charpente de $NAME"
# copy <scenario>: a clone of the test plugin, without the clone's origin.
copy() {
  git clone -q "$base" "$work/$1/$NAME" >/dev/null 2>&1 && git -C "$work/$1/$NAME" remote remove origin >/dev/null 2>&1 \
    || { fail "copie $1" "git clone a échoué"; return 1; }
  printf '%s' "$work/$1/$NAME"
}
# published <scenario>: a copy released as 0.1.0 by the local gestures, its origin the GitHub
# repository — rewritten to an empty local bare repository, so that nothing can leave the machine.
published() {
  local dir output
  dir=$(copy "$1") && trial "$dir" || return 1
  if ! output=$(PATH="$STUBPATH" bash "$PP" release-write "$dir" --version 0.1.0 2>&1); then
    fail "publication 0.1.0 de $1 : release-write" "${output:0:300}"
    return 1
  fi
  { git -C "$dir" commit -qm "chore(release): $NAME 0.1.0" -- .claude-plugin/plugin.json CHANGELOG.md \
    && git -C "$dir" tag -a "$NAME--v0.1.0" -m "$NAME 0.1.0" \
    && git init -q --bare "$work/$1/remotes/$NAME.git" \
    && git -C "$dir" config "url.$work/$1/remotes/.insteadOf" https://github.com/soonlysoul/ \
    && git -C "$dir" remote add origin "https://github.com/soonlysoul/$NAME.git"; } >/dev/null 2>&1 \
    || { fail "publication 0.1.0 de $1" "commit, étiquette ou origin"; return 1; }
  printf '%s' "$dir"
}


# refused <label> <dir> <exit> <pattern> [options... [-- env...]]
refused() {
  local label=$1 dir=$2 code=$3 pattern=$4 before
  shift 4
  before=$(tree_sum "$dir")
  run_release "$dir" "$@"
  if [[ $PP_STATUS == "$code" ]] && grep -qE -- "$pattern" <<<"$PP_OUTPUT"; then pass "$label : refusé, raison nommée"
  else fail "$label : refusé, raison nommée" "exit $PP_STATUS ; sortie : $(tail -n 8 <<<"$PP_OUTPUT" | tr '\n' '|' | head -c 500)"; fi
  [[ $(tree_sum "$dir") == "$before" ]] && pass "$label : plugin identique" || fail "$label : plugin identique"
}

# describe <dir> <jq filter>: plugin.json rewritten by the filter, then committed.
describe() {
  trial "$1" && jq "$2" "$1/.claude-plugin/plugin.json" >"$1/manifest.tmp" && mv "$1/manifest.tmp" "$1/.claude-plugin/plugin.json"
  commit "$1" "chore: description retouchée"
}
