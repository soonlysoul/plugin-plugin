#!/usr/bin/env bash
# plugin-plugin's deterministic tool: what a skill must not leave to judgment. No session,
# no quota; `claude` is called only for local subcommands (--version, plugin validate,
# plugin init in a throwaway home).
# Usage: pp.sh <command> [options]
#   reaudit [--facts FILE] [--snapshots DIR] [--probes DIR]
#   snapshot --out FILE
#   diff-snapshots OLD.json NEW.json
#   init-state DIR
#   check-name NAME
#   check PLUGIN
#   inventory [PLUGINS-DIR]
#   check-triggers PLUGIN SKILL
#   cost PLUGIN
#   economy PLUGIN
#   delegate DIR --question Q --choice C --reason R
#   approve DOC --quote MESSAGE
#   fiche-init DIR [--mini]
#   fiche-add DIR --kind skill|hook|agent|script|mcp --name NAME
#   fiche-check DIR
#   status DOC
#   create DIR --name NAME --description TEXT [--hypotheses]
#   rebuild ORIGINAL DIR
#   checkpoint DIR start --skill S --steps "a|b" [--restart] | done N --command C --exit E [--test T] | block REASON
#   resume DIR
#   check-skill SKILL.md
#   check-agent agents/NAME.md
#   check-evals PLUGIN SKILL
#   eval-plan PLUGIN SKILL [--max-cost USD] [--keep-temp] [--one-arm]
#   eval-run PLUGIN SKILL --quote MESSAGE [--max-cost USD] [--keep-temp] [--one-arm]
#   eval-verdict PLUGIN SKILL aggregate-result.json
#   add-hook PLUGIN --name N --event E [--matcher M] --mode fail-open|fail-closed [--timeout S] [--dry-run]
#   add-agent PLUGIN --name N --tools T --model M [--writes D,…] [--bash C,…] [--test-only]
#   add-mcp PLUGIN --name N (--launcher scripts/S.sh [--args A,…] [--env VAR,…] | --url U [--header K=V]…) [--test-only]
#   out-of-scope KIND
#   release PLUGIN [--bump patch|minor|major]
#   release-write PLUGIN --version X.Y.Z [--date YYYY-MM-DD]
#   marketplace-entry MARKETPLACE-CLONE --name N --description TEXT
#   publish PLUGIN [--bump patch|minor|major] [--run N]
#   mount PLUGIN --host HOST-REPO [--path PATH] [--run]
# Exit codes: 0 done, 1 refused, bad usage or unreadable input, 2 a prerequisite is missing.
set -uo pipefail

PP_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
FACTS_DIR="$PP_ROOT/scripts/facts"
# shellcheck source=lib/doc-status.sh
source "$PP_ROOT/scripts/lib/doc-status.sh"
# shellcheck source=../tests/headers.sh
source "$PP_ROOT/tests/headers.sh"
# shellcheck source=../tests/mcp.sh
source "$PP_ROOT/tests/mcp.sh"
# shellcheck source=lib/check.sh
source "$PP_ROOT/scripts/lib/check.sh"
# shellcheck source=lib/consent.sh
source "$PP_ROOT/scripts/lib/consent.sh"
# Account, marketplace and its catalogue repository: written in hard, as the PRD says.
OWNER=soonlysoul
MARKETPLACE=soon
MARKETPLACE_REPO=soonlysoul/claude-plugins
# The only messages that approve a document, once lowercased and stripped of final punctuation.
APPROVALS=("oui" "je valide" "validé" "j'approuve" "je l'approuve" "approuvé" "c'est validé")
# plugin init scaffolds every component kind the platform knows; its output is the format probe.
PROBE_NAME=sonde-formats
PROBE_COMPONENTS=(skills agents hooks mcp lsp output-style channel)

die() { printf '%s\n' "$1" >&2; exit "${2:-1}"; }
need() { command -v "$1" >/dev/null 2>&1 || die "bloqué : $1 introuvable dans le PATH." 2; }

# version_lt <a> <b>: true when version a is strictly older than b (x.y.z).
version_lt() {
  [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n 1) == "$1" ]]
}

installed_version() {
  claude --version 2>/dev/null | grep -oE '^[0-9]+\.[0-9]+\.[0-9]+' | head -n 1
}

# snapshot_to <file>: plugin init in a throwaway HOME and CLAUDE_CONFIG_DIR, never ~/.claude,
# with a placeholder e-mail, stored as one JSON object {relative path: content}.
snapshot_to() {
  local out=$1 tmp root file rel json
  tmp=$(mktemp -d)
  (cd "$tmp" && HOME="$tmp" CLAUDE_CONFIG_DIR="$tmp/.claude" claude plugin init "$PROBE_NAME" \
    --with "${PROBE_COMPONENTS[@]}" --author Soon --author-email sonde@example.invalid \
    --description "Sonde de formats" </dev/null >/dev/null 2>&1)
  root="$tmp/.claude/skills/$PROBE_NAME"
  if [[ ! -d $root ]]; then
    rm -rf "$tmp"
    die "échec : claude plugin init n'a rien produit sous un HOME jetable." 1
  fi
  json='{}'
  while IFS= read -r -d '' file; do
    rel=${file#"$root"/}
    json=$(jq --arg path "$rel" --rawfile content "$file" '. + {($path): $content}' <<<"$json")
  done < <(find "$root" -type f -print0 | sort -z)
  rm -rf "$tmp"
  jq -S . <<<"$json" >"$out"
}

# print_diff <old.json> <new.json> [label]: the files added, removed or modified.
print_diff() {
  local changes count
  changes=$(jq -rn --slurpfile a "$1" --slurpfile b "$2" '
    ($a[0]) as $old | ($b[0]) as $new
    | ([$old, $new] | map(keys) | add | unique)[] as $k
    | if ($old | has($k)) and ($new | has($k) | not) then "\($k) (retiré)"
      elif ($new | has($k)) and ($old | has($k) | not) then "\($k) (ajouté)"
      elif $old[$k] != $new[$k] then "\($k) (modifié)"
      else empty end')
  count=$(grep -c . <<<"$changes")
  printf 'formats changés : %d%s\n' "$count" "${3:+ ($3)}"
  [[ -z $changes ]] || sed 's/^/  - /' <<<"$changes"
}

cmd_snapshot() {
  local out=""
  while [[ $# -gt 0 ]]; do
    case $1 in
      --out) out=${2:-}; shift 2 ;;
      *) die "usage : pp.sh snapshot --out FICHIER" ;;
    esac
  done
  [[ -n $out ]] || die "usage : pp.sh snapshot --out FICHIER"
  need jq
  need claude
  snapshot_to "$out"
  printf 'instantané écrit : %s\n' "$out"
}

cmd_diff_snapshots() {
  [[ $# == 2 ]] || die "usage : pp.sh diff-snapshots ANCIEN.json NOUVEAU.json"
  need jq
  local file
  for file in "$1" "$2"; do
    jq -e 'type == "object"' "$file" >/dev/null 2>&1 || die "instantané illisible : $file"
  done
  print_diff "$1" "$2"
}

cmd_reaudit() {
  local facts="$FACTS_DIR/facts.json" snapshots="$FACTS_DIR/snapshots" probes="$FACTS_DIR/probes"
  while [[ $# -gt 0 ]]; do
    case $1 in
      --facts) facts=${2:-}; shift 2 ;;
      --snapshots) snapshots=${2:-}; shift 2 ;;
      --probes) probes=${2:-}; shift 2 ;;
      *) die "usage : pp.sh reaudit [--facts FICHIER] [--snapshots DOSSIER] [--probes DOSSIER]" ;;
    esac
  done
  need jq
  jq -e 'type == "array"' "$facts" >/dev/null 2>&1 || die "base de faits illisible : $facts"
  need claude

  local installed latest stale count pending
  installed=$(installed_version)
  [[ -n $installed ]] || die "échec : version de Claude Code illisible (claude --version)."
  latest=$(jq -r '[.[] | select(.status != "à vérifier") | .claude_version] | unique | .[]' "$facts" | sort -V | tail -n 1)
  printf 'Claude Code installé : %s\n' "$installed"
  printf 'dernière version mesurée dans la base : %s\n' "${latest:-aucune}"

  # Facts measured on an older version than the installed one.
  stale=$(jq -r '.[] | select(.status != "à vérifier") | [.claude_version, .id, .status, .statement, .recheck] | @tsv' "$facts" |
    while IFS=$'\t' read -r version id status statement recheck; do
      version_lt "$version" "$installed" && printf '  - %s (%s, %s) : %s — revérifier : %s\n' "$id" "$version" "$status" "$statement" "$recheck"
    done)
  count=$(grep -c . <<<"$stale")

  # Formats: the newest stored snapshot not newer than the installed version.
  local reference="" version tmp formats
  shopt -s nullglob
  for file in "$snapshots"/*.json; do
    version=${file##*/}
    version=${version%.json}
    version_lt "$installed" "$version" && continue
    if [[ -z $reference ]] || version_lt "$reference" "$version"; then reference=$version; fi
  done
  shopt -u nullglob
  if [[ -z $reference ]]; then
    formats="formats changés : bloqué, aucun instantané de référence dans $snapshots"
  elif [[ $reference == "$installed" ]]; then
    formats="formats changés : 0"
  else
    tmp=$(mktemp)
    snapshot_to "$tmp"
    formats=$(print_diff "$snapshots/$reference.json" "$tmp" "instantané $reference → $installed")
    rm -f "$tmp"
  fi

  if ((count == 0)) && [[ $formats == "formats changés : 0" ]]; then
    printf 'rien à revérifier depuis la version %s\n' "$installed"
  fi
  printf 'faits à revérifier : %d\n' "$count"
  [[ -z $stale ]] || printf '%s\n' "$stale"
  printf '%s\n' "$formats"

  # Probes: strict validation on an example. When it contradicts the fact, validation wins.
  local contradicted="" id example target expect verdict
  while IFS=$'\t' read -r id example target expect; do
    [[ -n $id ]] || continue
    if (cd "$probes/$example" 2>/dev/null && claude plugin validate "$target" --strict >/dev/null 2>&1); then
      verdict=pass
    else
      verdict=fail
    fi
    if [[ $verdict != "$expect" ]]; then
      contradicted+="  - $id : la validation stricte $([[ $verdict == pass ]] && echo réussit || echo échoue) sur $example/$target, le fait attend $([[ $expect == pass ]] && echo une réussite || echo un échec)"$'\n'
    fi
  done < <(jq -r '.[] | select(has("probe")) | [.id, .probe.example, .probe.target, .probe.expect] | @tsv' "$facts")
  printf "faits à corriger (la validation stricte l'emporte) : %d\n" "$(grep -c . <<<"$contradicted")"
  printf '%s' "$contradicted"

  pending=$(jq '[.[] | select(.status == "à vérifier")] | length' "$facts")
  printf 'à vérifier, jamais tranchés : %d\n' "$pending"
}

# State of a managed project: .plugin-plugin/ beside docs/, never in the installed plugin.
cmd_init_state() {
  [[ $# == 1 && -n $1 ]] || die "usage : pp.sh init-state DOSSIER"
  # A plugin framed for the first time has no folder yet: created, one level only.
  if [[ ! -d $1 ]]; then
    [[ -d $(dirname -- "$1") ]] || die "refusé : le dossier parent $(dirname -- "$1") n'existe pas."
    mkdir -- "$1" || die "échec : impossible de créer $1"
  fi
  local state="$1/.plugin-plugin"
  mkdir -p "$state" || die "échec : impossible de créer $state"
  [[ -e $state/approvals.log ]] || : >"$state/approvals.log"
  [[ -e $state/decisions.md ]] || printf '# Décisions déléguées\n\n' >"$state/decisions.md"
  printf 'état du projet : %s\n' "$state"
}

# name_error <name>: the refusal naming the rule of the model the name breaks; empty if none.
name_error() {
  local name=$1 rule="règle : plugin-<domaine>, en minuscules, chiffres et tirets"
  if [[ $name =~ [A-Z] ]]; then echo "refusé : « $name » contient des majuscules ; $rule."
  elif [[ $name == *_* ]]; then echo "refusé : « $name » contient des soulignés ; $rule."
  elif [[ $name =~ [^a-z0-9-] ]]; then echo "refusé : « $name » contient un caractère hors kebab-case ; $rule."
  elif [[ $name != plugin-* ]]; then echo "refusé : « $name » n'a pas le préfixe plugin- ; $rule."
  elif [[ $name == plugin- ]]; then echo "refusé : « $name » a un domaine vide ; $rule."
  elif [[ ! $name =~ ^plugin-[a-z0-9]+(-[a-z0-9]+)*$ ]]; then echo "refusé : « $name » n'est pas en kebab-case ; $rule."
  fi
}

cmd_check_name() {
  [[ $# == 1 ]] || die "usage : pp.sh check-name NOM"
  local error
  error=$(name_error "$1")
  [[ -z $error ]] || die "$error"
  printf 'accepté : « %s » suit plugin-<domaine>.\n' "$1"
}

# check <plugin>: its gaps to the model, one per line, without changing a file.
cmd_check() {
  [[ $# == 1 ]] || die "usage : pp.sh check PLUGIN"
  need jq
  [[ -f $1/.claude-plugin/plugin.json ]] || die "refusé : $1 n'est pas un plugin (.claude-plugin/plugin.json absent) ; rien à vérifier."
  local gaps count
  gaps=$(check_gaps "$1")
  count=$(grep -c . <<<"$gaps")
  printf 'check : %s (%s)\n' "$(jq -r '.name // "?" | tostring' "$1/.claude-plugin/plugin.json" 2>/dev/null)" "$1"
  if ((count == 0)); then
    printf 'écarts : 0 — au modèle de plugin-plugin (docs/MODEL.md)\n'
  else
    printf 'écarts : %d\n' "$count"
    sed 's/^/- /' <<<"$gaps"
  fi
  printf 'aucun fichier modifié.\n'
  ((count == 0)) || exit 1
}

# require_model <plugin>: the add-* commands write only into a plugin at the model; out of it, its
# own suite would not cover what they add.
require_model() {
  local gaps
  gaps=$(check_gaps "$1")
  [[ -z $gaps ]] || die "refusé : $1 n'est pas au modèle (écarts : $(grep -c . <<<"$gaps"), dont « $(head -n 1 <<<"$gaps") ») ; pp.sh check $1 les liste. plugin-plugin n'y ajoute rien tant qu'il n'est pas au modèle."
}

cmd_delegate() {
  local dir=${1:-} question="" choice="" reason=""
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --question) question=${2:-}; shift 2 ;;
      --choice) choice=${2:-}; shift 2 ;;
      --reason) reason=${2:-}; shift 2 ;;
      *) shift ;;
    esac
  done
  [[ -n $dir && -n $question && -n $choice && -n $reason ]] \
    || die "usage : pp.sh delegate DOSSIER --question Q --choice CHOIX --reason RAISON"
  [[ -d $dir/.plugin-plugin ]] || die "refusé : $dir n'est pas un projet géré (pp.sh init-state d'abord)."
  printf -- '- %s — %s → %s. Raison : %s. Décision déléguée, révisable.\n' \
    "$(date +%F)" "$question" "$choice" "$reason" >>"$dir/.plugin-plugin/decisions.md"
  printf 'décision consignée : %s → %s\n' "$question" "$choice"
}

# managed_root <doc>: the project root of docs/NAME.md when .plugin-plugin/ sits beside docs/.
managed_root() {
  local docs
  docs=$(cd "$(dirname "$1")" 2>/dev/null && pwd) || return 1
  [[ ${docs##*/} == docs && -d ${docs%/*}/.plugin-plugin ]] || return 1
  printf '%s' "${docs%/*}"
}

cmd_approve() {
  local doc=${1:-} quote="" given=0 root status normalized allowed date
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --quote) quote=${2:-}; given=1; shift 2 ;;
      *) shift ;;
    esac
  done
  [[ -f $doc && $given == 1 ]] || die "usage : pp.sh approve DOCUMENT --quote MESSAGE"
  root=$(managed_root "$doc") || die "refusé : $doc n'est pas un document de docs/ d'un projet géré."
  status=$(doc_status "$doc")
  [[ -n $status ]] || die "refusé : $doc n'a pas de ligne « **Statut : … ** »."
  quote=$(tr '\t\n' '  ' <<<"$quote" | sed -E 's/^ +//; s/ +$//')
  normalized=$(tr '[:upper:]' '[:lower:]' <<<"$quote" | sed -E "s/’/'/g; s/[ .!]+$//")
  for allowed in "${APPROVALS[@]}"; do
    [[ $normalized == "$allowed" ]] || continue
    date=$(date +%F)
    doc_set_status "$doc" "**Statut : APPROUVÉ** le $date (« $quote »)." || die "échec : statut non écrit dans $doc"
    printf '%s\tdocs/%s\t%s\t%s\n' "$date" "${doc##*/}" "$(doc_fingerprint "$doc")" "$quote" >>"$root/.plugin-plugin/approvals.log"
    printf 'approuvé : docs/%s, le %s (« %s »)\n' "${doc##*/}" "$date" "$quote"
    return 0
  done
  die "refusé : « $quote » n'est pas une approbation explicite ; statut inchangé ($status)."
}

# The fiche, docs/FICHE.md: the plugin on one page, written once on disk by fiche-init and filled
# line by line during the interview, each line « - key : [source] value », « … » while it has still
# to be asked. One approval, by approve; approved, it stands for the PRD and the architecture
# (docs/MODEL.md, R5). Its section Suivi stays out of its fingerprint (doc_fingerprint).
FICHE_SOURCES='^\[(dit|ajouté|hypothèse)\] +[^[:space:]]'
FICHE_KINDS=" skill hook agent script mcp "
FICHE_PLUGIN_KEYS=("besoin" "pour qui" "hors périmètre" "critères de succès" "nom" "langue des identifiants" "évaluations payantes")
FICHE_MINI_KEYS=("plugin" "hors périmètre" "évaluations payantes")

# fiche_keys <kind>: the fixed lines of a component of that kind, one per line.
fiche_keys() {
  case $1 in
    skill) printf '%s\n' "usage" "phrases qui le déclenchent" "phrases voisines qui ne le déclenchent pas" "frontière" "Bash" ;;
    hook) printf '%s\n' "événement" "outils" "mode" "contexte" "exemple attrapé" "exemple ignoré" "portée" ;;
    agent) printf '%s\n' "rôle" "modèle" "outils" "dossiers d'écriture" ;;
    script) printf '%s\n' "rôle" "appelé par" ;;
    mcp) printf '%s\n' "serveur" "lancement" ;;
  esac
}

cmd_fiche_init() {
  local dir=${1:-} mini=0 fiche name="" key
  shift || true
  [[ ${1:-} == --mini ]] && mini=1
  [[ -n $dir ]] || die "usage : pp.sh fiche-init DOSSIER [--mini]"
  fiche="$dir/docs/FICHE.md"
  [[ ! -e $fiche ]] || die "refusé : $fiche existe déjà : la fiche est le point de reprise, écrite une fois ; pp.sh fiche-check $dir dit ce qui reste à demander."
  if ((mini)); then
    need jq
    name=$(jq -r '.name // empty | strings' "$dir/.claude-plugin/plugin.json" 2>/dev/null)
    [[ -n $name ]] || die "refusé : $dir n'est pas un plugin (.claude-plugin/plugin.json sans nom) ; une mini-fiche ajoute un composant à un plugin existant."
  fi
  cmd_init_state "$dir" >/dev/null
  mkdir -p "$dir/docs" || die "échec : impossible de créer $dir/docs"
  {
    printf '# Fiche%s\n\n**Statut : BROUILLON**\n\n' "${name:+ — ajout à $name}"
    printf "Écrite une fois, complétée ligne à ligne pendant l'interview. Chaque ligne porte sa source : "
    printf "\`[dit]\` Soon l'a dit, \`[ajouté]\` Claude l'a proposé, \`[hypothèse]\` choisi sans Soon "
    printf "(\`pp.sh delegate\`), révisable. \`…\` : encore à demander (\`pp.sh fiche-check\`). Un seul accord, "
    printf "\`pp.sh approve docs/FICHE.md\` ; approuvée, la fiche tient lieu de PRD et d'architecture "
    printf "(docs/MODEL.md, R5). Le suivi reste hors de son empreinte.\n\n"
    printf '## Plugin\n\n'
    if ((mini)); then
      printf -- '- plugin : [ajouté] %s, existant (lu dans .claude-plugin/plugin.json)\n' "$name"
      for key in "${FICHE_MINI_KEYS[@]:1}"; do printf -- '- %s : …\n' "$key"; done
    else
      for key in "${FICHE_PLUGIN_KEYS[@]}"; do printf -- '- %s : …\n' "$key"; done
    fi
    printf '\n## Composants\n\n## Commits prévus\n\n'
    ((mini)) || printf -- '- 0. charpente : `feat: charpente du plugin`\n'
    printf '\n## Suivi\n\n- blocages : aucun\n'
  } >"$fiche"
  printf 'fiche : %s\n' "$fiche"
}

cmd_fiche_add() {
  local dir=${1:-} kind="" name="" fiche number status section
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --kind) kind=${2:-}; shift 2 ;;
      --name) name=${2:-}; shift 2 ;;
      *) shift ;;
    esac
  done
  [[ -n $dir && -n $kind && -n $name ]] || die "usage : pp.sh fiche-add DOSSIER --kind skill|hook|agent|script|mcp --name NOM"
  fiche="$dir/docs/FICHE.md"
  [[ -f $fiche ]] || die "refusé : $fiche absent ; pp.sh fiche-init $dir d'abord."
  [[ $FICHE_KINDS == *" $kind "* ]] || die "refusé : sorte « $kind » inconnue ; connues :$FICHE_KINDS."
  [[ $name =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "refusé : « $name » n'est pas en kebab-case."
  grep -qE "^### [0-9]+\. [a-z]+ $name\$" "$fiche" && die "refusé : la fiche a déjà un composant « $name »."
  number=$(($(grep -cE '^### [0-9]+\. ' "$fiche") + 1))
  section=$(
    printf '### %d. %s %s\n\n' "$number" "$kind" "$name"
    fiche_keys "$kind" | sed 's/^/- /; s/$/ : …/'
  )
  # A script before its caller: the order of the sections is the order of the chain.
  # The commit line goes after the last one: the blank lines of the section are held until then.
  SECTION=$section COMMIT="- $number. $kind $name : \`feat($kind): $name\`" awk '
    /^## Commits prévus$/ { print ENVIRON["SECTION"]; print ""; print; in_commits = 1; next }
    in_commits && /^## / { if (!items) print ""; print ENVIRON["COMMIT"]; print ""; in_commits = 0; print; next }
    in_commits && $0 == "" { held++; next }
    in_commits { for (; held > 0; held--) print ""; print; items = 1; next }
    { print }' "$fiche" | cat -s >"$fiche.tmp" || die "échec : $fiche non écrit"
  mv "$fiche.tmp" "$fiche" || die "échec : $fiche non écrit"
  status=$(doc_status "$fiche")
  if [[ $status == APPROUVÉ || $status == REVUE ]]; then
    doc_set_status "$fiche" "**Statut : REVUE** — composant $name ajouté le $(date +%F) : à réapprouver."
    printf 'fiche approuvée modifiée : statut REVUE, à réapprouver (un « Oui » sur la fiche).\n'
  fi
  printf 'composant ajouté : %d. %s %s\n' "$number" "$kind" "$name"
}

# fiche_value <line>: the value of « - key : value ».
fiche_value() { printf '%s' "${1#* : }"; }
# fiche_word <value>: its first word once its source is stripped.
fiche_word() {
  local v=${1#\[*\] }
  v=${v%%[ ,;]*}
  printf '%s' "$v"
}

# fiche_gaps <fiche>: what is missing, one line each; nothing when the fiche is complete.
fiche_gaps() {
  local fiche=$1 line key value kind="" name="" mini=0 components=0 expected section="" scope rc
  local phrases=0 evals="" cap=""
  local -a want=() seen=()
  local -A got=()
  grep -qE '^- plugin : ' "$fiche" && mini=1
  # gaps_section: the lines of the section just read that its kind expects and that are absent.
  gaps_section() {
    local k
    for k in "${want[@]}"; do
      [[ -n ${got[$k]+set} ]] || echo "ligne absente : ${section:+$section — }$k"
    done
    if [[ $kind == hook && -n ${got[événement]-} && -n ${got[mode]-} ]]; then
      local event mode matcher out
      event=$(fiche_word "${got[événement]}") mode=$(fiche_word "${got[mode]}") matcher=$(fiche_word "${got[outils]-}")
      [[ $matcher == aucun || $matcher == - ]] && matcher=""
      out=$("$BASH" "$PP_ROOT/scripts/pp.sh" add-hook "${fiche%/docs/FICHE.md}" --name "$name" --event "$event" \
        ${matcher:+--matcher "$matcher"} --mode "$mode" --dry-run 2>&1)
      rc=$?
      if ((rc != 0)); then
        echo "$section : $out"
      else
        scope="[ajouté] $(tr '\n' ' ' <<<"$out" | sed 's/ $//')"
        if [[ ${got[portée]-} != "${scope#\[ajouté\] }" ]]; then
          echo "$section — portée à écrire, le texte de add-hook --dry-run : - portée : $scope"
        fi
      fi
    fi
  }
  if ((mini)); then want=("${FICHE_MINI_KEYS[@]}"); else want=("${FICHE_PLUGIN_KEYS[@]}"); fi
  while IFS= read -r line; do
    case $line in
      "## Composants" | "## Commits prévus" | "## Suivi")
        gaps_section
        want=() kind="" section="" got=()
        ;;
      "### "[0-9]*". "*)
        gaps_section
        line=${line#\#\#\# }
        section=$line kind=${line#*. } name=${kind#* } kind=${kind%% *} got=()
        components=$((components + 1))
        mapfile -t want < <(fiche_keys "$kind")
        ;;
      "- "*" : "*)
        ((${#want[@]})) || continue
        key=${line#- } key=${key%% : *} value=$(fiche_value "$line")
        if [[ $value == … ]]; then
          echo "à demander : ${section:+$section — }$key"
          [[ -n $section || $key != "évaluations payantes" ]] || evals=ask
          got[$key]=""
          continue
        fi
        if ! [[ $value =~ $FICHE_SOURCES ]]; then
          echo "sans source : ${section:+$section — }$key (« ${value:0:60} ») : [dit], [ajouté] ou [hypothèse] en tête"
          got[$key]=""
          continue
        fi
        got[$key]=${value#\[*\] }
        # One eval case per phrase quoted « … » in a skill's two phrase lines (new, step 1, 7).
        case "$kind|$key" in
          "skill|phrases qui le déclenchent" | "skill|phrases voisines qui ne le déclenchent pas")
            phrases=$((phrases + $(grep -o '«' <<<"$value" | wc -l))) ;;
        esac
        case "$section|$key" in
          "|nom")
            local error
            error=$(name_error "$(fiche_word "$value")")
            [[ -z $error ]] || echo "nom : ${error#refusé : }"
            ;;
          "|évaluations payantes")
            case $(fiche_word "$value") in
              Non | non) ;;
              Oui | oui)
                if [[ $value =~ plafond[^0-9]*([0-9]+([.,][0-9]+)?) ]]; then
                  evals=oui cap=${BASH_REMATCH[1]}
                else
                  echo "évaluations payantes : « Oui » sans plafond ; sessions, fourchette, plafond en USD et compte attendus"
                fi
                ;;
              *) echo "évaluations payantes : « Non » ou « Oui » en tête, attendu" ;;
            esac
            ;;
        esac
        ;;
    esac
  done < <(sed -n '/^## Plugin$/,$p' "$fiche")
  # The cost of the suite, at the rate of eval-plan: three runs a case, the green pass at two arms,
  # the red one at one. Asked, the estimate is given; a cap under the green pass's low estimate can
  # pay for none of it.
  if ((phrases > 0)) && [[ -n $evals ]]; then
    local green=$((phrases * 6)) all=$((phrases * 9)) estimate
    estimate="$phrases cas, un par phrase citée, × 3 exécutions : passe verte à 2 bras, $green sessions, $(usd "$(LC_ALL=C awk -v s="$green" -v c="$COST_LOW" 'BEGIN { print s * c }')") à $(usd "$(LC_ALL=C awk -v s="$green" -v c="$COST_HIGH" 'BEGIN { print s * c }')") USD ; avec la passe rouge à 1 bras, $all sessions, $(usd "$(LC_ALL=C awk -v s="$all" -v c="$COST_LOW" 'BEGIN { print s * c }')") à $(usd "$(LC_ALL=C awk -v s="$all" -v c="$COST_HIGH" 'BEGIN { print s * c }')") USD (tarif d'eval-plan, $(usd "$COST_LOW") à $(usd "$COST_HIGH") USD par session)"
    if [[ $evals == ask ]]; then
      echo "évaluations payantes — estimation, si « Oui » : $estimate"
    elif LC_ALL=C awk -v c="${cap/,/.}" -v s="$green" -v l="$COST_LOW" 'BEGIN { exit !(c < s * l) }'; then
      echo "évaluations payantes : plafond $cap USD sous la passe verte, qui n'en paierait rien : $estimate"
    fi
  fi
  ((mini || components > 0)) || echo "aucun composant : l'interview en propose au moins un (pp.sh fiche-add)"
  ((!mini || components > 0)) || echo "aucun composant : la mini-fiche porte celui qu'on ajoute (pp.sh fiche-add)"
}

cmd_fiche_check() {
  local dir=${1:-} fiche gaps
  [[ -n $dir ]] || die "usage : pp.sh fiche-check DOSSIER"
  fiche="$dir/docs/FICHE.md"
  [[ -f $fiche ]] || die "refusé : $fiche absent ; pp.sh fiche-init $dir d'abord."
  gaps=$(fiche_gaps "$fiche")
  printf 'statut : %s\n' "$(doc_status "$fiche")"
  if [[ -z $gaps ]]; then
    printf 'fiche : complète\n'
    return 0
  fi
  printf 'fiche : incomplète, %d lignes\n' "$(grep -c . <<<"$gaps")"
  printf '%s\n' "$gaps"
  exit 1
}

# fiche_block <fiche> <reason>: the blocker noted in the section Suivi, out of the fingerprint.
fiche_block() {
  LINE="- blocage : $(date +%FT%H:%M%:z) — $2" awk '
    /^## Suivi$/ { s = 1; print; next }
    s && /^## / { print ENVIRON["LINE"]; print ""; s = 0; done = 1 }
    s && $0 == "- blocages : aucun" { next }
    { print }
    END { if (s && !done) print ENVIRON["LINE"] }' "$1" | cat -s >"$1.tmp" && mv "$1.tmp" "$1"
}

# name_taken <name>: where the name is already taken, read on GitHub, never in the local copy
# of the marketplace. Exits 2 when GitHub cannot be read.
name_taken() {
  local name=$1 names output
  need gh
  names=$(gh api "repos/$MARKETPLACE_REPO/contents/.claude-plugin/marketplace.json" \
    -H "Accept: application/vnd.github.raw+json" 2>&1 | jq -r '.plugins[].name' 2>/dev/null) \
    || die "bloqué : GitHub illisible (gh api repos/$MARKETPLACE_REPO/contents/.claude-plugin/marketplace.json) ; rien n'a été modifié." 2
  if grep -qxF "$name" <<<"$names"; then
    echo "refusé : « $name » est déjà dans la marketplace $MARKETPLACE ($MARKETPLACE_REPO) ; rien n'a été modifié."
    return 0
  fi
  if output=$(gh api "repos/$OWNER/$name" 2>&1); then
    echo "refusé : le dépôt $OWNER/$name existe déjà sur GitHub ; rien n'a été modifié."
  elif [[ $output != *"HTTP 404"* ]]; then
    die "bloqué : GitHub illisible (gh api repos/$OWNER/$name) : ${output:0:200} ; rien n'a été modifié." 2
  fi
}

# framing_error <dir> [hypotheses]: why <dir> is not an approved framing alone; empty if it is.
# The framing is a fiche, docs/FICHE.md, complete and approved — or, with hypotheses (1), complete
# and not approved: generated without Soon, nothing committed —, or else docs/PRD.md and
# docs/ARCHITECTURE.md, approved. Claude Code's local settings may sit beside it
# (.claude/settings.local.json, the plugins enabled for this folder): the scaffolding never writes
# there, and its .gitignore keeps them out of git.
framing_error() {
  local dir=$1 hypotheses=${2:-0} extra doc status gaps fiche="$1/docs/FICHE.md"
  if [[ ! -d $dir ]]; then
    echo "refusé : cadrage non approuvé : $dir n'existe pas (une fiche d'abord, /plugin-plugin:new) ; rien n'a été modifié."
    return
  fi
  extra=$(cd "$dir" && find . -mindepth 1 -path ./.plugin-plugin -prune -o -print |
    grep -vxE '\./docs|\./docs/FICHE\.md|\./docs/PRD\.md|\./docs/ARCHITECTURE\.md|\./\.claude|\./\.claude/settings\.local\.json' |
    sed 's|^\./||' | sort | tr '\n' ' ')
  if [[ -n $extra ]]; then
    echo "refusé : $dir contient des fichiers hors cadrage : ${extra% } ; rien n'a été modifié."
    return
  fi
  if [[ -f $fiche ]]; then
    if grep -qE '^- plugin : ' "$fiche"; then
      echo "refusé : docs/FICHE.md est une mini-fiche, qui ajoute un composant à un plugin existant ; create part d'une fiche de plugin ; rien n'a été modifié."
      return
    fi
    gaps=$(fiche_gaps "$fiche")
    if [[ -n $gaps ]]; then
      echo "refusé : fiche incomplète, $(grep -c . <<<"$gaps") lignes, dont « $(head -n 1 <<<"$gaps") » (pp.sh fiche-check) ; rien n'a été modifié."
      return
    fi
    status=$(doc_status "$fiche")
    if [[ $status == APPROUVÉ ]]; then
      [[ $(doc_fingerprint "$fiche") == "$(approved_fingerprint "$dir" docs/FICHE.md)" ]] \
        || echo "refusé : fiche non approuvée : docs/FICHE.md (APPROUVÉ sans trace au journal des accords) ; rien n'a été modifié."
    elif ((!hypotheses)); then
      echo "refusé : fiche non approuvée : docs/FICHE.md (${status:-sans statut}) ; pp.sh approve docs/FICHE.md après le « Oui » de Soon, ou --hypotheses sans lui ; rien n'a été modifié."
    fi
    return
  fi
  for doc in PRD ARCHITECTURE; do
    if [[ ! -f $dir/docs/$doc.md ]]; then
      echo "refusé : cadrage non approuvé : docs/$doc.md absent ; rien n'a été modifié."
      return
    fi
    status=$(doc_status "$dir/docs/$doc.md")
    if [[ $status != APPROUVÉ ]]; then
      echo "refusé : cadrage non approuvé : docs/$doc.md (${status:-sans statut}) ; rien n'a été modifié."
      return
    fi
    if [[ $(doc_fingerprint "$dir/docs/$doc.md") != "$(approved_fingerprint "$dir" "docs/$doc.md")" ]]; then
      echo "refusé : cadrage non approuvé : docs/$doc.md (APPROUVÉ sans trace au journal des accords) ; rien n'a été modifié."
      return
    fi
  done
}

# render <scaffold file> <destination>: the file with __NAME__, __DESCRIPTION__, __DATE__ set.
render() {
  local content
  content=$(<"$1")
  # Quoted replacements: from bash 5.2, an unquoted & stands for the matched text.
  content=${content//__NAME__/"$NAME"}
  content=${content//__DESCRIPTION__/"$DESCRIPTION"}
  content=${content//__DATE__/"$TODAY"}
  mkdir -p "$(dirname "$2")"
  printf '%s\n' "$content" >"$2"
}

# scaffold <dir>: the scaffolding of a plugin of the model, from NAME and DESCRIPTION — VERSION
# (0.1.0 by default), KEYWORDS, a JSON array, and the marketplace's MARKET_DESCRIPTION and
# ENTRY_DESCRIPTION, when a rebuild carries them: manifests, root files, documents to fill, and
# plugin-plugin's own harness, so that both suites behave the same way; docs/QUESTIONS.md as is.
scaffold() {
  local dir=$1 file scaffold="$PP_ROOT/scripts/scaffold" repository="https://github.com/$OWNER/$NAME"
  TODAY=$(date +%F)
  mkdir -p "$dir/.claude-plugin" "$dir/tests/static"
  jq -n --arg name "$NAME" --arg description "$DESCRIPTION" --arg repository "$repository" \
    --arg version "${VERSION:-0.1.0}" --argjson keywords "${KEYWORDS:-null}" \
    '{name: $name, version: $version, description: $description, author: {name: "Soon"},
      homepage: $repository, repository: $repository, license: "MIT"}
     + (if $keywords == null then {} else {keywords: $keywords} end)' >"$dir/.claude-plugin/plugin.json"
  jq -n --arg name "$NAME" --arg description "${ENTRY_DESCRIPTION:-$DESCRIPTION}" \
    --arg market "${MARKET_DESCRIPTION:-Local marketplace for the $NAME Claude Code plugin.}" \
    '{name: $name, description: $market, owner: {name: "Soon"},
      plugins: [{name: $name, source: "./", description: $description}]}' >"$dir/.claude-plugin/marketplace.json"
  sed -E "s/^Copyright \(c\) [0-9]+ Soon$/Copyright (c) ${TODAY%%-*} Soon/" "$PP_ROOT/LICENSE" >"$dir/LICENSE"
  for file in README.md CHANGELOG.md PROGRESS.md docs/INSTALLATION.md docs/USER_GUIDE.md docs/SECURITY.md docs/TROUBLESHOOTING.md; do
    render "$scaffold/$file" "$dir/$file"
  done
  render "$scaffold/gitignore" "$dir/.gitignore"
  # The rules of questions, written once (R10): each skill that asks says when to read them.
  cp "$PP_ROOT/docs/QUESTIONS.md" "$dir/docs/QUESTIONS.md"
  cp "$PP_ROOT/tests/lib.sh" "$PP_ROOT/tests/headers.sh" "$PP_ROOT/tests/mcp.sh" "$dir/tests/"
  sed 's/^OVER_BUDGET=fail$/OVER_BUDGET=alert/' "$PP_ROOT/tests/run-all.sh" >"$dir/tests/run-all.sh"
  cp "$PP_ROOT/tests/static/test_paths.sh" "$PP_ROOT/tests/static/test_run_all.sh" "$PP_ROOT/tests/static/test_headers.sh" "$dir/tests/static/"
  sed "s/^NAME=plugin-plugin$/NAME=$NAME/" "$PP_ROOT/tests/static/test_manifest.sh" >"$dir/tests/static/test_manifest.sh"
}

cmd_create() {
  local dir=${1:-} file rc hypotheses=0 named
  NAME="" DESCRIPTION="" VERSION="" KEYWORDS="" MARKET_DESCRIPTION="" ENTRY_DESCRIPTION=""
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --name) NAME=${2:-}; shift 2 ;;
      --description) DESCRIPTION=${2:-}; shift 2 ;;
      --hypotheses) hypotheses=1; shift ;;
      *) shift ;;
    esac
  done
  [[ -n $dir && -n $NAME && -n $DESCRIPTION ]] || die "usage : pp.sh create DOSSIER --name NOM --description TEXTE [--hypotheses]"
  need jq
  local error
  error=$(name_error "$NAME")
  [[ -z $error ]] || die "$error"
  error=$(framing_error "$dir" "$hypotheses")
  [[ -z $error ]] || die "$error"
  if [[ -f $dir/docs/FICHE.md ]]; then
    named=$(fiche_word "$(fiche_value "$(grep -m 1 '^- nom : ' "$dir/docs/FICHE.md")")")
    [[ $named == "$NAME" ]] || die "refusé : --name $NAME, la fiche nomme $named ; rien n'a été modifié."
  fi
  error=$(name_taken "$NAME") || exit $?
  [[ -z $error ]] || die "$error"

  scaffold "$dir"
  git -C "$dir" init -q -b main || die "échec : git init dans $dir"
  printf 'créé : %s, plugin %s 0.1.0\n' "$dir" "$NAME"

  local log
  log=$(mktemp)
  (cd "$dir" && bash tests/run-all.sh) >"$log" 2>&1
  rc=$?
  grep -E '^(réussies|échouées|sautées|bloquées|alertes) :|^  - ' "$log"
  rm -f "$log"
  printf 'suite du plugin créé : exit %d\n' "$rc"
  if ((hypotheses)) && [[ $(doc_status "$dir/docs/FICHE.md") != APPROUVÉ ]]; then
    printf "fiche non approuvée : plugin généré sur hypothèses (--hypotheses) ; aucun commit avant le « Oui » de Soon sur la fiche.\n"
  fi
  ((rc == 0)) || exit 1
}

# Rebuild: an existing plugin in a folder of its own — the scaffolding plugin-plugin produces, and
# the content of the original's last commit imported as is. The original is only read.
# The files the scaffolding owns; every other tracked file of the original is its content.
REBUILD_OWNED=(.claude-plugin/plugin.json .claude-plugin/marketplace.json LICENSE .gitignore tests/lib.sh tests/run-all.sh)

# repo_state <repo>: HEAD, git status and the sum of every file but .git/; git status without
# taking the index lock, which would rewrite it.
repo_state() {
  printf '%s|%s|%s' "$(git -C "$1" rev-parse HEAD)" "$(GIT_OPTIONAL_LOCKS=0 git -C "$1" status --porcelain)" \
    "$(cd "$1" && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"
}

# lib_defines <lib.sh>: the functions and global variables the file defines, one per line.
lib_defines() {
  grep -oE '^[A-Za-z_][A-Za-z0-9_]*\(\)' "$1" | tr -d '()'
  grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$1" | grep -oE '(^|[[:space:]])[A-Za-z_][A-Za-z0-9_]*=' | tr -d ' \t='
}

# scaffold_gaps <original> <rebuilt>: one line per gap between the scaffolding produced and the
# original's — a manifest field, the licence, a line of .gitignore, a test helper its tests use.
scaffold_gaps() {
  local orig=$1 dest=$2 file name users line
  for file in .claude-plugin/plugin.json .claude-plugin/marketplace.json; do
    jq -rn --argjson a "$(git -C "$orig" show "HEAD:$file" | jq -c .)" --argjson b "$(jq -c . "$dest/$file")" --arg f "$file" '
      ($a | keys) + ($b | keys) | unique[] as $k | select($a[$k] != $b[$k])
      | "[\($f)] \($k) : original \($a[$k] | tojson), produit \($b[$k] | tojson)"'
  done
  cmp -s <(git -C "$orig" show HEAD:LICENSE 2>/dev/null) "$dest/LICENSE" || echo "[LICENSE] différente de celle de l'original"
  while IFS= read -r line; do
    grep -qxF -- "$line" "$dest/.gitignore" || echo "[.gitignore] ligne de l'original absente : $line"
  done < <(git -C "$orig" show HEAD:.gitignore 2>/dev/null | grep -v '^#' | grep .)
  local orig_lib
  local -a tests
  mapfile -t tests < <(git -C "$orig" ls-files 'tests/*.sh' | grep -vx 'tests/lib.sh')
  ((${#tests[@]} > 0)) || return 0
  orig_lib=$(mktemp)
  git -C "$orig" show HEAD:tests/lib.sh >"$orig_lib" 2>/dev/null
  while IFS= read -r name; do
    users=$( (cd "$dest" && grep -lw -- "$name" "${tests[@]}") 2>/dev/null | head -n 1)
    [[ -n $users ]] || continue
    (source "$dest/tests/lib.sh" >/dev/null 2>&1 && { declare -F "$name" >/dev/null || [[ -v $name ]]; }) \
      || echo "[tests/lib.sh] aide absente : $name, dont se sert $users"
  done < <(lib_defines "$orig_lib" | sort -u)
  rm -f "$orig_lib"
}

cmd_rebuild() {
  local orig=${1:-} dest=${2:-} before after file tmp count=0 log rc gaps version
  [[ -n $orig && -n $dest ]] || die "usage : pp.sh rebuild ORIGINAL DOSSIER"
  need jq
  need git
  [[ -f $orig/.claude-plugin/plugin.json ]] || die "refusé : $orig n'est pas un plugin (.claude-plugin/plugin.json absent)."
  { git -C "$orig" rev-parse --verify -q HEAD >/dev/null && [[ $(git -C "$orig" rev-parse --show-toplevel 2>/dev/null) -ef $orig ]]; } \
    || die "refusé : $orig n'est pas la racine d'un dépôt git avec un commit ; la reconstruction lit son dernier commit."
  if [[ -e $dest ]]; then
    [[ -d $dest && -z $(ls -A "$dest") ]] || die "refusé : $dest existe et n'est pas vide ; la reconstruction n'écrase rien."
  fi
  before=$(repo_state "$orig")
  NAME=$(git -C "$orig" show HEAD:.claude-plugin/plugin.json | jq -r '.name // empty')
  DESCRIPTION=$(git -C "$orig" show HEAD:.claude-plugin/plugin.json | jq -r '.description // empty')
  version=$(git -C "$orig" show HEAD:.claude-plugin/plugin.json | jq -r '.version // empty')
  VERSION=$version
  KEYWORDS=$(git -C "$orig" show HEAD:.claude-plugin/plugin.json | jq -c '.keywords // null')
  MARKET_DESCRIPTION=$(git -C "$orig" show HEAD:.claude-plugin/marketplace.json 2>/dev/null | jq -r '.description // empty' 2>/dev/null)
  ENTRY_DESCRIPTION=$(git -C "$orig" show HEAD:.claude-plugin/marketplace.json 2>/dev/null | jq -r '.plugins[0].description // empty' 2>/dev/null)
  [[ -n $NAME && -n $DESCRIPTION ]] || die "refusé : nom ou description illisible dans le plugin.json de $orig."

  mkdir -p "$dest" || die "échec : impossible de créer $dest"
  scaffold "$dest"
  tmp=$(mktemp -d)
  git -C "$orig" archive HEAD | tar -x -C "$tmp" || { rm -rf "$tmp"; die "échec : git archive de $orig"; }
  while IFS= read -r file; do
    [[ " ${REBUILD_OWNED[*]} " == *" $file "* ]] && continue
    mkdir -p "$dest/$(dirname "$file")" && cp -p "$tmp/$file" "$dest/$file" && count=$((count + 1))
  done < <(git -C "$orig" ls-files)
  rm -rf "$tmp"
  git -C "$dest" init -q -b main || die "échec : git init dans $dest"
  printf 'reconstruit : %s — %s %s, depuis %s à %s\n' "$dest" "$NAME" "$version" "$orig" "$(git -C "$orig" rev-parse --short HEAD)"
  printf 'contenu importé tel quel : %d fichiers ; charpente produite : %s\n' "$count" "${REBUILD_OWNED[*]}"
  [[ -z $(GIT_OPTIONAL_LOCKS=0 git -C "$orig" status --porcelain) ]] \
    || printf "attention : changements non enregistrés de l'original ignorés ; seul son dernier commit est reconstruit\n"

  log=$(mktemp)
  (cd "$dest" && bash tests/run-all.sh) >"$log" 2>&1
  rc=$?
  gaps=$(scaffold_gaps "$orig" "$dest")
  while IFS= read -r file; do
    grep -qxF "== $file" "$log" || gaps+=$'\n'"[tests/run-all.sh] test de l'original non lancé : $file"
  done < <(git -C "$orig" ls-files 'tests/static/test_*.sh' 'tests/hooks/test_*.sh')
  gaps=$(grep . <<<"$gaps")
  if [[ -z $gaps ]]; then
    printf "charpente : 0 écart avec l'originale\n"
  else
    printf "charpente : %d écarts avec l'originale\n" "$(grep -c . <<<"$gaps")"
    sed 's/^/- /' <<<"$gaps"
  fi
  grep -E '^(réussies|échouées|sautées|bloquées|alertes) :|^  - ' "$log"
  rm -f "$log"
  printf 'suite de la reconstruction : exit %d\n' "$rc"
  after=$(repo_state "$orig")
  if [[ $after != "$before" ]]; then
    printf "ÉCHEC : l'original a changé pendant la reconstruction (HEAD, git status ou empreintes).\n"
    exit 1
  fi
  printf 'original intact : HEAD, git status et empreintes identiques\n'
  [[ -z $gaps && $rc == 0 ]] || exit 1
}

# The checkpoint, .plugin-plugin/checkpoint.md: header fields, one line per step of the running
# skill (done: command and exit code), blockers. Read into CP_* globals, written back whole.
read_checkpoint() {
  local line
  CP_SKILL="" CP_UPDATED="" CP_BRANCH="" CP_HEAD="" CP_TEST="" CP_STEPS=() CP_BLOCKERS=()
  while IFS= read -r line; do
    case $line in
      "skill : "*) CP_SKILL=${line#skill : } ;;
      "mis à jour : "*) CP_UPDATED=${line#mis à jour : } ;;
      "branche : "*) CP_BRANCH=${line#branche : } ;;
      "dernier commit : "*) CP_HEAD=${line#dernier commit : } ;;
      "test ciblé : "*) CP_TEST=${line#test ciblé : \`}; CP_TEST=${CP_TEST%\`} ;;
      "- ["[x\ ]"] "[0-9]*) CP_STEPS+=("$line") ;;
      "- aucun") ;;
      "- "*) CP_BLOCKERS+=("${line#- }") ;;
    esac
  done <"$1"
}

write_checkpoint() {
  {
    printf '# Point de reprise\n\n'
    printf 'mis à jour : %s\nskill : %s\nbranche : %s\ndernier commit : %s\n' "$CP_UPDATED" "$CP_SKILL" "$CP_BRANCH" "$CP_HEAD"
    [[ -z $CP_TEST ]] || printf 'test ciblé : `%s`\n' "$CP_TEST"
    printf '\n## Étapes\n\n'
    printf '%s\n' "${CP_STEPS[@]}"
    printf '\n## Blocages\n\n'
    if ((${#CP_BLOCKERS[@]} == 0)); then printf -- '- aucun\n'; else printf -- '- %s\n' "${CP_BLOCKERS[@]}"; fi
  } >"$1"
}

# step_name <step line>: the step's number and name, without its command and exit code.
step_name() {
  local text=${1#- \[?\] }
  printf '%s' "${text%% — \`*}"
}

cmd_checkpoint() {
  local dir=${1:-} action=${2:-} file
  [[ -d $dir/.plugin-plugin ]] || die "refusé : $dir n'est pas un projet géré (pp.sh init-state d'abord)."
  shift 2 || true
  file="$dir/.plugin-plugin/checkpoint.md"
  case $action in
    start)
      local skill="" steps="" step n=0 restart=0 left=()
      while [[ $# -gt 0 ]]; do
        case $1 in
          --skill) skill=${2:-}; shift 2 ;;
          --steps) steps=${2:-}; shift 2 ;;
          --restart) restart=1; shift ;;
          *) shift ;;
        esac
      done
      [[ -n $skill && -n $steps ]] || die "usage : pp.sh checkpoint DOSSIER start --skill SKILL --steps \"étape|étape|…\" [--restart]"
      # Resuming a skill runs it again: its start must not wipe the steps already done.
      if [[ -f $file ]] && ((!restart)); then
        read_checkpoint "$file"
        for step in "${CP_STEPS[@]}"; do
          [[ $step == "- [ ] "* ]] && left+=("$(step_name "$step")")
        done
        [[ $CP_SKILL != "$skill" || ${#left[@]} == 0 ]] \
          || die "refusé : le point de reprise de $skill a des étapes à faire ($(join ', ' "${left[@]}")). Reprendre à l'étape suivante par « checkpoint DOSSIER done N », ou --restart si Soon abandonne ce travail."
      fi
      CP_SKILL=$skill CP_TEST="" CP_STEPS=() CP_BLOCKERS=()
      IFS='|' read -ra parts <<<"$steps"
      for step in "${parts[@]}"; do
        n=$((n + 1))
        CP_STEPS+=("- [ ] $n $step")
      done
      ;;
    done)
      local number=${1:-} command="" code="" test="" i found=0
      shift || true
      while [[ $# -gt 0 ]]; do
        case $1 in
          --command) command=${2//\`/\'}; shift 2 ;;
          --exit) code=${2:-}; shift 2 ;;
          --test) test=${2//\`/\'}; shift 2 ;;
          *) shift ;;
        esac
      done
      [[ $number =~ ^[0-9]+$ && -n $command && $code =~ ^[0-9]+$ ]] \
        || die "usage : pp.sh checkpoint DOSSIER done N --command COMMANDE --exit CODE [--test COMMANDE]"
      [[ -f $file ]] || die "refusé : aucun point de reprise dans $dir (checkpoint start d'abord)."
      read_checkpoint "$file"
      for i in "${!CP_STEPS[@]}"; do
        [[ ${CP_STEPS[$i]} =~ ^-\ \[.\]\ $number\  ]] || continue
        CP_STEPS[i]="- [x] $(step_name "${CP_STEPS[$i]}") — \`$command\` → exit $code"
        found=1
      done
      ((found)) || die "refusé : étape $number inconnue du point de reprise."
      [[ -z $test ]] || CP_TEST=$test
      ;;
    block)
      [[ -n ${1:-} && -f $file ]] || die "usage : pp.sh checkpoint DOSSIER block RAISON (après start)"
      read_checkpoint "$file"
      CP_BLOCKERS+=("$1")
      # The fiche is the resume point: the blocker goes into its section Suivi, and to the bilan.
      [[ ! -f $dir/docs/FICHE.md ]] || fiche_block "$dir/docs/FICHE.md" "$1"
      ;;
    *) die "usage : pp.sh checkpoint DOSSIER start|done|block …" ;;
  esac
  CP_UPDATED=$(date +%FT%H:%M%:z)
  CP_BRANCH=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || echo -)
  CP_HEAD=$(git -C "$dir" rev-parse --short HEAD 2>/dev/null || echo -)
  write_checkpoint "$file"
  printf 'point de reprise : %s\n' "$file"
}

# join <separator> <items...>
join() {
  local separator=$1 out=""
  shift
  for item in "$@"; do out+=${out:+$separator}$item; done
  printf '%s' "$out"
}

# uncommitted <dir>: the files changed and not committed, the state folder left out.
uncommitted() {
  git -C "$1" --no-optional-locks status --porcelain --untracked-files=all 2>/dev/null |
    cut -c4- | sed 's/^.* -> //' | grep -v '^\.plugin-plugin/' | sort
}

# Read-only: crosses the checkpoint with git, ten lines at most.
cmd_resume() {
  local dir=${1:-} file files count list problems=() newer branch
  [[ -d $dir/.plugin-plugin ]] || die "refusé : $dir n'est pas un projet géré (aucun dossier .plugin-plugin/)."
  file="$dir/.plugin-plugin/checkpoint.md"
  files=$(uncommitted "$dir")
  count=$(grep -c . <<<"$files")
  list=$(head -n 3 <<<"$files" | paste -sd, - | sed 's/,/, /g')
  ((count > 3)) && list+=", …"
  if [[ ! -f $file ]]; then
    printf 'aucun point de reprise : état reconstruit depuis git\n'
    printf 'dernier commit : %s\n' "$(git -C "$dir" log -1 --format='%h %s' 2>/dev/null || echo aucun)"
    printf 'branche : %s\n' "$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || echo -)"
    printf 'fichiers modifiés non commités : %d%s\n' "$count" "${list:+ ($list)}"
    fiche_state "$dir"
    publication_in_progress "$dir"
    return 0
  fi
  read_checkpoint "$file"
  local done=() todo=() last="" step
  for step in "${CP_STEPS[@]}"; do
    if [[ $step == "- [x] "* ]]; then done+=("$(step_name "$step")"); last=${step#- \[x\] }
    else todo+=("$(step_name "$step")"); fi
  done

  if [[ $CP_HEAD != - ]] && git -C "$dir" rev-parse -q --verify "$CP_HEAD^{commit}" >/dev/null; then
    newer=$(git -C "$dir" rev-list --count "$CP_HEAD..HEAD" 2>/dev/null)
    ((newer > 0)) && problems+=("$newer commit plus récent que le point de reprise")
  elif [[ $CP_HEAD != - ]]; then
    problems+=("dernier commit noté $CP_HEAD introuvable")
  fi
  branch=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || echo -)
  [[ $branch == "$CP_BRANCH" ]] || problems+=("branche $branch au lieu de $CP_BRANCH")
  ((count == 0)) || problems+=("$count fichiers modifiés non commités ($list)")

  printf 'skill : %s (point du %s)\n' "$CP_SKILL" "$CP_UPDATED"
  printf 'fait : %s\n' "$( ((${#done[@]})) && join ', ' "${done[@]}" || echo rien)"
  [[ -z $last ]] || printf 'dernière étape : %s\n' "$last"
  printf 'reste : %s\n' "$( ((${#todo[@]})) && join ', ' "${todo[@]}" || echo rien)"
  ((${#todo[@]} == 0)) || printf 'étape suivante : %s\n' "${todo[0]}"
  [[ -z $CP_TEST ]] || printf 'test ciblé : `%s`\n' "$CP_TEST"
  printf 'incohérences : %s\n' "$( ((${#problems[@]})) && join ' ; ' "${problems[@]}" || echo aucune)"
  printf 'blocages : %s\n' "$( ((${#CP_BLOCKERS[@]})) && join ' ; ' "${CP_BLOCKERS[@]}" || echo aucun)"
  fiche_state "$dir"
  publication_in_progress "$dir"
}

# fiche_state <dir>: one line when the project holds a fiche, the resume point: its status, and what
# the interview has still to ask — an answered line is never asked again.
fiche_state() {
  local fiche="$1/docs/FICHE.md" gaps count names
  [[ -f $fiche ]] || return 0
  gaps=$(fiche_gaps "$fiche")
  if [[ -z $gaps ]]; then
    printf 'fiche : %s, complète\n' "$(doc_status "$fiche")"
    return 0
  fi
  count=$(grep -c . <<<"$gaps")
  names=$(sed -E 's/^à demander : //; s/ (:|\().*$//' <<<"$gaps" | head -n 3 | paste -sd, - | sed 's/,/, /g')
  ((count > 3)) && names+=", …"
  printf 'fiche : %s, %d lignes à demander — %s\n' "$(doc_status "$fiche")" "$count" "$names"
}

# publication_in_progress <dir>: one line when pp.sh publish left a plan there, with the command
# that resumes it from what is really done.
publication_in_progress() {
  local plan="$1/.plugin-plugin/publication.json" dir
  [[ -f $plan ]] || return 0
  dir=$(cd "$1" && pwd -P)
  printf '%s en cours : %s ; reprise : bash %s publish %s\n' \
    "$(jq -r 'if .mode == "alignement" then "alignement" else "publication" end' "$plan" 2>/dev/null)" \
    "$(jq -r '"\(.name) \(.version) (étiquette \(.tag))"' "$plan" 2>/dev/null)" "$(shell_word "$PP_ROOT/scripts/pp.sh")" "$(shell_word "$dir")"
}

# A skill or agent header at the model, house style included: every broken rule is named.
# The account Claude Code reads: its settings, its skills, the plugins installed for it.
config_dir() { printf '%s' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; }

# installed_plugins: « key<TAB>install path », one per installed plugin.
installed_plugins() {
  jq -r '.plugins // {} | to_entries[] | .key as $k | .value[]? | [$k, (.installPath // "")] | @tsv' \
    "$(config_dir)/plugins/installed_plugins.json" 2>/dev/null
}

# hook_lines <hooks.json> <owner>: « - EVENT [MATCHER] : OWNER (script) », one per hook.
hook_lines() {
  jq -r --arg owner "$2" '.hooks // {} | to_entries[] | .key as $e | .value[]? | (.matcher // "") as $m | .hooks[]?
    | ((.args // [])[0] // .command // "") as $c
    | "- \($e)\(if $m == "" then "" else " [\($m)]" end) : \($owner) (\(if (.args // []) | length > 0 then ($c | split("/") | last) else $c end))"' \
    "$1" 2>/dev/null
}

# skill_lines: « owner<TAB>skill<TAB>description », one per skill installed — by a plugin, owner
# its name, or in the account, owner « compte ».
skill_lines() {
  local key path file
  while IFS=$'\t' read -r key path; do
    for file in "$path"/skills/*/SKILL.md; do
      [[ -f $file ]] && read_frontmatter "$file" 2>/dev/null || continue
      printf '%s\t%s\t%s\n' "${key%@*}" "$(basename "$(dirname "$file")")" "${FM[description]-}"
    done
  done < <(installed_plugins)
  for file in "$(config_dir)"/skills/*/SKILL.md; do
    [[ -f $file ]] && read_frontmatter "$file" 2>/dev/null || continue
    printf 'compte\t%s\t%s\n' "$(basename "$(dirname "$file")")" "${FM[description]-}"
  done
}

# inventory [plugins folder]: what is there before the interview, without a question and writing
# nothing — the names taken, the hooks already set on each event, the skills that could trigger on
# the same words. The name is checked again on GitHub at the creation.
cmd_inventory() {
  local dir=${1:-$HOME/Documents/plugins} names key path hooks="" skills="" owner skill description
  need jq
  [[ -d $dir ]] || die "refusé : $dir n'est pas un dossier."
  printf 'inventaire : aucune question, rien écrit\n'
  printf 'plugins de %s : %s\n' "$dir" "$(for path in "$dir"/*/.claude-plugin/plugin.json; do
    [[ -f $path ]] && jq -r '.name // empty | strings' "$path" 2>/dev/null
  done | sort -u | paste -sd, - | sed 's/,/, /g')"
  if names=$(gh api "repos/$MARKETPLACE_REPO/contents/.claude-plugin/marketplace.json" \
    -H "Accept: application/vnd.github.raw+json" 2>/dev/null | jq -r '.plugins[].name' 2>/dev/null) && [[ -n $names ]]; then
    printf 'noms pris dans soon (GitHub) : %s\n' "$(paste -sd, - <<<"$names" | sed 's/,/, /g')"
  else
    printf 'noms pris dans soon (GitHub) : illisible (gh api repos/%s) ; le nom est revérifié à la création\n' "$MARKETPLACE_REPO"
  fi
  while IFS=$'\t' read -r key path; do
    [[ -f $path/hooks/hooks.json ]] && hooks+=$(hook_lines "$path/hooks/hooks.json" "$key")$'\n'
  done < <(installed_plugins)
  [[ -f $(config_dir)/settings.json ]] && hooks+=$(hook_lines "$(config_dir)/settings.json" "réglages du compte")$'\n'
  # A plugin installed in several scopes or versions is one owner: its lines once.
  hooks=$(grep . <<<"$hooks" | sort -u)
  if [[ -n $hooks ]]; then printf 'hooks installés, par événement :\n%s\n' "$hooks"
  else printf 'hooks installés, par événement : aucun\n'; fi
  while IFS=$'\t' read -r owner skill description; do
    skills+="- $owner:$skill — ${description:0:110}"$'\n'
  done < <(skill_lines | sort -t$'\t' -k1,2 -u)
  if [[ -n $skills ]]; then printf 'skills installés :\n%s' "$skills"
  else printf 'skills installés : aucun\n'; fi
}

# phrase_key <phrase>: what a prompt must contain to take a phrase up — lowercased, without a final
# ellipsis (« je veux un plugin qui… » stands for any end).
phrase_key() {
  local key=${1,,}
  key=${key%…}
  key=${key%...}
  key=${key% }
  printf '%s' "$key"
}

# check-triggers <plugin> <skill>: the static trigger check (docs/MODEL.md, R18) — free, it runs no
# session: red while the skill is absent; green once each phrase of Soon its description quotes is
# taken up by a positive case and by no negative one, its frontier is written, and no other skill
# of the plugin, of an installed plugin or of the account quotes it.
cmd_check_triggers() {
  local plugin=${1:-} skill=${2:-} name file description phrase key case tags prompt owner other text
  local -a phrases=() gaps=() positive_prompts=() negative_cases=() quoted=()
  [[ -n $plugin && -n $skill ]] || die "usage : pp.sh check-triggers PLUGIN SKILL"
  need jq
  name=$(jq -r '.name // empty | strings' "$plugin/.claude-plugin/plugin.json" 2>/dev/null)
  [[ -n $name ]] || die "refusé : $plugin n'est pas un plugin (.claude-plugin/plugin.json sans nom)."
  file="$plugin/skills/$skill/SKILL.md"
  printf 'check-triggers : %s (%s)\n' "$skill" "$name"
  if [[ ! -f $file ]]; then
    printf 'skill absent : skills/%s/SKILL.md\nrouge\n' "$skill"
    exit 1
  fi
  read_frontmatter "$file" || die "refusé : en-tête illisible de $file : $FM_ERROR"
  if [[ ${FM[disable-model-invocation]-} == true ]]; then
    printf 'sans objet : disable-model-invocation, le skill ne se lance que sur demande explicite ; aucun mot ne le déclenche.\nvert\n'
    return 0
  fi
  description=${FM[description]-}
  mapfile -t phrases < <(grep -oE '«[^»]*»' <<<"$description" | sed -E 's/^«[[:space:]]*//; s/[[:space:]]*»$//')
  ((${#phrases[@]})) || gaps+=("aucune phrase de Soon citée en « … » dans la description (R18)")
  grep -qiE '(^|[^[:alpha:]])(not for|pas pour)[^[:alpha:]]' <<<"$description" \
    || gaps+=("frontière absente : « Not for … » attendu, le skill voisin nommé (R18)")
  for case in "$plugin/evals/$skill"/*/case.yaml; do
    [[ -f $case ]] || continue
    tags=$(jq -r '(.tags // []) | join(" ")' "$case" 2>/dev/null)
    prompt=$(jq -r '.execution.prompt // "" | strings' "$case" 2>/dev/null)
    case " $tags " in
      *" positive "*) positive_prompts+=("${prompt,,}") ;;
      *" negative "*) negative_cases+=("$(basename "$(dirname "$case")")"$'\t'"${prompt,,}") ;;
    esac
  done
  # The skills that could trigger on the same words: the plugin's others, the installed ones but
  # its own installed copy, the account's.
  for other in "$plugin"/skills/*/SKILL.md; do
    [[ $other != "$file" ]] && read_frontmatter "$other" 2>/dev/null || continue
    quoted+=("$name:$(basename "$(dirname "$other")")"$'\t'"${FM[description],,}")
  done
  while IFS=$'\t' read -r owner other text; do
    [[ $owner != "$name" ]] || continue
    quoted+=("le skill installé $owner:$other"$'\t'"${text,,}")
  done < <(skill_lines)
  for phrase in "${phrases[@]}"; do
    key=$(phrase_key "$phrase")
    [[ -n $key ]] || continue
    local hit=0 entry
    for prompt in "${positive_prompts[@]}"; do [[ $prompt == *"$key"* ]] && hit=1; done
    ((hit)) || gaps+=("« $phrase » : aucun cas positif ne la reprend (evals/$skill/)")
    for entry in "${negative_cases[@]}"; do
      [[ ${entry#*$'\t'} == *"$key"* ]] && gaps+=("« $phrase » : reprise par le cas négatif ${entry%%$'\t'*}")
    done
    for entry in "${quoted[@]}"; do
      [[ ${entry#*$'\t'} == *"$key"* ]] && gaps+=("« $phrase » : citée aussi par ${entry%%$'\t'*}")
    done
  done
  printf 'phrases : %d%s\n' "${#phrases[@]}" "$( ((${#phrases[@]})) && printf ' (« %s »)' "$(join ' », « ' "${phrases[@]}")")"
  if ((${#gaps[@]})); then
    printf -- '- %s\n' "${gaps[@]}"
    printf 'rouge\n'
  else
    printf 'vert\n'
  fi
  printf "contrôle statique : il écarte ces défauts, il ne prouve pas le déclenchement ; seule une évaluation payante, sur demande, le prouve (pp.sh eval-plan).\n"
  ((${#gaps[@]} == 0)) || exit 1
}

cmd_check_skill() {
  local file=${1:-} errors
  [[ -f $file ]] || die "usage : pp.sh check-skill CHEMIN/SKILL.md"
  errors=$(skill_structure_errors "$file")
  [[ $errors == "en-tête illisible"* ]] || errors+=$'\n'$(skill_style_errors "$file")
  errors=$(grep . <<<"$errors")
  [[ -z $errors ]] || die "$(sed "s|^|refusé : $file : |" <<<"$errors")"
  printf 'conforme : %s\n' "$file"
}

cmd_check_agent() {
  local file=${1:-} errors
  [[ -f $file ]] || die "usage : pp.sh check-agent CHEMIN/agents/NOM.md"
  errors=$(agent_structure_errors "$file")
  [[ $errors == "en-tête illisible"* ]] || errors+=$'\n'$(agent_style_errors "$file")
  errors=$(grep . <<<"$errors")
  [[ -z $errors ]] || die "$(sed "s|^|refusé : $file : |" <<<"$errors")"
  printf 'conforme : %s\n' "$file"
}

# Eval suites: evals/<skill>/<case>/case.yaml, written in JSON (a subset of YAML) so that jq
# checks them with no other dependency. A case is positive when a tool_used Skill grader naming
# the skill must fire, negative when it must not (min: 0, max: 0, arm: both).
EVAL_CASE_KIND='def skill_grader($skill): .type == "tool_used" and .tool == "Skill" and ((.input_match // "") | contains($skill));
  if any(.graders[]?; skill_grader($skill) and .max == 0) then "négatif"
  elif any(.graders[]?; skill_grader($skill) and ((.max // 1) > 0) and ((.min // 1) >= 1)) then "positif"
  else "aucun" end'
EVAL_CASE_RULES='def skill_grader($skill): .type == "tool_used" and .tool == "Skill" and ((.input_match // "") | contains($skill));
  def result_grader: (.type == "regex" and ((.target // "last_message") | type == "object" or (IN("trace", "mock_calls") | not)))
    or .type == "file_exists" or .type == "baseline"
    or (.type == "llm" and ((.focus // "last_message") | type == "object" or (IN("trace", "mock_calls") | not)));
  (if .schema_version != "1.0" then "schema_version \"1.0\" exigé" else empty end),
  (if (.name // "" | startswith($skill + "-")) | not then "nom sans le préfixe \($skill)-" else empty end),
  (if (.runs | type) != "number" or .runs < 3 then "trois exécutions au moins, déclarées par runs" else empty end),
  (if (.execution.prompt // "" | length) == 0 then "execution.prompt absent" else empty end),
  (if ([.graders[]? | select(result_grader)] | length) == 0
   then "aucun correcteur de résultat (regex, file_exists, llm ou baseline sur le résultat)" else empty end),
  (if any(.graders[]?; skill_grader($skill) and .max == 0)
      and (any(.graders[]?; skill_grader($skill) and .max == 0 and .min == 0 and .arm == "both") | not)
   then "cas négatif sans min: 0, max: 0 et arm: both" else empty end)'
COST_LOW=0.13 COST_HIGH=0.23 COST_MEASURED=2026-10-19
# What claude plugin eval gives a case that declares it, with no operator grant (fact
# eval-gated-tools, 2.1.330): every other tool a case declares is gated, and reaches it only
# through --allow-tools. Of those, the shells alone run in its sandbox, which needs bubblewrap and
# socat (fact eval-sandbox-shell-only): Write, Edit and the others need neither.
EVAL_FREE_TOOLS=" Read Glob Grep NotebookRead Skill AskUserQuestion TaskCreate TaskGet TaskList TaskUpdate TaskStop Agent TodoWrite "
EVAL_SHELL_TOOLS=" Bash PowerShell "
# Its warnings, word for word, that a case runs on something other than what it declares: an
# unstaged workspace, a tool withheld (fact eval-scaffold-opt-in).
EVAL_UNSTAGED_WARNING="scaffold_script is not run without --scaffold"
EVAL_UNGRANTED_WARNING="not granted (missing --allow-tools grant"
# Several cases of one name run each; the CLI warns « N cases share the name "…" ».
EVAL_TWINS_WARNING="cases share the name"
# The error of a run that never reached the skill: no sandbox, or a scaffold_script that failed
# (« scaffold failed (exit N): … », 2.1.330).
EVAL_BLOCKING_ERROR='sandbox|bubblewrap|bwrap|socat|^scaffold failed'

# eval_cases <plugin> <skill>: the case files of the suite, one per line.
eval_cases() {
  find "$1/evals/$2" -mindepth 2 -maxdepth 2 -name case.yaml 2>/dev/null | sort
}

# suite_errors <plugin> <skill>: one refusal per broken rule; empty when the suite conforms.
suite_errors() {
  local plugin=$1 skill=$2 file rel kind positives=0 negatives=0 problem
  local -a files
  mapfile -t files < <(eval_cases "$plugin" "$skill")
  if ((${#files[@]} == 0)); then
    echo "refusé : aucun cas dans evals/$skill/."
    return
  fi
  for file in "${files[@]}"; do
    rel=${file#"$plugin"/}
    if ! jq -e 'type == "object"' "$file" >/dev/null 2>&1; then
      echo "refusé : $rel : écrire case.yaml en JSON (sous-ensemble du YAML), pour qu'il se vérifie sans dépendance."
      continue
    fi
    while IFS= read -r problem; do
      [[ -z $problem ]] || echo "refusé : $rel : $problem."
    done < <(jq -r --arg skill "$skill" "$EVAL_CASE_RULES" "$file")
    kind=$(jq -r --arg skill "$skill" "$EVAL_CASE_KIND" "$file")
    [[ $kind == positif ]] && positives=$((positives + 1))
    [[ $kind == négatif ]] && negatives=$((negatives + 1))
  done
  ((positives > 0)) || echo "refusé : evals/$skill/ : aucun cas positif (tool_used Skill qui doit déclencher $skill)."
  ((negatives > 0)) || echo "refusé : evals/$skill/ : aucun cas négatif (tool_used Skill, min: 0, max: 0, arm: both)."
}

cmd_check_evals() {
  local plugin=${1:-} skill=${2:-} errors files count positives negatives
  [[ -n $plugin && -n $skill ]] || die "usage : pp.sh check-evals PLUGIN SKILL"
  need jq
  errors=$(suite_errors "$plugin" "$skill")
  [[ -z $errors ]] || die "$errors"
  files=$(eval_cases "$plugin" "$skill")
  count=$(grep -c . <<<"$files")
  positives=0 negatives=0
  while IFS= read -r file; do
    case $(jq -r --arg skill "$skill" "$EVAL_CASE_KIND" "$file") in
      positif) positives=$((positives + 1)) ;;
      négatif) negatives=$((negatives + 1)) ;;
    esac
  done <<<"$files"
  printf 'conforme : %d cas (%d positif%s, %d négatif%s), 3 exécutions par cas au moins\n' \
    "$count" "$positives" "$( ((positives > 1)) && echo s)" "$negatives" "$( ((negatives > 1)) && echo s)"
}

# usd <amount>: an amount with two decimals and a decimal comma, as the announcement prints it.
usd() { LC_ALL=C awk -v n="$1" 'BEGIN { s = sprintf("%.2f", n); sub(/\./, ",", s); print s }'; }

# eval_plan <plugin> <skill> <cap> <keep: --keep-temp or ""> <arms: 1 or 2>: checks, then sets the
# passes (EVAL_PASS_CASE, EVAL_PASS_GRANTS, EVAL_PASS_SCAFFOLD, EVAL_PASS_OUTPUT) and prints the
# announcement. Exits 1 on a non-conforming suite or a stray copy of a case, 2 when a case is
# blocked.
eval_plan() {
  local plugin=$1 skill=$2 cap=$3 keep=${4:-} arms=${5:-2} errors files runs count sessions low high
  local file name entry tool script rel case_shells i
  local -a shell_cases=() shells=() case_list=() staged=() runs_list=() names=() case_grants=() case_staged=()
  need jq
  [[ $cap =~ ^[0-9]+([.,][0-9]+)?$ ]] && LC_ALL=C awk -v c="${cap/,/.}" 'BEGIN { exit !(c > 0) }' \
    || die "refusé : plafond « $cap » invalide ; un montant positif en USD est attendu."
  cap=${cap/,/.}
  errors=$(suite_errors "$plugin" "$skill")
  [[ -z $errors ]] || die "$errors"
  errors=$(stray_cases "$plugin" "$skill")
  [[ -z $errors ]] || die "$errors"
  files=$(eval_cases "$plugin" "$skill")
  count=$(grep -c . <<<"$files")
  while IFS= read -r file; do
    runs_list+=("$(jq -r '.runs' "$file")")
    name=$(jq -r '.name' "$file")
    names+=("$name")
    case_shells=" "
    local -a declared=() grants=()
    while IFS= read -r entry; do
      tool=${entry%%(*}
      [[ -n $tool && $EVAL_FREE_TOOLS != *" $tool "* ]] || continue
      declared+=("$entry")
      [[ $EVAL_SHELL_TOOLS == *" $tool "* && $case_shells != *" $tool "* ]] && case_shells+="$tool "
    done < <(jq -r '(.execution.allowed_tools // [])[] | strings' "$file")
    if [[ $case_shells != " " ]]; then
      shell_cases+=("$name")
      read -ra case_list <<<"$case_shells"
      for tool in "${case_list[@]}"; do [[ " ${shells[*]-} " == *" $tool "* ]] || shells+=("$tool"); done
    fi
    # The grant of a case is each gated tool it declares, and no other: Tool(pattern) stays narrow,
    # unless the case wants the whole tool. Loops, not a pipe into grep -q, which leaves at the
    # first match: past a pipe's worth of grants, printf died of SIGPIPE and pipefail read « none ».
    local -A whole=()
    for entry in ${declared[@]+"${declared[@]}"}; do [[ $entry == *'('* ]] || whole[$entry]=1; done
    for entry in ${declared[@]+"${declared[@]}"}; do
      tool=${entry%%(*}
      if [[ $entry == "$tool" || -z ${whole[$tool]-} ]]; then grants+=("$entry"); fi
    done
    unset whole
    ((${#grants[@]} == 0)) || mapfile -t grants < <(printf '%s\n' "${grants[@]}" | LC_ALL=C sort -u)
    case_grants+=("$(join $'\x1f' ${grants[@]+"${grants[@]}"})")
    # The CLI runs a scaffold_script from its case's folder.
    script=$(jq -r '.context.scaffold_script // empty | strings' "$file")
    rel=${file#"$plugin"/}
    if [[ -n $script ]]; then staged+=("$name (${rel%/*}/$script)"); case_staged+=(1); else case_staged+=(0); fi
  done <<<"$files"
  if ((${#shell_cases[@]})); then
    local missing
    for missing in bwrap socat; do
      command -v "$missing" >/dev/null 2>&1 || die "bloqué : $missing absent ($(join ', ' "${shell_cases[@]}") exige$( ((${#shell_cases[@]} > 1)) && echo nt) $(join ' ou ' "${shells[@]}")) ; le bac à sable de claude plugin eval en a besoin." 2
    done
  fi
  need claude
  runs=0
  for count_runs in "${runs_list[@]}"; do runs=$((runs + count_runs)); done
  sessions=$((runs * arms))
  low=$(LC_ALL=C awk -v s="$sessions" -v c="$COST_LOW" 'BEGIN { print s * c }')
  high=$(LC_ALL=C awk -v s="$sessions" -v c="$COST_HIGH" 'BEGIN { print s * c }')
  if [[ $(printf '%s\n' "${runs_list[@]}" | sort -u | grep -c .) == 1 ]]; then
    printf 'sessions : %d (%d cas × %d exécutions × %d bras)\n' "$sessions" "$count" "${runs_list[0]}" "$arms"
  else
    printf 'sessions : %d (%d exécutions × %d bras)\n' "$sessions" "$runs" "$arms"
  fi
  printf 'coût estimé : %s à %s USD (%s à %s USD par session, mesuré le %s)\n' \
    "$(usd "$low")" "$(usd "$high")" "$(usd "$COST_LOW")" "$(usd "$COST_HIGH")" "$COST_MEASURED"
  printf 'plafond : %s USD\n' "${cap/./,}"
  if LC_ALL=C awk -v h="$high" -v c="$cap" 'BEGIN { exit !(h > c) }'; then
    printf "avertissement : l'estimation haute, %s USD, va au-delà du plafond ; le passage peut s'arrêter avant la fin (exit 2, résultats partiels).\n" "$(usd "$high")"
  fi
  local account
  account=$(claude auth status --json 2>/dev/null | jq -r '"\(.email // "inconnu") (\(.subscriptionType // "?"))"' 2>/dev/null)
  printf 'compte qui paie : %s, annoncé par claude auth status ; seul /api/oauth/profile dit le titulaire réel\n' "${account:-inconnu}"
  # Without --scaffold, a case with a scaffold_script runs in an empty folder; with it, the script
  # is bash of the plugin run as Soon, which the « oui » covers: each one is named.
  if ((${#staged[@]} == 1)); then
    printf 'scaffold : --scaffold ; le scaffold_script de 1 cas tourne sous le compte de Soon : %s\n' "${staged[0]}"
  elif ((${#staged[@]} > 1)); then
    printf 'scaffold : --scaffold ; les scaffold_script de %d cas tournent sous le compte de Soon : %s\n' "${#staged[@]}" "$(join ', ' "${staged[@]}")"
  fi
  EVAL_KEEP=$keep EVAL_ARMS=$arms EVAL_CAP=$cap EVAL_PLUGIN=$plugin
  EVAL_OUTPUT="$plugin/evals/results/$skill-$(date +%Y%m%dT%H%M%S)"
  EVAL_PASS_CASE=() EVAL_PASS_GRANTS=() EVAL_PASS_SCAFFOLD=() EVAL_PASS_OUTPUT=()
  # A grant of --allow-tools reaches every case of its pass (fact eval-allow-tools-suite-wide):
  # when the cases' grants differ, each case runs in a pass of its own, with its grant alone.
  if [[ $(printf '%s\n' "${case_grants[@]}" | sort -u | grep -c '') == 1 ]]; then
    EVAL_PASS_CASE=("$skill-*") EVAL_PASS_GRANTS=("${case_grants[0]}") EVAL_PASS_OUTPUT=("$EVAL_OUTPUT")
    if ((${#staged[@]})); then EVAL_PASS_SCAFFOLD=(1); else EVAL_PASS_SCAFFOLD=(0); fi
  else
    for i in "${!names[@]}"; do
      EVAL_PASS_CASE+=("${names[$i]}") EVAL_PASS_GRANTS+=("${case_grants[$i]}")
      EVAL_PASS_SCAFFOLD+=("${case_staged[$i]}") EVAL_PASS_OUTPUT+=("$EVAL_OUTPUT/${names[$i]}")
    done
    printf "passages : %d, un par cas — un droit de --allow-tools vaut pour tout un passage ; le plafond vaut pour l'ensemble, chaque passage reçoit ce qui en reste\n" "${#EVAL_PASS_CASE[@]}"
  fi
  local shown
  for i in "${!EVAL_PASS_CASE[@]}"; do
    eval_command "$i" "$cap"
    shown=$(printf '%q ' "${EVAL_COMMAND[@]}")
    printf 'commande : %s\n' "${shown% }" | sed "s/ --case $skill-\\\\\\* / --case '$skill-*' /"
  done
  if ((${#staged[@]})); then
    printf 'accord : seul un « oui » lance ce passage, scaffold_script compris.\n'
  else
    printf 'accord : seul un « oui » lance ce passage.\n'
  fi
}

# eval_command <pass> <cap>: EVAL_COMMAND, the claude plugin eval command of that pass.
eval_command() {
  local i=$1 cap=$2
  local -a grants=()
  [[ -z ${EVAL_PASS_GRANTS[$i]} ]] || IFS=$'\x1f' read -r -a grants <<<"${EVAL_PASS_GRANTS[$i]}"
  EVAL_COMMAND=(claude plugin eval "$EVAL_PLUGIN" --case "${EVAL_PASS_CASE[$i]}" --no-publish --max-cost-usd "$cap")
  ((EVAL_ARMS == 1)) && EVAL_COMMAND+=(--ablation none)
  ((EVAL_PASS_SCAFFOLD[i])) && EVAL_COMMAND+=(--scaffold)
  ((${#grants[@]})) && EVAL_COMMAND+=(--allow-tools "${grants[@]}")
  [[ $EVAL_KEEP == --keep-temp ]] && EVAL_COMMAND+=(--keep-temp)
  EVAL_COMMAND+=(--output-dir "${EVAL_PASS_OUTPUT[$i]}")
}

# stray_cases <plugin> <skill>: one refusal per case the CLI would run beside the suite — a case
# named <skill>-… outside evals/<skill>/, a copy left under build/ included — and per name two
# cases share; empty when there is none. claude plugin eval takes every case.yaml under the plugin
# folder (fact eval-cases-discovered-under-plugin).
stray_cases() {
  local plugin=$1 skill=$2 file name rel
  local -A seen=()
  while IFS= read -r file; do
    [[ -n $file ]] || continue
    name=$(jq -r '.name // empty | strings' "$file" 2>/dev/null) \
      || name=$(sed -nE "s/^name:[[:space:]]*['\"]?([^'\"]*)['\"]?[[:space:]]*$/\\1/p" "$file" | head -n 1)
    [[ $name == "$skill"-* ]] || continue
    rel=${file#"$plugin"/}
    if [[ $rel != "evals/$skill/"*/case.yaml || $rel == "evals/$skill/"*/*/case.yaml ]]; then
      echo "refusé : $rel, le cas $name hors de evals/$skill/ : claude plugin eval le lancerait avec la suite. Le sortir du dossier du plugin ; rien n'est annoncé."
    elif [[ -n ${seen[$name]-} ]]; then
      echo "refusé : $rel et ${seen[$name]} portent le même nom, $name : claude plugin eval lancerait les deux. Renommer l'un ; rien n'est annoncé."
    fi
    seen[$name]=${seen[$name]:-$rel}
  done < <(find "$plugin" -name .git -prune -o -name case.yaml -type f -print0 2>/dev/null |
    xargs -0 -r grep -lE "(\"name\"[[:space:]]*:[[:space:]]*\"|^name:[[:space:]]*['\"]?)$skill-" 2>/dev/null | LC_ALL=C sort)
}

# eval_options <args...>: --max-cost, --keep-temp and --one-arm into CAP, KEEP and ARMS;
# --quote into QUOTE.
eval_options() {
  CAP=3 KEEP="" ARMS=2 QUOTE="" QUOTED=0
  while [[ $# -gt 0 ]]; do
    case $1 in
      --one-arm) ARMS=1; shift ;;
      --max-cost) CAP=${2:-}; shift 2 ;;
      --keep-temp) KEEP=--keep-temp; shift ;;
      --quote) QUOTE=${2:-}; QUOTED=1; shift 2 ;;
      *) shift ;;
    esac
  done
}

cmd_eval_plan() {
  local plugin=${1:-} skill=${2:-}
  [[ -n $plugin && -n $skill ]] || die "usage : pp.sh eval-plan PLUGIN SKILL [--max-cost USD] [--keep-temp]"
  shift 2
  eval_options "$@"
  eval_plan "$plugin" "$skill" "$CAP" "$KEEP" "$ARMS"
}

# eval_watch: runs EVAL_COMMAND, echoes its output, and stops it — its whole process group — at the
# first warning that the pass measures something else: a case run unstaged, a tool withheld, cases
# sharing a name. Sets WATCH_RC, WATCH_LOG (the output) and WATCH_WARNINGS (each one cited).
eval_watch() {
  local dir fifo pid line
  dir=$(mktemp -d) || die "échec : mktemp"
  fifo="$dir/out" WATCH_LOG="$dir/log" WATCH_WARNINGS=""
  mkfifo "$fifo" || die "échec : mkfifo"
  : >"$WATCH_LOG"
  # setsid makes the pass the leader of its own group: its sessions die with it.
  if command -v setsid >/dev/null 2>&1; then setsid "${EVAL_COMMAND[@]}" >"$fifo" 2>&1 &
  else "${EVAL_COMMAND[@]}" >"$fifo" 2>&1 &
  fi
  pid=$!
  while IFS= read -r line; do
    printf '%s\n' "$line"
    printf '%s\n' "$line" >>"$WATCH_LOG"
    if [[ $line == *"$EVAL_UNSTAGED_WARNING"* || $line == *"$EVAL_UNGRANTED_WARNING"* || $line == *"$EVAL_TWINS_WARNING"* ]]; then
      WATCH_WARNINGS=$(sed $'s/\x1b\\[[0-9;]*m//g; s/^[[:space:]]*/  /' <<<"$line")
      kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
      break
    fi
  done <"$fifo"
  wait "$pid" 2>/dev/null
  WATCH_RC=$?
  rm -f "$fifo"
}

cmd_eval_run() {
  local plugin=${1:-} skill=${2:-} normalized i spent=0 left pass_cap
  [[ -n $plugin && -n $skill ]] || die "usage : pp.sh eval-run PLUGIN SKILL --quote MESSAGE [--max-cost USD] [--keep-temp]"
  shift 2
  eval_options "$@"
  normalized=$(tr '[:upper:]' '[:lower:]' <<<"$QUOTE" | sed -E 's/^ +//; s/[ .!]+$//')
  [[ $QUOTED == 1 && $normalized == oui ]] || die "refusé : « $QUOTE » n'est pas un « oui » ; rien n'est lancé."
  eval_plan "$plugin" "$skill" "$CAP" "$KEEP" "$ARMS" || exit $?
  VERDICT_FAILING=0 VERDICT_BLOCKED=0 VERDICT_COST=0
  for i in "${!EVAL_PASS_CASE[@]}"; do
    left=$(LC_ALL=C awk -v c="$EVAL_CAP" -v s="$spent" 'BEGIN { printf "%.4f", c - s }')
    if LC_ALL=C awk -v l="$left" 'BEGIN { exit !(l < 0.01) }'; then
      printf 'plafond atteint : %s USD dépensés ; %d passage(s) non lancé(s) : %s\n' "$(usd "$spent")" \
        $((${#EVAL_PASS_CASE[@]} - i)) "$(join ', ' "${EVAL_PASS_CASE[@]:i}")"
      VERDICT_BLOCKED=1
      break
    fi
    pass_cap=$(LC_ALL=C awk -v c="$EVAL_CAP" -v l="$left" 'BEGIN { printf "%g", (l < c ? l : c) }')
    eval_command "$i" "$pass_cap"
    eval_watch
    printf 'claude plugin eval : exit %d\n' "$WATCH_RC"
    # Outside a terminal, a directory never trusted is refused before anything loads. Trusting it
    # is Soon's gesture, free with a case filter that matches nothing; --trust-plugin is never used.
    if grep -q 'is not a trusted plugin directory' "$WATCH_LOG"; then
      rm -f "$WATCH_LOG"
      die "bloqué : $plugin n'est pas un dossier de confiance pour claude plugin eval. À lancer une fois dans un terminal, sans coût : cd $(printf '%q' "$plugin") && claude plugin eval . --case 'aucun-*' --no-publish --max-cost-usd 0.01 --ablation none --runs 1 — puis répondre y." 2
    fi
    rm -f "$WATCH_LOG"
    # A case run in an empty folder, without a tool it declares, or beside a copy of itself measures
    # something other than the skill: whatever its score, the pass is not counted, and it was stopped
    # at the warning. The warning is cited, colours removed.
    if [[ -n $WATCH_WARNINGS ]]; then
      die "bloqué : claude plugin eval a averti, le passage n'est pas compté et a été arrêté à l'avertissement — un dossier vide, un outil refusé ou des cas du même nom ne mesurent ni un rouge ni un vert :
$WATCH_WARNINGS$([[ -d ${EVAL_PASS_OUTPUT[$i]} ]] && printf '\nrésultats laissés dans %s, à ne pas comparer' "${EVAL_PASS_OUTPUT[$i]}")" 2
    fi
    [[ -f ${EVAL_PASS_OUTPUT[$i]}/aggregate-result.json ]] || die "échec : aucun résultat écrit dans ${EVAL_PASS_OUTPUT[$i]}."
    verdict_cases "$plugin" "$skill" "${EVAL_PASS_OUTPUT[$i]}/aggregate-result.json"
    spent=$(LC_ALL=C awk -v s="$spent" -v c="$(jq -r '.costUsd // 0' "${EVAL_PASS_OUTPUT[$i]}/aggregate-result.json")" 'BEGIN { print s + c }')
  done
  verdict_end
}

# The verdict of a pass: a positive case must score 1.00 with a positive gap over the baseline,
# and is refused when the baseline already passes it; a negative case must score 1.00.
cmd_eval_verdict() {
  local plugin=${1:-} skill=${2:-} result=${3:-}
  [[ -n $plugin && -n $skill && -f $result ]] || die "usage : pp.sh eval-verdict PLUGIN SKILL aggregate-result.json"
  jq -e '.cases | type == "array"' "$result" >/dev/null 2>&1 || die "résultat illisible : $result"
  VERDICT_FAILING=0 VERDICT_BLOCKED=0 VERDICT_COST=0
  verdict_cases "$plugin" "$skill" "$result"
  verdict_end
}

# verdict_cases <plugin> <skill> <aggregate-result.json>: one line per case; VERDICT_FAILING,
# VERDICT_BLOCKED and VERDICT_COST accumulate over the passes of a run.
verdict_cases() {
  local plugin=$1 skill=$2 result=$3 name score delta error kind case_file
  jq -e '.cases | type == "array"' "$result" >/dev/null 2>&1 || die "résultat illisible : $result"
  if jq -e '.partial == true' "$result" >/dev/null; then
    printf 'partiel : %s ; résultats incomplets, à ne pas comparer\n' "$(jq -r '.partialReason // "raison inconnue"' "$result")"
    VERDICT_BLOCKED=1
  fi
  while IFS=$'\t' read -r name score delta error; do
    kind=aucun
    while IFS= read -r case_file; do
      jq -e --arg name "$name" '.name == $name' "$case_file" >/dev/null 2>&1 || continue
      kind=$(jq -r --arg skill "$skill" "$EVAL_CASE_KIND" "$case_file")
    done < <(eval_cases "$plugin" "$skill")
    # No sandbox, or a scaffold_script that failed: the case did not run on what it declares.
    if [[ $error =~ $EVAL_BLOCKING_ERROR ]]; then
      printf 'bloqué : %s : %s\n' "$name" "$error"
      VERDICT_BLOCKED=1
      continue
    fi
    local shown_delta="—" without=""
    if [[ $delta != null ]]; then
      shown_delta=$(LC_ALL=C awk -v d="$delta" 'BEGIN { printf "%+.2f", d }')
      without=$(LC_ALL=C awk -v s="$score" -v d="$delta" 'BEGIN { printf "%.2f", s - d }')
    fi
    score=$(LC_ALL=C awk -v s="$score" 'BEGIN { printf "%.2f", s }')
    if [[ $kind == positif && -n $without ]] && LC_ALL=C awk -v w="$without" 'BEGIN { exit !(w >= 1) }'; then
      printf 'refusé : le témoin réussit %s (WITH %s, W/OUT %s) : le cas ne prouve rien, à réécrire\n' "$name" "$score" "$without"
      VERDICT_FAILING=1
    elif LC_ALL=C awk -v s="$score" 'BEGIN { exit !(s < 1) }'; then
      printf 'rouge : %s : WITH %s, Δ %s\n' "$name" "$score" "$shown_delta"
      VERDICT_FAILING=1
    elif [[ $kind == positif ]] && { [[ -z $without ]] || LC_ALL=C awk -v d="$delta" 'BEGIN { exit !(d <= 0) }'; }; then
      printf 'non prouvé : %s : WITH %s, Δ %s : aucun écart positif avec le témoin\n' "$name" "$score" "$shown_delta"
      VERDICT_FAILING=1
    else
      printf 'ok : %s (%s) : WITH %s, Δ %s\n' "$name" "$kind" "$score" "$shown_delta"
    fi
  done < <(jq -r '.cases[] | [.name, (.aggregates.score // 0), (.aggregates.delta // "null"),
                  ([(.arms.with // [])[], (.arms.without // [])[] | .error // empty] | first // "")] | @tsv' "$result")
  VERDICT_COST=$(LC_ALL=C awk -v s="$VERDICT_COST" -v c="$(jq -r '.costUsd // 0' "$result")" 'BEGIN { print s + c }')
}

# verdict_end: the cost of the run and its verdict; exit 0 green, 1 red, 2 blocked.
verdict_end() {
  printf 'coût : %s USD\n' "$(usd "$VERDICT_COST")"
  if ((VERDICT_BLOCKED)); then printf 'verdict : bloqué\n'; exit 2; fi
  if ((VERDICT_FAILING)); then printf 'verdict : rouge\n'; exit 1; fi
  printf 'verdict : vert\n'
}

# Hooks: tool events need a matcher; Stop and SubagentStop take none; only PreToolUse and
# UserPromptSubmit can block, so only they may be fail-closed.
HOOK_EVENTS=" PreToolUse PostToolUse UserPromptSubmit Stop SubagentStop SessionStart SessionEnd Notification PreCompact "
SCOPE_WARNING="avertissement : installé pour le compte, ce hook s'appliquera à toutes les sessions, dans tous les projets ; il doit rester inerte hors de son contexte."

# hook_script <name> <event> <matcher> <mode>: the skeleton, whose input contract is already
# written and whose rule is not. A fail-closed one goes in two stages: its context, tested with
# builtins only, outside of which it lets everything through, even on an error; then its decision,
# where an error blocks. Its context is not written either: until it is, it is inert.
hook_script() {
  local name=$1 event=$2 matcher=$3 mode=$4
  printf '#!/usr/bin/env bash\n'
  printf '# %s — %s hook%s.\n' "$name" "$event" "${matcher:+ for $matcher}"
  printf '# TODO: what it checks, and the context outside of which it stays silent. Installed for the\n'
  printf '# account, it runs in every session; it assumes no order among the hooks of an event.\n'
  if [[ $mode == fail-closed ]]; then
    printf '# Fail-closed in its context: exit 2 with the reason on stderr blocks; an internal error\n'
    printf '# blocks too (jq missing, unreadable input); hooks.json sets "onFailure": "block". Outside\n'
    printf '# its context it stays silent, even on an error.\n\n'
    printf '# 1. Context, with bash builtins only, neither jq nor any other command: an error or an input\n'
    printf '# outside the context lets the call through.\n'
    printf "IFS= read -r -d '' input || true\n"
    printf '# CONTEXT: not written yet; until it is, an input is in context only when it names __CONTEXT__.\n'
    printf '[[ $input == *__CONTEXT__* ]] || exit 0\n\n'
    printf '# 2. Decision: from here on, an internal error blocks.\n'
    printf 'command -v jq >/dev/null 2>&1 || { echo "%s : jq introuvable ; blocage par précaution." >&2; exit 2; }\n' "$name"
    printf "jq -e 'type == \"object\"' >/dev/null 2>&1 <<<\"\$input\" || { echo \"%s : entrée illisible ; blocage par précaution.\" >&2; exit 2; }\n" "$name"
  else
    if [[ $event == Stop || $event == SubagentStop ]]; then
      printf '# Fail-open: never fails, every problem ends silently with exit 0 (onFailure has no effect on Stop).\n\n'
    else
      printf '# Fail-open: it always exits 0; hooks.json sets "onFailure": "continue".\n\n'
    fi
    printf 'command -v jq >/dev/null 2>&1 || exit 0\n'
    printf "IFS= read -r -d '' input || true\n"
    printf "jq -e 'type == \"object\"' >/dev/null 2>&1 <<<\"\$input\" || exit 0\n"
    if [[ $event == Stop || $event == SubagentStop ]]; then
      printf "[[ \$(jq -r '.stop_hook_active // false' <<<\"\$input\") == false ]] || exit 0\n"
    fi
  fi
  printf '\n# RULE: the rule is not written yet.\nexit 0\n'
}

# hook_test <name> <mode> <event>: the simulated-input test, its contract cases green on the
# skeleton, and a placeholder that fails until the rule's own cases replace it. A fail-closed
# hook's contract holds on both sides of its context: in it, an unreadable input or no jq blocks;
# outside it, the same pass in silence. It calls only what every harness of the model has (pass,
# fail, run_hook, expect_status, expect_blocked, finish, HOOK_STATUS, HOOK_STDERR): jq is taken
# away by an empty PATH, the skeleton calling nothing before it.
hook_test() {
  local name=$1 mode=$2 event=$3
  printf '#!/usr/bin/env bash\n'
  printf '# %s: simulated inputs, no session.\n' "$name"
  printf '# shellcheck source=../lib.sh\nsource "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"\n'
  printf 'SUITE=test_%s\nHOOK="$PLUGIN_ROOT/hooks/scripts/%s.sh"\n\n' "${name//-/_}" "$name"
  if [[ $mode == fail-closed ]]; then
    printf '# An input in the context of the hook and one outside it. Until # CONTEXT: is written in the\n'
    printf '# script, an input is in context when it names __CONTEXT__: replace both by inputs of its own.\n'
    printf "inside='{\"session_id\": \"test\", \"cwd\": \"/work/__CONTEXT__\", \"hook_event_name\": \"%s\"}'\n" "$event"
    printf "outside='{\"session_id\": \"test\", \"cwd\": \"/work/proj\", \"hook_event_name\": \"%s\"}'\n" "$event"
    printf '# quiet <label>: exit 0, nothing on stderr nor on stdout.\n'
    printf 'quiet() {\n'
    printf '  if [[ $HOOK_STATUS == 0 && -z ${HOOK_STDERR-} && -z ${HOOK_STDOUT-} ]]; then pass "$1"; else fail "$1" "exit $HOOK_STATUS ; ${HOOK_STDERR-}"; fi\n'
    printf '}\nno_jq=$(mktemp -d)\n\n'
    printf 'echo "# contrat du squelette, dans son contexte"\n'
    printf 'run_hook "$HOOK" "pas du json $inside"\nexpect_blocked "squelette, dans son contexte : entrée illisible bloquée"\n'
    printf 'run_hook "$HOOK" "$inside" PATH="$no_jq"\nexpect_blocked "squelette, dans son contexte : jq absent bloqué"\n\n'
    printf 'echo "# contrat du squelette, hors contexte : en silence, même en erreur"\n'
    printf 'run_hook "$HOOK" "pas du json $outside"\nquiet "squelette, hors contexte : entrée illisible, en silence"\n'
    printf 'run_hook "$HOOK" "$outside" PATH="$no_jq"\nquiet "squelette, hors contexte : jq absent, en silence"\nrm -rf "$no_jq"\n\n'
  else
    printf 'echo "# contrat du squelette"\n'
    printf "run_hook \"\$HOOK\" 'pas du json'\nexpect_status \"squelette : entrée illisible, exit 0\" 0\n"
    printf "no_jq=\$(mktemp -d)\nrun_hook \"\$HOOK\" '{}' PATH=\"\$no_jq\"\nrm -rf \"\$no_jq\"\nexpect_status \"squelette : jq absent, exit 0\" 0\n\n"
  fi
  printf 'echo "# règle"\n'
  printf '# Replace the rule_placeholder call by the rule'"'"'s simulated inputs: what it blocks, asks to\n'
  printf '# confirm or reports, what it lets through, and an input outside its context, where it stays silent.\n'
  printf 'rule_placeholder() { fail "règle de %s : à écrire" "remplacer rule_placeholder par les entrées simulées de la règle"; }\n' "$name"
  printf 'rule_placeholder\n\nfinish\n'
}

cmd_add_hook() {
  local plugin=${1:-} name="" event="" matcher="" mode="" timeout=10 dry=0
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --name) name=${2:-}; shift 2 ;;
      --event) event=${2:-}; shift 2 ;;
      --matcher) matcher=${2:-}; shift 2 ;;
      --mode) mode=${2:-}; shift 2 ;;
      --timeout) timeout=${2:-}; shift 2 ;;
      --dry-run) dry=1; shift ;;
      *) shift ;;
    esac
  done
  [[ -n $plugin && -n $name && -n $event && -n $mode ]] \
    || die "usage : pp.sh add-hook PLUGIN --name NOM --event ÉVÉNEMENT [--matcher FILTRE] --mode fail-open|fail-closed [--timeout S] [--dry-run]"
  need jq
  # A dry run answers before the plugin exists: the fiche quotes it (fiche-check).
  if ((!dry)) || [[ -f $plugin/.claude-plugin/plugin.json ]]; then
    [[ -f $plugin/.claude-plugin/plugin.json ]] || die "refusé : $plugin n'est pas un plugin du modèle (.claude-plugin/plugin.json absent)."
    require_model "$plugin"
  fi
  [[ $name =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "refusé : « $name » n'est pas en kebab-case."
  [[ $HOOK_EVENTS == *" $event "* ]] || die "refusé : événement inconnu « $event » ; connus :$HOOK_EVENTS."
  [[ $mode == fail-open || $mode == fail-closed ]] || die "refusé : mode « $mode » inconnu ; fail-open ou fail-closed."
  [[ $timeout =~ ^[0-9]+$ ]] || die "refusé : timeout « $timeout » invalide, en secondes."
  case $event in
    PreToolUse | PostToolUse) [[ -n $matcher ]] || die "refusé : $event exige un filtre (--matcher), la liste exacte des outils visés." ;;
    Stop | SubagentStop | UserPromptSubmit) [[ -z $matcher ]] || die "refusé : $event n'a pas de filtre." ;;
  esac
  if [[ $mode == fail-closed ]]; then
    case $event in
      PreToolUse | UserPromptSubmit) ;;
      PostToolUse) die "refusé : PostToolUse ne peut pas bloquer (l'outil a déjà agi) ; mode fail-open." ;;
      *) die "refusé : $event ne bloque pas une action, et onFailure y est sans effet sur Stop ; mode fail-open." ;;
    esac
  fi
  local script="hooks/scripts/$name.sh" test="tests/hooks/test_${name//-/_}.sh"
  [[ ! -e $plugin/$script && ! -e $plugin/$test ]] || die "refusé : le hook $name existe déjà ($script)."
  if [[ -f $plugin/hooks/hooks.json ]] && grep -qF "hooks/scripts/$name.sh" "$plugin/hooks/hooks.json"; then
    die "refusé : hooks.json câble déjà $name."
  fi

  printf '%s\n' "$SCOPE_WARNING"
  if ((dry)); then
    printf 'écrirait : %s, %s, hooks/hooks.json (%s%s, %s, timeout %s s), docs/INSTALLATION.md\n' \
      "$script" "$test" "$event" "${matcher:+ [$matcher]}" "$mode" "$timeout"
    return 0
  fi
  mkdir -p "$plugin/hooks/scripts" "$plugin/tests/hooks"
  hook_script "$name" "$event" "$matcher" "$mode" >"$plugin/$script"
  hook_test "$name" "$mode" "$event" >"$plugin/$test"
  wire_hook "$plugin" "$script" "$event" "$matcher" "$mode" "$timeout"
  note_hook "$plugin" "$name" "$event" "$matcher" "$mode"
  printf 'écrit : %s, %s, hooks/hooks.json, docs/INSTALLATION.md\n' "$script" "$test"
}

# wire_hook <plugin> <script path> <event> <matcher> <mode> <timeout>: the exec-form entry of
# hooks/hooks.json, onFailure from the mode, none on Stop.
wire_hook() {
  local plugin=$1 script=$2 event=$3 matcher=$4 mode=$5 timeout=$6 hooks_json="$1/hooks/hooks.json" current
  mkdir -p "$plugin/hooks"
  current=$(cat "$hooks_json" 2>/dev/null || echo '{"hooks": {}}')
  jq --arg event "$event" --arg matcher "$matcher" --arg path "\${CLAUDE_PLUGIN_ROOT}/$script" \
    --argjson timeout "$timeout" --arg failure "$([[ $mode == fail-closed ]] && echo block || echo continue)" '
    ({type: "command", command: "bash", args: [$path], timeout: $timeout}
      + (if $event == "Stop" or $event == "SubagentStop" then {} else {onFailure: $failure} end)) as $hook
    | .hooks[$event] = ((.hooks[$event] // []) + [(if $matcher == "" then {} else {matcher: $matcher} end) + {hooks: [$hook]}])' \
    <<<"$current" | json_layout "$hooks_json" >"$hooks_json.tmp" && mv "$hooks_json.tmp" "$hooks_json"
}

# json_layout [file]: jq's output with each array of strings on one line, as the model writes
# them ("args": ["${CLAUDE_PLUGIN_ROOT}/…"]), unless the file being rewritten spreads them over
# several lines: an addition leaves the existing lines as they were.
json_layout() {
  if [[ -f ${1:-} ]] && awk 'prev ~ /\[$/ && /^[[:space:]]*"/ { found = 1 } { prev = $0 } END { exit !found }' "$1"; then
    cat
    return
  fi
  awk '
    function flush(  i) { if (open != "") print open; for (i = 1; i <= n; i++) print item[i]; open = ""; n = 0 }
    open != "" && /^[[:space:]]*"([^"\\]|\\.)*",?$/ { item[++n] = $0; next }
    open != "" && n > 0 && /^[[:space:]]*\],?$/ {
      line = open
      for (i = 1; i <= n; i++) { v = item[i]; sub(/^[[:space:]]+/, "", v); line = line (i > 1 ? " " : "") v }
      closing = $0; sub(/^[[:space:]]+/, "", closing)
      print line closing; open = ""; n = 0; next
    }
    open != "" { flush() }
    /\[$/ { open = $0; next }
    { print }
    END { flush() }'
}

# note_hook <plugin> <name> <event> <matcher> <mode>: the hook's line in docs/INSTALLATION.md.
note_hook() {
  local installation="$1/docs/INSTALLATION.md"
  if ! grep -q '^## Portée des hooks$' "$installation" 2>/dev/null; then
    printf '\n## Portée des hooks\n\nInstallé pour le compte, chaque hook de ce plugin s'"'"'applique à toutes les sessions, dans tous les projets ; chacun reste inerte hors de son contexte.\n\n' >>"$installation"
  fi
  printf -- '- `%s` — %s%s, %s.\n' "$2" "$3" "${4:+ ($4)}" "$5" >>"$installation"
}

# Agents: tools declared one by one and known, never Agent, a reviewer that cannot write; an agent
# with a write tool or Bash is held to its folders and its allowlist by agent-scope-guard.
AGENT_MODELS=" sonnet opus haiku fable inherit "

# agent_test <plugin name> <agent> <tools> <model> <writes json> <bash json> <scoped>: the test
# that fails while the agent is absent.
agent_test() {
  printf '#!/usr/bin/env bash\n'
  printf '# agents/%s.md: present, strict header, tools %s, model %s.\n' "$2" "$3" "$4"
  printf '# shellcheck source=../lib.sh\nsource "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"\n'
  printf '# shellcheck source=../headers.sh\nsource "$(dirname "${BASH_SOURCE[0]}")/../headers.sh"\n'
  printf 'SUITE=test_agent_%s\nFILE="$PLUGIN_ROOT/agents/%s.md"\n\n' "${2//-/_}" "$2"
  printf 'if [[ ! -f $FILE ]]; then\n  fail "agents/%s.md présent" "absent"\n  finish\n  exit\nfi\n' "$2"
  printf 'pass "agents/%s.md présent"\n' "$2"
  printf 'errors=$(agent_structure_errors "$FILE")\n'
  printf '[[ -z $errors ]] && pass "en-tête strict" || fail "en-tête strict" "$errors"\n'
  printf 'read_frontmatter "$FILE"\n'
  printf "tools=\$(tr ',' '\\\\n' <<<\"\${FM[tools]-}\" | sed 's/ //g' | sort | paste -sd, -)\n"
  printf '[[ $tools == "%s" ]] && pass "outils : %s" || fail "outils : %s" "$tools"\n' \
    "$(tr ',' '\n' <<<"$3" | sed 's/ //g' | sort | paste -sd, -)" "$3" "$3"
  printf '[[ ${FM[model]-} == %s ]] && pass "modèle : %s" || fail "modèle : %s" "${FM[model]-absent}"\n' "$4" "$4" "$4"
  if [[ $7 == 1 ]]; then
    printf "jq -e --arg a %q '.[\$a] == {write: %s, bash: %s}' \"\$PLUGIN_ROOT/hooks/agent-scope.json\" >/dev/null 2>&1 \\\\\n" \
      "$1:$2" "$5" "$6"
    printf '  && pass "portée déclarée au garde" || fail "portée déclarée au garde"\n'
  fi
  printf '\nfinish\n'
}

cmd_add_agent() {
  local plugin=${1:-} name="" tool_list="" model="" writes="" allow="" test_only=0 tool
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --name) name=${2:-}; shift 2 ;;
      --tools) tool_list=${2:-}; shift 2 ;;
      --model) model=${2:-}; shift 2 ;;
      --writes) writes=${2:-}; shift 2 ;;
      --bash) allow=${2:-}; shift 2 ;;
      --test-only) test_only=1; shift ;;
      *) shift ;;
    esac
  done
  [[ -n $plugin && -n $name && -n $tool_list && -n $model ]] \
    || die "usage : pp.sh add-agent PLUGIN --name NOM --tools \"Read, Grep\" --model MODÈLE [--writes \"docs/,test/\"] [--bash \"git diff,git log\"] [--test-only]"
  need jq
  [[ -f $plugin/.claude-plugin/plugin.json ]] || die "refusé : $plugin n'est pas un plugin du modèle (.claude-plugin/plugin.json absent)."
  require_model "$plugin"
  [[ $name =~ ^[a-z0-9][a-z0-9-]{1,48}[a-z0-9]$ && $name != *--* ]] \
    || die "refusé : nom « $name » : 3 à 50 caractères en kebab-case, commençant et finissant par une lettre ou un chiffre."
  local -a list
  local writer=0 shell=0
  IFS=',' read -ra list <<<"$tool_list"
  for tool in "${list[@]}"; do
    tool=${tool// /}
    [[ $tool != Agent ]] || die "refusé : l'outil Agent est interdit, un agent du plugin ne lance pas d'agent."
    [[ $KNOWN_TOOLS == *" $tool "* ]] || die "refusé : outil inconnu : $tool."
    if [[ $tool =~ ^(Write|Edit|NotebookEdit)$ ]]; then
      [[ $name != *review* ]] || die "refusé : un relecteur n'a ni Write ni Edit ($tool)."
      writer=1
    fi
    # Monitor runs a shell command too: same allowlist, same guard.
    [[ $tool != Bash && $tool != Monitor ]] || shell=1
  done
  [[ $AGENT_MODELS == *" $model "* || $model == claude-* ]] || die "refusé : model « $model » inconnu ; connus :$AGENT_MODELS, ou un identifiant claude-…"
  ((writer == 0)) || [[ -n $writes ]] || die "refusé : un agent qui écrit déclare ses dossiers d'écriture (--writes \"docs/\")."
  ((shell == 0)) || [[ -n $allow ]] || die "refusé : un agent qui a Bash ou Monitor déclare sa liste blanche (--bash \"git diff,git log\")."
  ((writer == 1)) || [[ -z $writes ]] || die "refusé : --writes sans outil d'écriture dans --tools."
  [[ /${writes//,//,/}/ != */../* && ,$writes != *,/* ]] || die "refusé : dossier d'écriture qui remonte (..) ou absolu : $writes."
  local file="agents/$name.md" test="tests/static/test_agent_${name//-/_}.sh"
  [[ ! -e $plugin/$file ]] || die "refusé : l'agent $name existe déjà ($file)."
  ((test_only == 0)) || [[ ! -e $plugin/$test ]] || die "refusé : le test $test existe déjà."

  local plugin_name writes_json bash_json scoped=0
  plugin_name=$(jq -r '.name' "$plugin/.claude-plugin/plugin.json")
  writes_json=$(tr ',' '\n' <<<"$writes" | sed 's/^ *//; s/ *$//' | grep . | jq -Rsc 'split("\n") | map(select(length > 0))')
  bash_json=$(tr ',' '\n' <<<"$allow" | sed 's/^ *//; s/ *$//' | grep . | jq -Rsc 'split("\n") | map(select(length > 0))')
  ((writer == 0 && shell == 0)) || scoped=1
  # A scope guard the plugin wrote itself knows its agents by name and would block
  # this one: declaring its scope there means editing the plugin's content.
  local own_guard
  if ((scoped)); then
    own_guard=$(grep -l 'agent_type' "$plugin"/hooks/scripts/*.sh 2>/dev/null | while IFS= read -r f; do
      grep -q 'agent-scope\.json' "$f" || printf '%s\n' "${f#"$plugin"/}"
    done | head -n 1)
    [[ -z $own_guard ]] || die "refusé : le garde de portée de ce plugin ($own_guard) ne lit pas hooks/agent-scope.json ; donner une portée à $name toucherait à son contenu. Un agent en lecture seule (Read, Grep, Glob) s'ajoute sans garde."
  fi
  local helper=""
  if [[ ! -e $plugin/$test ]]; then
    mkdir -p "$plugin/tests/static"
    agent_test "$plugin_name" "$name" "$tool_list" "$model" "$writes_json" "$bash_json" "$scoped" >"$plugin/$test"
    # The test reads headers with plugin-plugin's strict parser, absent from a harness it did not write.
    if [[ ! -f $plugin/tests/headers.sh ]]; then
      cp "$PP_ROOT/tests/headers.sh" "$plugin/tests/headers.sh"
      helper=", tests/headers.sh (aide de test absente)"
    fi
  fi
  if ((test_only)); then
    printf 'écrit : %s%s (le test de l'"'"'agent, rouge tant que %s manque)\n' "$test" "$helper" "$file"
    return 0
  fi

  local guard="hooks/scripts/agent-scope-guard.sh"
  if ((scoped)) && [[ ! -e $plugin/$guard ]]; then
    printf '%s\n' "$SCOPE_WARNING"
    mkdir -p "$plugin/hooks/scripts" "$plugin/tests/hooks"
    sed "s/__PLUGIN__/$plugin_name/" "$PP_ROOT/scripts/scaffold/agent-scope/agent-scope-guard.sh" >"$plugin/$guard"
    cp "$PP_ROOT/scripts/scaffold/agent-scope/test_agent_scope_guard.sh" "$plugin/tests/hooks/"
    wire_hook "$plugin" "$guard" PreToolUse "Edit|Write|NotebookEdit|Bash|Monitor" fail-closed 10
    note_hook "$plugin" agent-scope-guard PreToolUse "Edit|Write|NotebookEdit|Bash|Monitor" fail-closed
  fi
  if ((scoped)); then
    local scope_file="$plugin/hooks/agent-scope.json"
    jq --arg agent "$plugin_name:$name" --argjson write "$writes_json" --argjson bash "$bash_json" \
      '.[$agent] = {write: $write, bash: $bash}' <<<"$(cat "$scope_file" 2>/dev/null || echo '{}')" | json_layout "$scope_file" >"$scope_file.tmp" \
      && mv "$scope_file.tmp" "$scope_file"
  fi
  mkdir -p "$plugin/agents"
  {
    printf -- '---\nname: %s\ndescription: "Use this agent when TODO; not for TODO."\ntools: %s\nmodel: %s\n---\n\n' "$name" "$tool_list" "$model"
    printf '## Responsibilities\n\nTODO: the one bounded task this agent does for the main session.\n\n'
    printf '## Approach\n\nTODO: the steps, in order.'
    if ((scoped)); then
      printf ' Scope, enforced by the agent-scope-guard hook: %s; %s.' \
        "$(jq -r 'if length == 0 then "writes nothing" else "writes only under " + (map("`\(.)`") | join(", ")) end' <<<"$writes_json")" \
        "$(jq -r 'if length == 0 then "no Bash" else "Bash only " + (map("`\(.)`") | join(", ")) end' <<<"$bash_json")"
    fi
    printf '\n\n## Output format\n\nEnd with this report, and nothing after it:\n\n'
    printf 'STATUS: done | blocked | failed\nFILES_CHANGED: <paths, or none>\nCOMMANDS_RUN: <command → exit code, one per line, or none>\nOPEN_QUESTIONS: <questions for the main session, or none>\n'
  } >"$plugin/$file"
  printf 'écrit : %s%s%s\n' "$file" "$( ((scoped)) && echo ", hooks/agent-scope.json")" "$helper"
}

# MCP: an existing server declared in .mcp.json, never its code — local through a bash launcher of
# scripts/, remote in HTTPS or WSS — with the user's values as ${VAR}, by the rules of tests/mcp.sh.

# mcp_test <server> <entry>: the test that fails while .mcp.json does not declare the server.
mcp_test() {
  local variables
  variables=$(mcp_variables "$2" | paste -sd' ' -)
  printf '#!/usr/bin/env bash\n'
  printf '# .mcp.json: the %s server, declared as pp.sh add-mcp wrote it; its variables in the README.\n' "$1"
  printf '# shellcheck source=../lib.sh\nsource "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"\n'
  printf 'SUITE=test_mcp_%s\nMCP="$PLUGIN_ROOT/.mcp.json"\n\n' "${1//-/_}"
  printf "if ! jq -e --arg s %s '.mcpServers[\$s]' \"\$MCP\" >/dev/null 2>&1; then\n" "$1"
  printf '  fail "serveur %s déclaré" ".mcp.json absent, ou sans le serveur %s"\n  finish\n  exit\nfi\n' "$1" "$1"
  printf 'pass "serveur %s déclaré"\n' "$1"
  printf "want=\$(cat <<'JSON'\n%s\nJSON\n)\n" "$2"
  printf "jq -e --arg s %s --argjson want \"\$want\" '.mcpServers[\$s] == \$want' \"\$MCP\" >/dev/null \\\\\n" "$1"
  printf '  && pass "déclaration de %s" || fail "déclaration de %s" "$(jq -c --arg s %s '"'"'.mcpServers[$s]'"'"' "$MCP")"\n' "$1" "$1" "$1"
  if [[ -n $variables ]]; then
    printf 'for var in %s; do\n' "$variables"
    printf '  grep -qF "\\`$var\\`" "$PLUGIN_ROOT/README.md" && pass "README : $var documentée" || fail "README : $var documentée"\ndone\n'
  fi
  printf '\nfinish\n'
}

# readme_mcp <plugin>: the « Serveurs MCP » section of README.md, rewritten from .mcp.json, before
# « ## Tests », or at the end.
readme_mcp() {
  local plugin=$1 readme="$1/README.md" section server entry where variables
  section=$(mktemp)
  {
    cat <<'TEXT'
## Serveurs MCP

Déclarés dans `.mcp.json`, sans rien installer : chaque valeur vient de l'environnement de l'utilisateur, en `${VAR}`. Un skill qui dépend d'un serveur a besoin d'une doublure dans `evals/mocks/<serveur>/` pour être évalué ; sans elle, le serveur n'est pas démarré pendant une évaluation.

TEXT
    while IFS= read -r server; do
      entry=$(jq -c --arg s "$server" '.mcpServers[$s]' "$plugin/.mcp.json")
      if jq -e 'has("url")' <<<"$entry" >/dev/null; then
        where="distant, \`$(jq -r '.url' <<<"$entry")\`"
      else
        where="local, lancé par \`$(jq -r '.args[0] | ltrimstr("${CLAUDE_PLUGIN_ROOT}/")' <<<"$entry")\`"
      fi
      variables=$(mcp_variables "$entry" | sed 's/.*/`&`/' | paste -sd, - | sed 's/,/, /g')
      printf -- "- \`%s\` — %s ; variables : %s ; doublure d'évaluation : \`evals/mocks/%s/\`.\n" \
        "$server" "$where" "${variables:-aucune}" "$server"
    done < <(jq -r '.mcpServers | keys_unsorted[]' "$plugin/.mcp.json")
  } >"$section"
  touch "$readme"
  awk -v section="$section" '
    function emit(  line) { while ((getline line < section) > 0) print line; close(section); print ""; done = 1 }
    /^## Serveurs MCP$/ { skip = 1; next }
    skip && /^## / { skip = 0 }
    skip { next }
    /^## Tests$/ && !done { emit() }
    { print }
    END { if (!done) { print ""; emit() } }' "$readme" >"$readme.tmp" && mv "$readme.tmp" "$readme"
  rm -f "$section"
}

cmd_add_mcp() {
  local plugin=${1:-} name="" launcher="" url="" args="" envs="" test_only=0 item type entry error variables
  local -a headers=() names=()
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --name) name=${2:-}; shift 2 ;;
      --launcher) launcher=${2:-}; shift 2 ;;
      --url) url=${2:-}; shift 2 ;;
      --args) args=${2:-}; shift 2 ;;
      --env) envs=${2:-}; shift 2 ;;
      --header) headers+=("${2:-}"); shift 2 ;;
      --test-only) test_only=1; shift ;;
      *) shift ;;
    esac
  done
  [[ -n $plugin && -n $name && -n $launcher$url && (-z $launcher || -z $url) ]] \
    || die "usage : pp.sh add-mcp PLUGIN --name NOM (--launcher scripts/NOM.sh [--args A,…] [--env VAR,…] | --url https://…|wss://… [--header 'Nom=valeur']…) [--test-only]"
  need jq
  [[ -f $plugin/.claude-plugin/plugin.json ]] || die "refusé : $plugin n'est pas un plugin du modèle (.claude-plugin/plugin.json absent)."
  require_model "$plugin"
  [[ $name =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "refusé : « $name » n'est pas en kebab-case."
  if [[ -e $plugin/.mcp.json ]]; then
    jq -e '.mcpServers | type == "object"' "$plugin/.mcp.json" >/dev/null 2>&1 || die "refusé : $plugin/.mcp.json illisible, sans enveloppe « mcpServers »."
    jq -e --arg s "$name" '.mcpServers | has($s)' "$plugin/.mcp.json" >/dev/null && die "refusé : le serveur $name est déjà déclaré dans .mcp.json."
  fi
  if [[ -n $launcher ]]; then
    ((${#headers[@]} == 0)) || die "refusé : --header ne vaut que pour un serveur distant (--url)."
    launcher=${launcher#'${CLAUDE_PLUGIN_ROOT}/'}
    [[ $launcher =~ ^scripts/[A-Za-z0-9_-][A-Za-z0-9_.-]*\.sh$ ]] \
      || die "refusé : lanceur « $launcher » : un script bash du plugin, scripts/<nom>.sh, que la déclaration lance par bash depuis \${CLAUDE_PLUGIN_ROOT} ; le code d'un serveur n'est pas écrit ici."
    [[ -f $plugin/$launcher ]] || die "refusé : lanceur absent : $launcher n'existe pas dans $plugin."
    launcher="\${CLAUDE_PLUGIN_ROOT}/$launcher"
    [[ -z $envs ]] || IFS=',' read -ra names <<<"$envs"
    for item in ${names[@]+"${names[@]}"}; do
      [[ $item =~ ^[A-Z_][A-Z0-9_]*$ ]] \
        || die "refusé : variable « $item » : un nom en majuscules, chiffres et _, dont la valeur vient de l'environnement de l'utilisateur, en \${NOM}."
    done
    entry=$(jq -nc --arg launcher "$launcher" --arg args "$args" --arg envs "$envs" '
      {command: "bash", args: ([$launcher] + ($args | split(",") | map(select(length > 0))))}
      + (if $envs == "" then {} else {env: ($envs | split(",") | map({key: ., value: "${\(.)}"}) | from_entries)} end)')
  else
    [[ -z $envs && -z $args ]] || die "refusé : --env et --args ne valent que pour un serveur local (--launcher) ; un serveur distant reçoit ses valeurs par --header."
    case $url in
      https://*) type=http ;;
      wss://*) type=ws ;;
      *) die "refusé : adresse « $url » : un serveur distant en HTTPS ou WSS seulement." ;;
    esac
    for item in ${headers[@]+"${headers[@]}"}; do
      [[ $item =~ ^[A-Za-z0-9-]+=.+$ ]] || die "refusé : en-tête « $item » : Nom=valeur attendu."
    done
    entry=$(jq -nc --arg type "$type" --arg url "$url" '{type: $type, url: $url}
      + (if ($ARGS.positional | length) == 0 then {}
         else {headers: ($ARGS.positional | map(capture("^(?<key>[^=]+)=(?<value>.*)$")) | from_entries)} end)' \
      --args ${headers[@]+"${headers[@]}"})
  fi
  for error in "$(mcp_variable_error "$entry")" "$(mcp_secret_error "$entry")" "$(mcp_install_error "$entry" "$plugin")"; do
    [[ -z $error ]] || die "refusé : $error ; rien n'a été écrit."
  done

  local test="tests/static/test_mcp_${name//-/_}.sh"
  ((test_only == 0)) || [[ ! -e $plugin/$test ]] || die "refusé : le test $test existe déjà."
  if [[ ! -e $plugin/$test ]]; then
    mkdir -p "$plugin/tests/static"
    mcp_test "$name" "$entry" >"$plugin/$test"
  fi
  if ((test_only)); then
    printf "écrit : %s (le test du serveur, rouge tant que .mcp.json ne le déclare pas)\n" "$test"
    return 0
  fi
  jq --arg s "$name" --argjson entry "$entry" '.mcpServers[$s] = $entry' \
    <<<"$(cat "$plugin/.mcp.json" 2>/dev/null || echo '{"mcpServers": {}}')" | json_layout "$plugin/.mcp.json" >"$plugin/.mcp.json.tmp" \
    && mv "$plugin/.mcp.json.tmp" "$plugin/.mcp.json"
  readme_mcp "$plugin"
  variables=$(mcp_variables "$entry" | paste -sd, - | sed 's/,/, /g')
  printf 'écrit : .mcp.json (serveur %s), README.md (section « Serveurs MCP »)\n' "$name"
  printf "variables à définir par l'utilisateur : %s\n" "${variables:-aucune}"
  printf "rappel : un skill qui dépend du serveur %s a besoin d'une doublure dans evals/mocks/%s/ pour être évalué ; sans elle, le serveur n'est pas démarré pendant une évaluation.\n" "$name" "$name"
}

# Scripts: a tool of scripts/, which a component cites by ${CLAUDE_PLUGIN_ROOT}/…; until one does,
# its # CALLER: mark names that component, the plugin's test_paths skips it and a release refuses
# it (MODEL.md, R12).
CALLER_FORM='^(skills/[^/]+/SKILL\.md|agents/[^/]+\.md|hooks/scripts/[^/]+\.sh|\.mcp\.json)$'

# script_skeleton <name> <caller>: the script, whose header and subcommands are not written, which
# refuses every call by its usage.
script_skeleton() {
  printf '#!/usr/bin/env bash\n'
  printf '# %s.sh — TODO: what it does, for the component that calls it.\n' "$1"
  printf '#   %s.sh <subcommand> <arguments>   TODO: each subcommand, what it reads, what it writes\n' "$1"
  printf '# Exit codes: 0 done; 1 refused, or failed, the reason on stderr; 2 a prerequisite missing.\n'
  printf '# CALLER: %s\n' "$2"
  printf '# The component that will cite this script. Until it does, the suite skips the script as under\n'
  printf '# construction and a release refuses it; once it does, this mark no longer counts.\n\n'
  printf "die() { printf '%s.sh : %%s\\\\n' \"\$1\" >&2; exit \"\${2:-1}\"; }\n" "$1"
  printf 'need() { command -v "$1" >/dev/null 2>&1 || die "bloqué : $1 introuvable." 2; }\n'
  printf 'usage() { die "usage : %s.sh TODO"; }\n\n' "$1"
  printf '# TODO: one branch per subcommand, its work in a function above.\n'
  printf 'case ${1:-} in\n  *) usage ;;\nesac\n'
}

# script_test <name>: the script's test, its contract green on the skeleton, and a placeholder that
# fails until the script's own cases replace it. It calls only what every harness of the model has
# (pass, fail, finish, PLUGIN_ROOT), and runs the script with bash, as its callers do.
script_test() {
  printf '#!/usr/bin/env bash\n'
  printf '# scripts/%s.sh: run with bash, as its callers run it, without a session.\n' "$1"
  printf '# shellcheck source=../lib.sh\nsource "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"\n'
  printf 'SUITE=test_script_%s\nSCRIPT="$PLUGIN_ROOT/scripts/%s.sh"\n\n' "${1//-/_}" "$1"
  printf '# run_script <args...>: STATUS, STDOUT and STDERR of the script run by bash; SCRIPT_ENV holds\n'
  printf '# assignments for the run — a PATH with doubles of the commands it calls, a fixed clock.\n'
  printf 'SCRIPT_ENV=()\nrun_script() {\n  local out err\n  out=$(mktemp) err=$(mktemp)\n'
  printf '  env ${SCRIPT_ENV[@]+"${SCRIPT_ENV[@]}"} "$BASH" "$SCRIPT" "$@" >"$out" 2>"$err"\n'
  printf '  STATUS=$?\n  STDOUT=$(<"$out") STDERR=$(<"$err")\n  rm -f "$out" "$err"\n}\n\n'
  printf 'echo "# contrat du squelette"\n'
  printf '# A refusal exits 1, its reason on stderr (MODEL.md, R9). A script that takes no subcommand, such\n'
  printf '# as the launcher of an MCP server, replaces this case by its own refusal.\n'
  printf 'run_script __inconnu__\n'
  printf 'if [[ $STATUS == 1 && -n $STDERR && -z $STDOUT ]]; then pass "appel inconnu : refusé, exit 1, raison sur stderr"\n'
  printf 'else fail "appel inconnu : refusé, exit 1, raison sur stderr" "exit $STATUS ; stdout : ${STDOUT:0:200} ; stderr : ${STDERR:0:200}"; fi\n\n'
  printf 'echo "# cas"\n'
  printf '# Replace the case_placeholder call by the calls of the script and what each must give: its exit\n'
  printf '# code, its output, the files it writes; doubles of the commands it runs go in SCRIPT_ENV.\n'
  printf 'case_placeholder() { fail "cas de %s : à écrire" "remplacer case_placeholder par les appels du script et ce qu'"'"'ils rendent"; }\n' "$1"
  printf 'case_placeholder\n\nfinish\n'
}

cmd_add_script() {
  local plugin=${1:-} name="" caller=""
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --name) name=${2:-}; shift 2 ;;
      --caller) caller=${2:-}; shift 2 ;;
      *) shift ;;
    esac
  done
  [[ -n $plugin && -n $name && -n $caller ]] \
    || die "usage : pp.sh add-script PLUGIN --name NOM --caller skills/SKILL/SKILL.md|agents/AGENT.md|hooks/scripts/HOOK.sh|.mcp.json"
  need jq
  [[ -f $plugin/.claude-plugin/plugin.json ]] || die "refusé : $plugin n'est pas un plugin du modèle (.claude-plugin/plugin.json absent)."
  require_model "$plugin"
  [[ $name =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "refusé : « $name » n'est pas en kebab-case."
  [[ $caller =~ $CALLER_FORM ]] \
    || die "refusé : appelant « $caller » : le composant qui citera le script, skills/<skill>/SKILL.md, agents/<agent>.md, hooks/scripts/<hook>.sh ou .mcp.json."
  local script="scripts/$name.sh" test="tests/static/test_script_${name//-/_}.sh"
  [[ ! -e $plugin/$script ]] || die "refusé : le script $script existe déjà."
  [[ ! -e $plugin/$test ]] || die "refusé : le test $test existe déjà."

  if [[ -f $plugin/tests/static/test_paths.sh ]] && ! grep -qF '# CALLER:' "$plugin/tests/static/test_paths.sh"; then
    printf "avertissement : la copie de tests/static/test_paths.sh de ce plugin ne connaît pas la marque # CALLER: ; sa suite restera rouge jusqu'à ce que %s cite \${CLAUDE_PLUGIN_ROOT}/%s.\n" "$caller" "$script"
  fi
  mkdir -p "$plugin/scripts" "$plugin/tests/static"
  script_skeleton "$name" "$caller" >"$plugin/$script"
  script_test "$name" >"$plugin/$test"
  printf 'écrit : %s, %s\n' "$script" "$test"
}

# uncited_scripts <dir>: each script of scripts/ — a .sh, or a tool without extension — that no
# component cites by ${CLAUDE_PLUGIN_ROOT}/…, one per line, with the caller its # CALLER: mark names.
uncited_scripts() {
  local dir=$1 file rel caller
  local -a citers
  shopt -s nullglob
  citers=("$dir"/skills/*/SKILL.md "$dir"/agents/*.md "$dir"/hooks/hooks.json "$dir"/hooks/scripts/*.sh "$dir"/.mcp.json)
  for file in "$dir"/scripts/*; do
    [[ -f $file ]] || continue
    [[ $file == *.sh ]] || { [[ ${file##*/} != *.* && $(head -c 2 "$file") == '#!' ]] || continue; }
    rel=${file#"$dir"/}
    grep -qF "\${CLAUDE_PLUGIN_ROOT}/$rel" "${citers[@]}" /dev/null 2>/dev/null && continue
    caller=$(sed -n 's/^# CALLER: *//p' "$file" | head -n 1)
    printf '%s%s\n' "$rel" "${caller:+ (appelant annoncé : $caller)}"
  done
  shopt -u nullglob
}

# Out of scope (PRD, « Hors périmètre ») : each refusal names its reason and what would reopen it.
cmd_out_of_scope() {
  local cli="rouvert au premier plugin qui a besoin d'un système sans ligne de commande, ou d'un channel"
  case ${1:-} in
    mcp-code) die "refusé : écrire le code d'un serveur MCP est hors périmètre ; plugin-plugin déclare un serveur existant (add-mcp), il n'en écrit pas ; $cli." ;;
    channel) die "refusé : un channel est hors périmètre ; il exige le code d'un serveur MCP écrit pour le plugin ; $cli." ;;
    lsp) die "refusé : la déclaration d'un serveur de langage est hors périmètre de la v0.1 ; rouvert en v0.2, où elle est prévue." ;;
    output-style) die "refusé : un style de sortie est hors périmètre ; il ne se prouve qu'en session, aucun test déterministe ne le couvre, et aucun besoin ne l'a demandé ; rouvert par une révision du PRD, sur un besoin réel." ;;
    command) die "refusé : une commande classique (commands/) est une forme ancienne, exclue par le PRD ; rouvert : jamais, un skill la remplace et s'invoque déjà par /<plugin>:<skill>." ;;
    plugin-option) die "refusé : une option de plugin est hors périmètre ; compte, marketplace et langue des messages restent écrits en dur ; rouvert par une révision du PRD, le jour où un plugin doit se régler par utilisateur." ;;
    plugin-dependency) die "refusé : une dépendance entre plugins est hors périmètre ; un plugin du modèle s'installe et fonctionne seul ; rouvert par une révision du PRD, quand un plugin ne peut pas fonctionner sans un autre plugin." ;;
    *) die "usage : pp.sh out-of-scope mcp-code | channel | lsp | output-style | command | plugin-option | plugin-dependency" ;;
  esac
}

# Release. The rehearsal checks, computes, drafts and announces every gesture, and sends nothing:
# the version, the CHANGELOG entry, the suite and the tag are tried on a throwaway clone, GitHub is
# only read, and the plugin's own folder is left as it was.
SEMVER='^[0-9]+\.[0-9]+\.[0-9]+$'
MAX_ALWAYS_ON_TOKENS=1000
# plugin.json's description is the only source of the descriptions on GitHub and in the marketplace
# (decision h); GitHub takes 350 characters at most. The README carries the version in this line.
MAX_DESCRIPTION=350
README_VERSION='Version \*\*[0-9]+\.[0-9]+\.[0-9]+\*\*'

# shell_word <arg>: the argument as it is typed in an announced command.
shell_word() {
  if [[ $1 =~ ^[A-Za-z0-9_./:@%+=,-]+$ ]]; then printf '%s' "$1"
  elif [[ $1 != *[\"\$\`\\!]* ]]; then printf '"%s"' "$1"
  else printf "'%s'" "${1//\'/\'\\\'\'}"; fi
}

# last_release <dir> <name>: "version<TAB>tag" of the newest {name}--vX.Y.Z tag, or of a former
# vX.Y.Z one, which is read and never touched; nothing before a first publication.
last_release() {
  git -C "$1" tag -l | sed -nE "s/^($2--v|v)([0-9]+\.[0-9]+\.[0-9]+)$/\2\t&/p" | sort -t$'\t' -k1,1V | tail -n 1
}

# components_at <dir> <rev>: the components of the plugin at that commit, one "kind name" per line.
# A hook is named by its script: args[0] in exec form; in shell form, the last word of the command
# that holds a path, quotes removed.
components_at() {
  {
    git -C "$1" ls-tree -r --name-only "$2" -- skills agents 2>/dev/null |
      sed -nE 's|^skills/([^/]+)/SKILL\.md$|skill \1|p; s|^agents/([^/]+)\.md$|agent \1|p'
    git -C "$1" show "$2:hooks/hooks.json" 2>/dev/null |
      jq -r '.hooks[]?[]?.hooks[]? | (.args[0] // .command // empty) | gsub("[\"'"'"']"; "") | split(" ")
        | map(select(length > 0)) | ((map(select(contains("/"))) | last) // last // empty)
        | split("/") | last | sub("\\.sh$"; "") | "hook \(.)"' 2>/dev/null
    git -C "$1" show "$2:.mcp.json" 2>/dev/null | jq -r '(.mcpServers // {}) | keys[] | "serveur MCP \(.)"' 2>/dev/null
  } | sort -u
}

# change_nature <dir> <tag or "">: NATURE (first, major, minor, patch or none), NATURE_TEXT, and the
# components ADDED and REMOVED since the tag. A removed component breaks what used it.
change_nature() {
  local dir=$1 tag=$2 before="" after list
  [[ -z $tag ]] || before=$(components_at "$dir" "$tag")
  after=$(components_at "$dir" HEAD)
  REMOVED=$(comm -23 <(grep . <<<"$before") <(grep . <<<"$after"))
  ADDED=$(comm -13 <(grep . <<<"$before") <(grep . <<<"$after"))
  if [[ -z $tag ]]; then
    NATURE=first NATURE_TEXT="première publication"
  elif [[ -n $REMOVED ]]; then
    list=$(paste -sd, - <<<"$REMOVED" | sed 's/,/, /g')
    NATURE=major NATURE_TEXT="majeure : $( (($(grep -c . <<<"$REMOVED") > 1)) && echo "composants retirés" || echo "composant retiré") : $list"
  elif [[ -n $ADDED ]]; then
    list=$(paste -sd, - <<<"$ADDED" | sed 's/,/, /g')
    NATURE=minor NATURE_TEXT="mineure : $( (($(grep -c . <<<"$ADDED") > 1)) && echo "composants ajoutés" || echo "composant ajouté") : $list"
  elif ! git -C "$dir" diff --quiet "$tag" HEAD -- . ':(exclude).plugin-plugin'; then
    NATURE=patch NATURE_TEXT="correctif : aucun composant ajouté ni retiré"
  else
    NATURE=none NATURE_TEXT="aucun changement"
  fi
}

bump_rank() { case $1 in patch) echo 1 ;; minor) echo 2 ;; major) echo 3 ;; esac; }
bump_word() { case $1 in patch) echo correctif ;; minor) echo mineure ;; major) echo majeure ;; esac; }
# bump <version> <patch|minor|major>
bump() {
  local major minor patch
  IFS=. read -r major minor patch <<<"$1"
  case $2 in
    major) printf '%d.0.0' $((major + 1)) ;;
    minor) printf '%d.%d.0' "$major" $((minor + 1)) ;;
    patch) printf '%d.%d.%d' "$major" "$minor" $((patch + 1)) ;;
  esac
}

# plugin_cost <dir> <name>: COST_TOTAL (always-on tokens), COST_ROWS ("component<TAB>always-on<TAB>
# on-invoke" per skill or agent) and COST_SUMMARY, as claude plugin details reports them.
plugin_cost() {
  local output
  output=$(claude --plugin-dir "$1" plugin details "$2" 2>&1) || return 1
  COST_TOTAL=$(sed -n 's/.*Always-on:[[:space:]]*~\([0-9.,]*k\{0,1\}\) tok.*/\1/p' <<<"$output" | head -n 1 | tr -d ,)
  COST_TOTAL=$(awk -v t="$COST_TOTAL" 'BEGIN { if (t == "") exit; n = t + 0; if (t ~ /k$/) n *= 1000; printf "%d", n }')
  [[ -n $COST_TOTAL ]] || return 1
  COST_ROWS=$(awk '/^Per-component/ { table = 1; next } table && $1 == "component" { rows = 1; next }
    rows && NF == 0 { exit } rows && NF >= 3 { print $1 "\t" $2 "\t" $3 }' <<<"$output")
  COST_SUMMARY="~$COST_TOTAL tokens"
  [[ -z $COST_ROWS ]] || COST_SUMMARY+=" — $(awk -F'\t' '{ printf "%s%s %s", (NR > 1 ? ", " : ""), $1, $2 }' <<<"$COST_ROWS")"
}

# The budget of a component (docs/MODEL.md, R16): permanent, its description; on invoke, its body.
BUDGET_ALWAYS=150
BUDGET_INVOKE=5000
BUDGET_DESCRIPTION=500
# Beyond this many lines, a section of a skill's body is detail that reference/ can hold.
ECONOMY_SECTION_LINES=40
# A paragraph this long, found in two skills, is worth sharing.
ECONOMY_PARAGRAPH_CHARS=120

# tokens_of <~N | ~N.Nk>: the count plugin details rounds.
tokens_of() { awk -v t="${1#\~}" 'BEGIN { gsub(/,/, "", t); n = t + 0; if (t ~ /k$/) n *= 1000; printf "%d", n }'; }

# component_file <plugin> <component>: its kind and file, « skill<TAB>path » or « agent<TAB>path ».
component_file() {
  if [[ -f $1/skills/$2/SKILL.md ]]; then printf 'skill\t%s' "$1/skills/$2/SKILL.md"
  elif [[ -f $1/agents/$2.md ]]; then printf 'agent\t%s' "$1/agents/$2.md"
  else printf 'composant\t'
  fi
}

# cost <plugin>: the cost of each component, measured by claude plugin details, against its budget;
# alerts, never a failure. A skill set to disable-model-invocation has no description in context
# (fact skill-disable-model-invocation-not-in-context), whatever plugin details counts.
cmd_cost() {
  local plugin=${1:-} name comp always invoke a i kind file line hidden=0 alerts=0 chars
  local -a lines=()
  [[ -n $plugin ]] || die "usage : pp.sh cost PLUGIN"
  need jq
  name=$(jq -r '.name // empty | strings' "$plugin/.claude-plugin/plugin.json" 2>/dev/null)
  [[ -n $name ]] || die "refusé : $plugin n'est pas un plugin (.claude-plugin/plugin.json sans nom)."
  need claude
  plugin_cost "$plugin" "$name" || die "bloqué : claude plugin details n'a pas donné de coût pour $plugin." 2
  while IFS=$'\t' read -r comp always invoke; do
    [[ -n $comp ]] || continue
    a=$(tokens_of "$always") i=$(tokens_of "$invoke")
    IFS=$'\t' read -r kind file < <(component_file "$plugin" "$comp")
    line="- $kind $comp : permanent ~$a"
    declare -gA FM=()
    [[ -n $file ]] && read_frontmatter "$file" 2>/dev/null
    if [[ $kind == skill && ${FM[disable-model-invocation]-} == true ]]; then
      hidden=$((hidden + a))
      line+=", hors contexte (disable-model-invocation)"
    elif ((a > BUDGET_ALWAYS)); then
      line+=" — alerte : au-delà de $BUDGET_ALWAYS"
      alerts=$((alerts + 1))
    fi
    line+=" ; à l'appel ~$i"
    if ((i > BUDGET_INVOKE)); then line+=" — alerte : au-delà de $BUDGET_INVOKE"; alerts=$((alerts + 1)); fi
    if [[ -n ${FM[description]+set} ]]; then
      chars=${#FM[description]}
      line+=" ; description $chars caractères"
      if ((chars > BUDGET_DESCRIPTION)); then line+=" — alerte : au-delà de $BUDGET_DESCRIPTION, plus court si possible (R18)"; alerts=$((alerts + 1)); fi
    fi
    lines+=("$line")
  done <<<"$COST_ROWS"
  printf 'coût : %s — permanent ~%d tokens selon plugin details, ~%d en contexte (disable-model-invocation déduit)\n' \
    "$name" "$COST_TOTAL" "$((COST_TOTAL - hidden))"
  ((${#lines[@]} == 0)) || printf '%s\n' "${lines[@]}"
  printf 'budget : %d tokens permanents, %d à l%sappel, %d caractères de description, par composant (docs/MODEL.md, R16 et R18)\n' \
    "$BUDGET_ALWAYS" "$BUDGET_INVOKE" "'" "$BUDGET_DESCRIPTION"
  printf 'alertes : %d\n' "$alerts"
}

# economy <plugin>: the cuts worth trying, each precise; none applied. A cut is kept only if the
# suite and check-triggers stay green; a cut of a description, only if a real evaluation, run on
# request, proves it — otherwise the original stays.
cmd_economy() {
  local plugin=${1:-} name file skill description short phrases n cut
  local -a cuts=()
  [[ -n $plugin ]] || die "usage : pp.sh economy PLUGIN"
  need jq
  name=$(jq -r '.name // empty | strings' "$plugin/.claude-plugin/plugin.json" 2>/dev/null)
  [[ -n $name ]] || die "refusé : $plugin n'est pas un plugin (.claude-plugin/plugin.json sans nom)."
  for file in "$plugin"/skills/*/SKILL.md; do
    [[ -f $file ]] && read_frontmatter "$file" 2>/dev/null || continue
    skill=$(basename "$(dirname "$file")")
    description=${FM[description]-}
    phrases=$(grep -oE '«[^»]*»' <<<"$description" | paste -sd' ' -)
    if ((${#description} > BUDGET_DESCRIPTION)); then
      # What stays: its first sentence (the use case), its phrases, its frontier.
      short="${description%%. *}. $phrases $(grep -oiE '(not for|pas pour)[^.]*\.' <<<"$description" | head -n 1)"
      cuts+=("description de $skill : ${#description} caractères ; la réduire à son usage, ses phrases et sa frontière (~${#short} caractères) — gardée seulement si une évaluation réelle, lancée sur demande, la prouve ; sinon l'original reste")
    fi
    while IFS=$'\t' read -r n cut; do
      [[ -n $cut ]] || continue
      cuts+=("corps de $skill : section « $cut » ($n lignes) vers skills/$skill/reference/$(tr '[:upper:] ' '[:lower:]-' <<<"$cut" | tr -cd 'a-z0-9à-ÿ-').md, lue quand l'étape le demande")
    done < <(body_of "$file" | awk -v max="$ECONOMY_SECTION_LINES" '
      function flush() { if (title != "" && n > max) printf "%d\t%s\n", n, title }
      /^## / { flush(); title = substr($0, 4); n = 0; next }
      /^# / { flush(); title = ""; next }
      { n++ }
      END { flush() }')
    if [[ -z $phrases && ${FM[disable-model-invocation]-} != true ]]; then
      cuts+=("skill $skill : aucune phrase de Soon dans sa description ; si seul un autre skill l'appelle, en faire un fichier de référence de celui-ci — son coût permanent économisé")
    fi
  done
  # The paragraphs found in two skills or more: one shared reference, which each skill says when to read.
  while IFS=$'\t' read -r skill cut; do
    cuts+=("paragraphe répété dans $skill : « ${cut:0:60}… » ; l'écrire une fois dans une référence partagée (docs/QUESTIONS.md pour les consignes de questions), que chaque skill dit quand lire")
  done < <(for file in "$plugin"/skills/*/SKILL.md; do
      [[ -f $file ]] || continue
      body_of "$file" | awk -v s="$(basename "$(dirname "$file")")" -v min="$ECONOMY_PARAGRAPH_CHARS" '
        BEGIN { RS = "" } { gsub(/\n/, " ") } length($0) >= min && $0 !~ /^(#|```)/ { print $0 "\t" s }'
    done | sort -u | awk -F'\t' '{ seen[$1] = seen[$1] (seen[$1] == "" ? "" : ", ") $2; count[$1]++ }
      END { for (p in seen) if (count[p] > 1) print seen[p] "\t" p }' | sort)
  if ((${#cuts[@]})); then
    printf -- '- %s\n' "${cuts[@]}"
    printf 'chaque coupe ne se garde que si la suite et check-triggers restent verts ; une coupe de description, que si une évaluation réelle la prouve.\n'
  fi
  if ((${#cuts[@]} < 2)); then
    printf 'économie : %d coupe proposée, aucune appliquée\n' "${#cuts[@]}"
  else
    printf 'économie : %d coupes proposées, aucune appliquée\n' "${#cuts[@]}"
  fi
}

# changelog_section <file> <version>: the lines of the section ## [version], trailing blank lines dropped.
changelog_section() {
  awk -v heading="## [$2] — " 'index($0, heading) == 1 { on = 1; print; next } on && /^## \[/ { exit } on { print }' "$1" |
    sed -e :a -e '/^\n*$/{$d;N;ba' -e '}'
}

# changelog_write <file> <version> <date> <cost line> <tag or "">: the section ## [version] — date.
# An « en cours » section at the top is dated and keeps its entries; otherwise a section is drafted
# from the components added and removed since the tag, or from its commits. Already dated: unchanged.
changelog_write() {
  local file=$1 version=$2 date=$3 cost=$4 tag=$5 i first=-1 end en_cours='^## \[[^]]*\] — en cours$'
  local -a lines section out
  mapfile -t lines <"$file"
  for i in "${!lines[@]}"; do
    [[ ${lines[i]} == "## [$version] — "[0-9]* ]] && return 0
    [[ $first == -1 && ${lines[i]} == "## ["* ]] && first=$i
  done
  if ((first >= 0)) && [[ ${lines[first]} =~ $en_cours ]]; then
    end=${#lines[@]}
    for ((i = first + 1; i < ${#lines[@]}; i++)); do [[ ${lines[i]} == "## ["* ]] && { end=$i; break; }; done
    section=("## [$version] — $date")
    for ((i = first + 1; i < end; i++)); do [[ ${lines[i]} == "Coût en contexte permanent : "* ]] || section+=("${lines[i]}"); done
    while ((${#section[@]} > 1)) && [[ -z ${section[-1]} ]]; do unset 'section[-1]'; done
    section+=("" "$cost")
    ((end == ${#lines[@]})) || section+=("")
    out=("${lines[@]:0:first}" "${section[@]}" "${lines[@]:end}")
  else
    section=("## [$version] — $date")
    if [[ -n $ADDED ]]; then section+=("" "### Ajouté" ""); mapfile -t -O "${#section[@]}" section < <(component_items <<<"$ADDED"); fi
    if [[ -n $REMOVED ]]; then section+=("" "### Retiré" ""); mapfile -t -O "${#section[@]}" section < <(component_items <<<"$REMOVED"); fi
    if [[ -z $ADDED$REMOVED ]]; then
      section+=("" "### Modifié" "")
      mapfile -t -O "${#section[@]}" section < <(git -C "$(dirname "$file")" log --format='- %s' "${tag:+$tag..}HEAD" -- . ':(exclude).plugin-plugin')
    fi
    section+=("" "$cost")
    if ((first >= 0)); then out=("${lines[@]:0:first}" "${section[@]}" "" "${lines[@]:first}")
    else out=("${lines[@]}" "" "${section[@]}"); fi
  fi
  printf '%s\n' "${out[@]}" >"$file"
}

component_items() {
  sed -E 's/^skill (.*)$/- Skill `\1`./; s/^agent (.*)$/- Agent `\1`./; s/^hook (.*)$/- Hook `\1`./; s/^serveur MCP (.*)$/- Serveur MCP `\1`./'
}

# The local gesture that writes a release: the version line of plugin.json, the CHANGELOG entry with
# the context cost of the version, the version line of the README, and plugin.json's description in
# the local marketplace when it differs. The rehearsal runs it on its throwaway clone.
cmd_release_write() {
  local dir=${1:-} version="" date name last="" last_version tag="" json description local_market written=""
  date=$(date +%F)
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --version) version=${2:-}; shift 2 ;;
      --date) date=${2:-}; shift 2 ;;
      *) die "usage : pp.sh release-write DOSSIER --version X.Y.Z [--date AAAA-MM-JJ]" ;;
    esac
  done
  [[ -n $dir && $version =~ $SEMVER ]] || die "usage : pp.sh release-write DOSSIER --version X.Y.Z [--date AAAA-MM-JJ]"
  need jq
  [[ -f $dir/.claude-plugin/plugin.json && -f $dir/CHANGELOG.md ]] \
    || die "refusé : $dir n'a pas .claude-plugin/plugin.json et CHANGELOG.md."
  name=$(jq -r '.name // empty' "$dir/.claude-plugin/plugin.json" 2>/dev/null)
  jq -e 'has("version")' "$dir/.claude-plugin/plugin.json" >/dev/null 2>&1 && [[ -n $name ]] \
    || die "refusé : nom ou version illisible dans $dir/.claude-plugin/plugin.json."
  grep -qE "$README_VERSION" "$dir/README.md" 2>/dev/null \
    || die "refusé : $dir/README.md n'a pas de ligne « Version **X.Y.Z** », où la publication écrit la version."
  last=$(last_release "$dir" "$name")
  if [[ -n $last ]]; then
    last_version=${last%%$'\t'*} tag=${last#*$'\t'}
    version_lt "$last_version" "$version" \
      || die "refusé : $version n'est pas plus récente que la dernière version publiée, $last_version ($tag)."
  fi
  need claude
  plugin_cost "$dir" "$name" || die "échec : coût en contexte illisible (claude --plugin-dir $dir plugin details $name)."
  change_nature "$dir" "$tag"
  json=$(sed -E '0,/"version"[[:space:]]*:[[:space:]]*"[^"]*"/s//"version": "'"$version"'"/' "$dir/.claude-plugin/plugin.json")
  jq -e --arg v "$version" '.version == $v' <<<"$json" >/dev/null 2>&1 || die "échec : version non écrite dans plugin.json."
  [[ $json == "$(<"$dir/.claude-plugin/plugin.json")" ]] || printf '%s\n' "$json" >"$dir/.claude-plugin/plugin.json"
  changelog_write "$dir/CHANGELOG.md" "$version" "$date" "Coût en contexte permanent : $COST_SUMMARY." "$tag"
  sed -i -E "0,/$README_VERSION/s//Version **$version**/" "$dir/README.md" || die "échec : version non écrite dans README.md."
  description=$(jq -r '.description // empty' "$dir/.claude-plugin/plugin.json")
  local_market="$dir/.claude-plugin/marketplace.json"
  if [[ -n $description ]] && jq -e --arg n "$name" --arg d "$description" 'any(.plugins[]?; .name == $n and .description != $d)' \
    "$local_market" >/dev/null 2>&1; then
    jq --arg n "$name" --arg d "$description" '(.plugins[] | select(.name == $n) | .description) = $d' "$local_market" >"$local_market.tmp" \
      && mv "$local_market.tmp" "$local_market" || die "échec : description non écrite dans .claude-plugin/marketplace.json."
    written=", .claude-plugin/marketplace.json (description)"
  fi
  printf 'écrit : .claude-plugin/plugin.json (version %s), CHANGELOG.md (%s), README.md (Version **%s**)%s\n' \
    "$version" "$(head -n 1 < <(changelog_section "$dir/CHANGELOG.md" "$version"))" "$version" "$written"
}

# The line of a plugin in the table of the marketplace's README, and its install command, from
# plugin.json's description (decision h); a | in it is escaped for the table.
market_row() { printf '| `%s` | %s | [%s/%s](https://github.com/%s/%s) |' "$1" "${2//|/\\|}" "$OWNER" "$1" "$OWNER" "$1"; }
market_install() { printf 'claude plugin install %s@%s --scope user' "$1" "$MARKETPLACE"; }

# readme_aligned <name> <description>: true when the README on stdin holds the plugin's line and its
# install command, as they are written.
readme_aligned() {
  local content
  content=$(cat)
  grep -qFx -- "$(market_row "$1" "$2")" <<<"$content" && grep -qFx -- "$(market_install "$1")" <<<"$content"
}

# readme_render <README> <name> <description>: the README with the plugin's line in the table of the
# plugins — replaced in place, or added at its end — and its install command after those of the
# first block, or after the command that adds the marketplace. Nothing else changes. Exits 1 with
# the reason when the README has no such table or place.
readme_render() {
  local name=$2 row install i header=-1 end=-1 at=-1 last=-1 anchor=-1 run=0 found=0 has_install=0
  local pattern="^claude plugin install [^[:space:]]+@$MARKETPLACE --scope user$"
  local -a lines out=()
  row=$(market_row "$name" "$3") install=$(market_install "$name")
  mapfile -t lines <"$1" || return 1
  for i in "${!lines[@]}"; do
    if ((header < 0)); then
      [[ ${lines[i]} =~ ^\|[[:space:]]*Plugin[[:space:]]*\| ]] && header=$i
    elif ((end < 0)); then
      if [[ ${lines[i]} == "|"* ]]; then [[ ${lines[i]} == "| \`$name\` |"* ]] && at=$i
      else end=$i; fi
    fi
    if [[ ${lines[i]} =~ $pattern ]]; then
      ((found)) || found=1 run=1
      if ((run)); then last=$i; [[ ${lines[i]} == "$install" ]] && has_install=1; fi
    else
      run=0
    fi
    ((anchor >= 0)) || [[ ${lines[i]} != "claude plugin marketplace add $MARKETPLACE_REPO" ]] || anchor=$i
  done
  ((header >= 0)) || { echo "pas de tableau des plugins (« | Plugin | … »)" >&2; return 1; }
  ((last >= 0 || anchor >= 0)) || { echo "ni commande d'installation, ni « claude plugin marketplace add $MARKETPLACE_REPO »" >&2; return 1; }
  ((end >= 0)) || end=${#lines[@]}
  ((last >= 0)) || last=$anchor
  for i in "${!lines[@]}"; do
    ((at >= 0 || i != end)) || out+=("$row")
    if ((i == at)); then out+=("$row"); else out+=("${lines[i]}"); fi
    ((has_install || i != last)) || out+=("$install")
  done
  ((at >= 0 || end != ${#lines[@]})) || out+=("$row")
  printf '%s\n' "${out[@]}"
}

# The local gesture that adds a plugin to a copy of the marketplace soon, in the form of its entries,
# or with --update aligns its entry's description; either way, its line and install command in the
# README of the copy. Nothing is written when either file refuses.
cmd_marketplace_entry() {
  local dir=${1:-} name="" description="" update=0 file readme error content
  local usage="usage : pp.sh marketplace-entry DOSSIER --name NOM --description TEXTE [--update]"
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --name) name=${2:-}; shift 2 ;;
      --description) description=${2:-}; shift 2 ;;
      --update) update=1; shift ;;
      *) die "$usage" ;;
    esac
  done
  [[ -n $dir && -n $name && -n $description ]] || die "$usage"
  [[ $description != *$'\n'* ]] || die "refusé : description sur plusieurs lignes ; une seule, pour le README de la marketplace."
  need jq
  file="$dir/.claude-plugin/marketplace.json" readme="$dir/README.md"
  jq -e '.plugins | type == "array"' "$file" >/dev/null 2>&1 || die "refusé : $file illisible, ou sans liste plugins."
  [[ -f $readme ]] || die "refusé : $readme absent ; la ligne du plugin s'y écrit."
  error=$(name_error "$name")
  [[ -z $error ]] || die "$error"
  if ((update)); then
    jq -e --arg n "$name" 'any(.plugins[]; .name == $n)' "$file" >/dev/null || die "refusé : $name n'est pas dans $file ; l'ajouter sans --update."
  else
    jq -e --arg n "$name" 'any(.plugins[]; .name == $n)' "$file" >/dev/null && die "refusé : $name est déjà dans $file ; --update pour aligner sa description."
  fi
  content=$(readme_render "$readme" "$name" "$description" 2>&1) || die "refusé : $readme : $content."
  if ((update)); then
    jq --arg n "$name" --arg d "$description" '(.plugins[] | select(.name == $n) | .description) = $d' "$file" >"$file.tmp"
  else
    jq --arg n "$name" --arg d "$description" --arg repo "$OWNER/$name" \
      '.plugins += [{name: $n, source: {source: "github", repo: $repo}, description: $d}]' "$file" >"$file.tmp"
  fi && mv "$file.tmp" "$file" || die "échec : $file non écrit."
  printf '%s\n' "$content" >"$readme" || die "échec : $readme non écrit."
  if ((update)); then printf 'écrit : %s (entrée %s, description alignée)\n' "$file" "$name"
  else printf 'écrit : %s (entrée %s, source github %s/%s)\n' "$file" "$name" "$OWNER" "$name"; fi
  printf "écrit : %s (ligne de %s, commande d'installation)\n" "$readme" "$name"
}

# add_gesture <key> <local|GitHub> <label> <command>: one gesture of the release, in order.
add_gesture() { G_KEY+=("$1"); G_WHERE+=("$2"); G_LABEL+=("$3"); G_CMD+=("$4"); }

# print_install <listed: 0 or 1> <name>: the commands Soon runs on each device, after the release.
print_install() {
  if (($1)); then
    printf 'après le push, sur chaque appareil, puis redémarrer Claude Code :\n'
    printf '  claude plugin marketplace update %s\n  claude plugin update %s@%s\n' "$MARKETPLACE" "$2" "$MARKETPLACE"
  else
    printf 'après la fusion de la PR par Soon, sur chaque appareil (sans la marketplace : claude plugin marketplace add %s) :\n' "$MARKETPLACE_REPO"
    printf '  claude plugin marketplace update %s\n  claude plugin install %s@%s\n' "$MARKETPLACE" "$2" "$MARKETPLACE"
  fi
}

cmd_release() {
  local dir=${1:-} bump_to="" plan_out="" usage="usage : pp.sh release DOSSIER [--bump patch|minor|major]"
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --bump) bump_to=${2:-}; shift 2 ;;
      --plan-out) plan_out=${2:-}; shift 2 ;;
      *) die "$usage" ;;
    esac
  done
  [[ -n $dir ]] || die "$usage"
  [[ -z $bump_to || $bump_to =~ ^(patch|minor|major)$ ]] || die "refusé : --bump « $bump_to » inconnu ; patch, minor ou major."
  need jq
  need git
  [[ -f $dir/.claude-plugin/plugin.json ]] || die "refusé : $dir n'est pas un plugin du modèle (.claude-plugin/plugin.json absent)."
  dir=$(cd "$dir" && pwd -P)
  local manifest="$dir/.claude-plugin/plugin.json" name description current error top branch dirty origin
  name=$(jq -r '.name // empty' "$manifest" 2>/dev/null)
  description=$(jq -r '.description // empty' "$manifest" 2>/dev/null)
  current=$(jq -r '.version // empty' "$manifest" 2>/dev/null)
  [[ -n $name ]] || die "refusé : nom illisible dans .claude-plugin/plugin.json."
  error=$(name_error "$name")
  [[ -z $error ]] || die "$error"
  [[ $current =~ $SEMVER ]] || die "refusé : version « $current » de plugin.json hors SemVer."
  [[ -f $dir/tests/run-all.sh ]] || die "refusé : $dir n'a pas de suite tests/run-all.sh."
  # The description, copied as it is to GitHub and the marketplace (decision h).
  local length
  [[ -n $description ]] || die "refusé : description absente de .claude-plugin/plugin.json ; elle fait foi pour le dépôt GitHub et la marketplace."
  [[ $description != *$'\n'* ]] || die "refusé : la description de plugin.json tient sur plusieurs lignes ; une seule, pour GitHub et le README de la marketplace."
  length=$(jq -r '.description | length' "$manifest")
  ((length <= MAX_DESCRIPTION)) || die "refusé : description de plugin.json de $length caractères, au-delà des $MAX_DESCRIPTION que GitHub accepte."

  # Local state: its own repository, main, a clean tree, an origin that is the plugin's repository.
  top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)
  [[ $top == "$dir" ]] || die "refusé : $dir n'est pas la racine de son dépôt git${top:+ (dépôt englobant : $top)} ; claude plugin tag étiquetterait le dépôt englobant."
  branch=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || echo "détachée")
  [[ $branch == main ]] || die "refusé : on publie depuis main ; branche courante : $branch."
  dirty=$(git -C "$dir" --no-optional-locks status --porcelain --untracked-files=all | cut -c4- | sed 's/^.* -> //')
  [[ -z $dirty ]] || die "refusé : changements non enregistrés : $(head -n 5 <<<"$dirty" | paste -sd, - | sed 's/,/, /g')$( (($(grep -c . <<<"$dirty") > 5)) && echo ", …") ; les commiter d'abord. Rien n'a été envoyé."
  # A script of scripts/ ships only with the component that cites it (MODEL.md, R12).
  local uncited
  uncited=$(uncited_scripts "$dir")
  [[ -z $uncited ]] || die "refusé : script en construction, que rien ne cite : $(paste -sd';' - <<<"$uncited" | sed 's/;/ ; /g') ; un script ne se publie pas sans le composant qui l'appelle. Rien n'a été envoyé."
  local expected="https://github.com/$OWNER/$name.git"
  origin=$(git -C "$dir" config --get remote.origin.url 2>/dev/null)
  case $origin in
    "" | "$expected" | "https://github.com/$OWNER/$name" | "git@github.com:$OWNER/$name.git") ;;
    *) die "refusé : origin pointe vers $origin, et non vers $expected." ;;
  esac

  # GitHub, read only: the marketplace soon, its README and the plugin's repository.
  need gh
  local market market_readme listed=0 repo_exists=0 repo_description="" output
  market=$(gh api "repos/$MARKETPLACE_REPO/contents/.claude-plugin/marketplace.json" -H "Accept: application/vnd.github.raw+json" 2>/dev/null)
  jq -e '.plugins | type == "array"' <<<"$market" >/dev/null 2>&1 \
    || die "bloqué : GitHub illisible (gh api repos/$MARKETPLACE_REPO/contents/.claude-plugin/marketplace.json) ; rien n'a été envoyé." 2
  market_readme=$(gh api "repos/$MARKETPLACE_REPO/contents/README.md" -H "Accept: application/vnd.github.raw+json" 2>/dev/null) \
    || die "bloqué : GitHub illisible (gh api repos/$MARKETPLACE_REPO/contents/README.md) ; rien n'a été envoyé." 2
  jq -e --arg n "$name" 'any(.plugins[]; .name == $n)' <<<"$market" >/dev/null && listed=1
  if output=$(gh api "repos/$OWNER/$name" 2>&1); then
    repo_exists=1
    repo_description=$(jq -er '.description // ""' <<<"$output" 2>/dev/null) \
      || die "bloqué : réponse illisible (gh api repos/$OWNER/$name) : ${output:0:200} ; rien n'a été envoyé." 2
  elif [[ $output != *"HTTP 404"* ]]; then
    die "bloqué : GitHub illisible (gh api repos/$OWNER/$name) : ${output:0:200} ; rien n'a été envoyé." 2
  fi

  # The descriptions that differ from plugin.json's, each surface named.
  local repo_drift=0 market_drift=0
  local -a drift=() market_parts=()
  if ((repo_exists)) && [[ $repo_description != "$description" ]]; then repo_drift=1 drift+=("dépôt GitHub"); fi
  if ((listed)); then
    [[ $(jq -r --arg n "$name" 'first(.plugins[] | select(.name == $n) | .description) // ""' <<<"$market") == "$description" ]] \
      || market_parts+=("entrée de marketplace")
    readme_aligned "$name" "$description" <<<"$market_readme" || market_parts+=("README de marketplace")
    ((${#market_parts[@]} == 0)) || { market_drift=1 drift+=("${market_parts[@]}"); }
  fi

  # The version, by the nature of the change since the last release; nothing to release, an
  # alignment of the descriptions alone, without version nor tag.
  local last last_version tag_from="" version nature_line="" align=0
  last=$(last_release "$dir" "$name")
  if [[ -z $last ]]; then
    [[ -z $bump_to ]] || die "refusé : première publication : la version est celle de plugin.json, $current ; --bump ne s'applique qu'après une publication."
    version=$current
    nature_line="version : $current (première publication, version de plugin.json)"
  else
    last_version=${last%%$'\t'*} tag_from=${last#*$'\t'}
    change_nature "$dir" "$tag_from"
  fi
  if [[ -n $last && $NATURE == none ]]; then
    ((listed && repo_exists)) || die "refusé : rien à publier depuis $tag_from ; aucun changement depuis cette étiquette."
    ((${#drift[@]})) || die "refusé : rien à publier depuis $tag_from ; aucun changement depuis cette étiquette, descriptions alignées sur plugin.json."
    [[ -z $bump_to ]] || die "refusé : alignement sans version : --bump ne s'applique pas ; rien à publier depuis $tag_from."
    align=1 version=$last_version
    nature_line="alignement : rien à publier depuis $tag_from ; ni version, ni CHANGELOG, ni étiquette"
  elif [[ -n $last ]]; then
    version=$(bump "$last_version" "$NATURE")
    if [[ -n $bump_to ]]; then
      (($(bump_rank "$bump_to") >= $(bump_rank "$NATURE"))) \
        || die "refusé : --bump $bump_to est plus faible que la nature du changement ($NATURE_TEXT)."
      if [[ $bump_to != "$NATURE" ]]; then
        version=$(bump "$last_version" "$bump_to")
        nature_line="version : $last_version → $version ($(bump_word "$bump_to"), imposée par --bump ; la nature du changement donne $NATURE_TEXT ; depuis $tag_from)"
      fi
    fi
    [[ -n $nature_line ]] || nature_line="version : $last_version → $version ($NATURE_TEXT ; depuis $tag_from)"
  fi
  local tag="$name--v$version"
  ((align)) || ! git -C "$dir" rev-parse -q --verify "refs/tags/$tag" >/dev/null || die "refusé : l'étiquette $tag existe déjà ; rien n'a été envoyé."

  # The documents of what is published: the README carries the version and names each component.
  if ((!align)); then
    grep -qE "$README_VERSION" "$dir/README.md" 2>/dev/null \
      || die "refusé : README.md n'a pas de ligne « Version **X.Y.Z** », où la publication écrit la version ; l'ajouter et commiter. Rien n'a été envoyé."
    local component
    local -a unnamed=()
    while IFS= read -r component; do
      [[ -z $component ]] || grep -qwF -- "${component##* }" "$dir/README.md" || unnamed+=("$component")
    done < <(components_at "$dir" HEAD)
    ((${#unnamed[@]} == 0)) || die "refusé : le README ne nomme pas : $(join ', ' "${unnamed[@]}") ; le décrire dans le README et commiter, puis répéter. Rien n'a été envoyé."
  fi

  # The marketplace changes by a branch of its own and a PR: one that is already on GitHub is a PR
  # waiting for Soon, or left by an abandoned publication.
  local market_gestures=0 branch_name="" pr
  if ((!listed)); then market_gestures=1 branch_name="add-$name"
  elif ((market_drift)); then market_gestures=1 branch_name="align-$name-$version"; fi
  if ((market_gestures)); then
    if output=$(gh api "repos/$MARKETPLACE_REPO/branches/$branch_name" 2>&1); then
      pr=$(gh api "repos/$MARKETPLACE_REPO/pulls?head=$OWNER:$branch_name&state=open" 2>/dev/null | jq -r '.[0].html_url // empty' 2>/dev/null)
      [[ -z $pr ]] || die "refusé : la branche $branch_name est déjà sur GitHub ($MARKETPLACE_REPO) ; PR ouverte : $pr, à fusionner par Soon ; rien n'a été envoyé."
      die "refusé : la branche $branch_name est déjà sur GitHub ($MARKETPLACE_REPO), sans PR ouverte ; à retirer par Soon avant une nouvelle PR ; rien n'a été envoyé."
    elif [[ $output != *"HTTP 404"* ]]; then
      die "bloqué : GitHub illisible (gh api repos/$MARKETPLACE_REPO/branches/$branch_name) : ${output:0:200} ; rien n'a été envoyé." 2
    fi
  fi

  printf 'répétition de publication : %s — rien n'"'"'est envoyé\n' "$name"
  printf 'dépôt : %s, branche main, arbre propre\n' "$dir"
  printf 'marketplace %s (GitHub) : %s\n' "$MARKETPLACE" "$( ((!listed)) && echo "$name absent, PR d'ajout" || { ((market_drift)) && echo "$name présent, PR d'alignement" || echo "$name présent, aucune PR"; })"
  printf 'dépôt %s/%s (GitHub) : %s\n' "$OWNER" "$name" "$( ((repo_exists)) && echo présent || echo "absent, à créer")"
  printf '%s\n' "$nature_line"
  if ((listed || repo_exists)); then
    if ((${#drift[@]})); then printf 'descriptions : à aligner sur plugin.json — %s\n' "$(join ', ' "${drift[@]}")"
    else printf 'descriptions : alignées sur plugin.json\n'; fi
  fi

  need claude
  RELEASE_TMP=$(mktemp -d)
  trap 'rm -rf "$RELEASE_TMP"' EXIT
  local wrote=0 summary=""
  local -a written=()
  # An alignment publishes nothing of the plugin: what was published was proven at its release.
  ((align)) || release_proof

  if ((market_gestures)); then
    mkdir -p "$RELEASE_TMP/market/.claude-plugin"
    printf '%s\n' "$market" >"$RELEASE_TMP/market/.claude-plugin/marketplace.json"
    printf '%s\n' "$market_readme" >"$RELEASE_TMP/market/README.md"
    local -a entry_opts=()
    ((!listed)) || entry_opts=(--update)
    output=$( (cmd_marketplace_entry "$RELEASE_TMP/market" --name "$name" --description "$description" ${entry_opts[@]+"${entry_opts[@]}"}) 2>&1) \
      || die "refusé : entrée de marketplace impossible : $output"
    output=$(cd "$RELEASE_TMP/market" && claude plugin validate . --strict 2>&1) \
      || die "refusé : la marketplace modifiée ne passe pas la validation stricte : $(grep -E '❯' <<<"$output" | head -n 2 | paste -sd';' -)"
    printf 'marketplace modifiée : validation stricte ok\n'
  fi

  # The gestures, in order; none is run here.
  G_KEY=() G_WHERE=() G_LABEL=() G_CMD=()
  local d pp work_dir work body title message update=""
  d=$(shell_word "$dir")
  pp="bash $(shell_word "$PP_ROOT/scripts/pp.sh")"
  # A copy of the marketplace for each branch: a later PR never starts from an earlier one's copy.
  work_dir="${TMPDIR:-/tmp}/plugin-plugin-release/$name/${branch_name:-claude-plugins}"
  work=$(shell_word "$work_dir")
  if ((wrote)); then
    add_gesture write local "écrire la version et le CHANGELOG" "$pp release-write $d --version $version"
    add_gesture commit local "commit de version" "git -C $d commit -m $(shell_word "chore(release): $name $version") -- ${written[*]}"
  fi
  if ((!align)); then
    add_gesture tag local "étiquette" "claude plugin tag $d"
    ((repo_exists)) || add_gesture repo GitHub "création du dépôt" "gh repo create $OWNER/$name --public --description $(shell_word "$description")"
    [[ -n $origin ]] || add_gesture origin local "remote origin" "git -C $d remote add origin $expected"
    add_gesture push-main GitHub "push de main" "git -C $d push origin main"
    add_gesture push-tag GitHub "push de l'étiquette" "git -C $d push origin refs/tags/$tag"
  fi
  ((!repo_drift)) || add_gesture describe GitHub "description du dépôt" "gh repo edit $OWNER/$name --description $(shell_word "$description")"
  if ((market_gestures)); then
    if ((listed)); then
      update=" --update"
      message="docs: aligner la description de $name sur son plugin.json"
      title=$( ((align)) && echo "Aligner la description de $name" || echo "Mettre à jour la description de $name $version")
      body="Description de $name ($tag) alignée sur son plugin.json : $(join ', ' "${market_parts[@]}")."
    else
      message="feat: ajouter $name à la marketplace $MARKETPLACE"
      title="Ajouter $name $version"
      body="$name $version, source github $OWNER/$name, étiquette $tag. Suite : $summary ; validation stricte : ok. Coût en contexte permanent : $COST_SUMMARY."
    fi
    add_gesture clone local "copie de la marketplace" "gh repo clone $MARKETPLACE_REPO $work"
    add_gesture branch local "branche de marketplace" "git -C $work switch -c $branch_name"
    add_gesture entry local "entrée de marketplace" "$pp marketplace-entry $work --name $name --description $(shell_word "$description")$update"
    add_gesture market-commit local "commit de marketplace" "git -C $work commit -am $(shell_word "$message")"
    add_gesture push-branch GitHub "push de la branche" "git -C $work push origin $branch_name"
    add_gesture pr GitHub "PR de marketplace" "gh pr create --repo $MARKETPLACE_REPO --base main --head $branch_name --title $(shell_word "$title") --body $(shell_word "$body")"
  fi
  printf "gestes, dans l'ordre — aucun n'est exécuté :\n"
  local i
  for i in "${!G_KEY[@]}"; do printf '  %d. [%s] %s : %s\n' $((i + 1)) "${G_WHERE[i]}" "${G_LABEL[i]}" "${G_CMD[i]}"; done
  if ((align)); then print_align_install "$market_gestures"; else print_install "$listed" "$name"; fi
  printf 'répétition terminée : %d gestes listés, aucun exécuté\n' "${#G_KEY[@]}"
  # pp.sh publish freezes what the rehearsal proved: the version, the tag and these gestures.
  if [[ -n $plan_out ]]; then
    for i in "${!G_KEY[@]}"; do
      jq -nc --arg key "${G_KEY[i]}" --arg where "${G_WHERE[i]}" --arg label "${G_LABEL[i]}" --arg command "${G_CMD[i]}" \
        '{key: $key, where: $where, label: $label, command: $command}'
    done | jq -s --arg name "$name" --arg version "$version" --arg tag "$tag" --arg dir "$dir" --arg work "$work_dir" \
      --arg branch "$branch_name" --argjson listed "$listed" --arg frozen "$(date +%FT%T%:z)" \
      --arg mode "$( ((align)) && echo alignement || echo publication)" --arg description "$description" \
      '{name: $name, version: $version, tag: $tag, dir: $dir, listed: ($listed == 1), work: $work, branch: $branch,
        mode: $mode, description: $description, frozen: $frozen, gestures: .}' >"$plan_out" || die "échec : plan de publication non écrit ($plan_out)."
  fi
}

# release_proof: on a throwaway clone of HEAD, the strict validation, the context cost, the version
# written and committed, the suite and the tag. Works on the variables of cmd_release, its caller:
# sets wrote, written (the files release-write changed, in order) and summary (the suite's).
release_proof() {
  local clone="$RELEASE_TMP/$name" target results=() failures="" output log rc f
  git clone -q "$dir" "$clone" 2>/dev/null || die "échec : copie jetable impossible (git clone $dir)."
  for target in . .claude-plugin/plugin.json skills agents; do
    [[ -e $clone/$target ]] || continue
    if output=$(cd "$clone" && claude plugin validate "$target" --strict 2>&1); then
      results+=("ok $target")
    else
      results+=("ÉCHEC $target")
      failures+=" $target : $(grep -E '❯' <<<"$output" | head -n 2 | sed 's/^ *❯ *//' | paste -sd';' -) ;"
    fi
  done
  printf 'validation stricte : %s\n' "$(join ', ' "${results[@]}")"
  [[ -z $failures ]] || die "refusé : la validation stricte n'est pas verte :${failures% ;} ; rien n'a été envoyé."

  plugin_cost "$clone" "$name" || die "échec : coût en contexte illisible (claude --plugin-dir . plugin details $name)."
  printf 'coût en contexte : ~%d tokens permanents (seuil %d)\n' "$COST_TOTAL" "$MAX_ALWAYS_ON_TOKENS"
  [[ -z $COST_ROWS ]] || awk -F'\t' '{ printf "  - %s : %s permanent, %s à l'"'"'appel\n", $1, $2, $3 }' <<<"$COST_ROWS"
  ((COST_TOTAL <= MAX_ALWAYS_ON_TOKENS)) \
    || printf 'alerte : coût permanent ~%d tokens, au-delà du seuil de %d\n' "$COST_TOTAL" "$MAX_ALWAYS_ON_TOKENS"

  output=$( (cmd_release_write "$clone" --version "$version") 2>&1) || die "échec : release-write sur la copie jetable : $output"
  for f in .claude-plugin/plugin.json CHANGELOG.md README.md .claude-plugin/marketplace.json; do
    [[ -z $(git -C "$clone" status --porcelain -- "$f") ]] || written+=("$f")
  done
  if ((${#written[@]})); then
    wrote=1
    git -C "$clone" -c user.name=plugin-plugin -c user.email=release@example.invalid commit -qm "chore(release): $name $version" \
      -- "${written[@]}" || die "échec : commit de version sur la copie jetable."
  fi
  printf 'entrée du CHANGELOG :\n'
  changelog_section "$clone/CHANGELOG.md" "$version" | sed -E 's/^(.)/  \1/'

  log=$(cd "$clone" && bash tests/run-all.sh 2>&1)
  rc=$?
  summary=$(grep -E '^(réussies|échouées|sautées|bloquées|alertes) : ' <<<"$log" | paste -sd, - | sed 's/,/, /g')
  printf 'suite du plugin : exit %d (%s)\n' "$rc" "${summary:-bilan illisible}"
  if ((rc != 0)); then
    grep -E '^  - ' <<<"$log" | head -n 5
    die "refusé : la suite du plugin n'est pas verte (exit $rc) ; rien n'a été envoyé."
  fi

  output=$(claude plugin tag --dry-run "$clone" 2>&1) \
    || die "refusé : claude plugin tag --dry-run refuse l'étiquette : $(grep -m 1 '✘' <<<"$output" || head -n 1 <<<"$output")"
  grep -qF "would create tag $tag" <<<"$output" || die "échec : claude plugin tag --dry-run n'annonce pas $tag : $(head -n 3 <<<"$output" | paste -sd' ' -)"
  printf 'étiquette : %s, vérifiée par claude plugin tag --dry-run (exit 0)\n' "$tag"
}

# print_align_install <with a PR: 0 or 1>: what Soon runs on each device after an alignment.
print_align_install() {
  if (($1)); then
    printf 'après la fusion de la PR par Soon, sur chaque appareil — aucune version nouvelle, seul le catalogue change :\n'
    printf '  claude plugin marketplace update %s\n' "$MARKETPLACE"
  else
    printf 'aucune commande sur les appareils : aucune version nouvelle, aucune PR\n'
  fi
}

# Publication. pp.sh publish freezes the gestures a green rehearsal proved, then announces them one
# step at a time — the local gestures up to and including one GitHub gesture — with their exact
# commands. A step runs only through the command announced, after the « oui » consent-capture
# writes to consents.log (scripts/lib/consent.sh); gesture-guard lets that command through once.
# What is done is read from the repositories themselves, so a resumption redoes nothing; each
# gesture is written to .plugin-plugin/gestures.log: date, tag, gesture, label, outcome, exit code,
# command, consent used, and for a failure the command that resumes. git ignores these files.
STATE_FILES=(publication.json pending consents.log gestures.log)

# state_ignored <dir>: refuses unless git ignores the state of a publication in <dir>.
state_ignored() {
  local file
  local -a missing=()
  for file in "${STATE_FILES[@]}"; do
    git -C "$1" check-ignore -q ".plugin-plugin/$file" 2>/dev/null || missing+=(".plugin-plugin/$file")
  done
  ((${#missing[@]} == 0)) || die "refusé : $(join ', ' "${missing[@]}") $( ((${#missing[@]} > 1)) && echo "ne sont pas ignorés" || echo "n'est pas ignoré") par git ; écrits pendant la publication, ils saliraient l'arbre que claude plugin tag exige propre. Les ajouter au .gitignore, puis commiter."
}

# load_plan <file>: P_NAME, P_VERSION, P_TAG, P_DIR, P_LISTED, P_WORK, P_BRANCH, P_MODE (publication
# or alignement), P_DESCRIPTION, and the gestures.
load_plan() {
  local field count
  jq -e '.gestures | type == "array" and length > 0' "$1" >/dev/null 2>&1 || die "refusé : plan de publication illisible : $1."
  for field in name version tag dir work branch mode description; do
    printf -v "P_${field^^}" '%s' "$(jq -r --arg f "$field" '.[$f] // ""' "$1")"
  done
  [[ -n $P_MODE ]] || P_MODE=publication
  P_LISTED=$(jq -r 'if .listed then 1 else 0 end' "$1")
  mapfile -t G_KEY < <(jq -r '.gestures[].key' "$1")
  mapfile -t G_WHERE < <(jq -r '.gestures[].where' "$1")
  mapfile -t G_LABEL < <(jq -r '.gestures[].label' "$1")
  mapfile -t G_CMD < <(jq -r '.gestures[].command' "$1")
  count=$(jq '.gestures | length' "$1")
  [[ ${#G_CMD[@]} == "$count" && ${#G_LABEL[@]} == "$count" ]] || die "refusé : plan de publication illisible : $1."
}

# entry_aligned: true when the marketplace.json on stdin holds the plugin with the description of the
# plan. market_aligned <rev>: that, and the README's line and install command, at a commit of the
# copy of the marketplace; market_aligned_tree, in its work tree, on the branch of the release.
entry_aligned() { jq -e --arg n "$P_NAME" --arg d "$P_DESCRIPTION" 'any(.plugins[]?; .name == $n and .description == $d)' >/dev/null 2>&1; }
market_aligned() {
  git -C "$P_WORK" show "$1:.claude-plugin/marketplace.json" 2>/dev/null | entry_aligned \
    && git -C "$P_WORK" show "$1:README.md" 2>/dev/null | readme_aligned "$P_NAME" "$P_DESCRIPTION"
}
market_aligned_tree() {
  [[ $(git -C "$P_WORK" symbolic-ref --short HEAD 2>/dev/null) == "$P_BRANCH" ]] \
    && entry_aligned <"$P_WORK/.claude-plugin/marketplace.json" && readme_aligned "$P_NAME" "$P_DESCRIPTION" <"$P_WORK/README.md"
}

# market_branch_pushed: true when the marketplace branch of the release is on GitHub; read once
# per scan. Once it is, the copy of the marketplace no longer matters.
market_branch_pushed() {
  if [[ -z ${MARKET_PUSHED:-} ]]; then
    MARKET_PUSHED=0
    [[ -n $(git ls-remote "https://github.com/$MARKETPLACE_REPO.git" "refs/heads/$P_BRANCH" 2>/dev/null) ]] && MARKET_PUSHED=1
  fi
  ((MARKET_PUSHED))
}

# gesture_done <index>: true when the effect of the gesture is already there, read from the
# plugin, its copy of the marketplace and GitHub.
gesture_done() {
  local d=$P_DIR w=$P_WORK heading="^## \[${P_VERSION//./\\.}\] — [0-9]" sha count changelog
  case ${G_KEY[$1]} in
    write)
      [[ $(jq -r '.version' "$d/.claude-plugin/plugin.json" 2>/dev/null) == "$P_VERSION" ]] && grep -qE "$heading" "$d/CHANGELOG.md" \
        && grep -qF "Version **$P_VERSION**" "$d/README.md"
      ;;
    commit)
      # Read whole, then searched: fed by a pipe, grep -q leaves at the first match and git, still
      # writing, dies of SIGPIPE; under pipefail the check failed on a commit that was there.
      [[ $(git -C "$d" show HEAD:.claude-plugin/plugin.json 2>/dev/null | jq -r '.version' 2>/dev/null) == "$P_VERSION" ]] \
        && changelog=$(git -C "$d" show HEAD:CHANGELOG.md 2>/dev/null) && grep -qE "$heading" <<<"$changelog"
      ;;
    tag) git -C "$d" rev-parse -q --verify "refs/tags/$P_TAG" >/dev/null ;;
    repo) gh api "repos/$OWNER/$P_NAME" >/dev/null 2>&1 ;;
    origin)
      case $(git -C "$d" config --get remote.origin.url 2>/dev/null) in
        "https://github.com/$OWNER/$P_NAME.git" | "https://github.com/$OWNER/$P_NAME" | "git@github.com:$OWNER/$P_NAME.git") return 0 ;;
        *) return 1 ;;
      esac
      ;;
    push-main)
      sha=$(git -C "$d" ls-remote origin refs/heads/main 2>/dev/null | cut -f1)
      [[ -n $sha && $sha == "$(git -C "$d" rev-parse -q --verify "refs/tags/$P_TAG^{commit}")" ]]
      ;;
    push-tag) [[ -n $(git -C "$d" ls-remote origin "refs/tags/$P_TAG" 2>/dev/null) ]] ;;
    describe) [[ $(gh api "repos/$OWNER/$P_NAME" 2>/dev/null | jq -r '.description // ""' 2>/dev/null) == "$P_DESCRIPTION" ]] ;;
    clone) market_branch_pushed || { [[ -d $w/.git && $(git -C "$w" config --get remote.origin.url 2>/dev/null) == *"$MARKETPLACE_REPO"* ]]; } ;;
    branch) market_branch_pushed || git -C "$w" rev-parse -q --verify "refs/heads/$P_BRANCH" >/dev/null 2>&1 ;;
    entry) market_branch_pushed || market_aligned "$P_BRANCH" || market_aligned_tree ;;
    market-commit) market_branch_pushed || market_aligned "$P_BRANCH" ;;
    push-branch) market_branch_pushed ;;
    pr)
      count=$(gh pr list --repo "$MARKETPLACE_REPO" --head "$P_BRANCH" --state all --json number 2>/dev/null | jq 'length' 2>/dev/null)
      ((${count:-0} > 0))
      ;;
    *) return 1 ;;
  esac
}

# gesture_ready <index>: why the gesture must not run in the present state; nothing when it may.
gesture_ready() {
  local branch
  case ${G_KEY[$1]} in
    entry | market-commit | push-branch)
      branch=$(git -C "$P_WORK" symbolic-ref --short HEAD 2>/dev/null)
      [[ $branch == "$P_BRANCH" ]] \
        || echo "la copie de la marketplace ($P_WORK) est sur ${branch:-une tête détachée}, pas sur $P_BRANCH ; jamais sur main : la marketplace ne change que par une branche et une PR"
      ;;
    push-main)
      branch=$(git -C "$P_DIR" symbolic-ref --short HEAD 2>/dev/null)
      if [[ $branch != main ]]; then echo "le plugin est sur ${branch:-une tête détachée}, pas sur main"
      elif [[ $(git -C "$P_DIR" rev-parse main) != "$(git -C "$P_DIR" rev-parse -q --verify "refs/tags/$P_TAG^{commit}")" ]]; then
        echo "main a bougé depuis l'étiquette $P_TAG : seul l'état étiqueté se publie"
      fi
      ;;
  esac
}

# The submodule of a mount: M_HOST, M_PATH, M_URL and M_SHA, the commit of the tag.
mount_done() {
  case ${G_KEY[$1]} in
    submodule) [[ $(git -C "$M_HOST" config -f .gitmodules --get "submodule.$M_PATH.url" 2>/dev/null) == "$M_URL" && -e $M_HOST/$M_PATH/.git ]] ;;
    pin) [[ $(git -C "$M_HOST/$M_PATH" rev-parse HEAD 2>/dev/null) == "$M_SHA" ]] ;;
    stage) [[ $(git -C "$M_HOST" ls-files -s -- "$M_PATH" 2>/dev/null | awk '{ print $2 }') == "$M_SHA" ]] ;;
    host-commit) [[ $(git -C "$M_HOST" ls-tree HEAD -- "$M_PATH" 2>/dev/null | awk '{ print $3 }') == "$M_SHA" ]] ;;
    *) return 1 ;;
  esac
}
mount_ready() { :; }

# log_gesture <number> <outcome> <exit code> <consent> [resume command]
log_gesture() {
  printf '%s\t%s\t%s %d\t%s\t%s\texit %s\t%s\taccord %s%s\n' "$(date +%FT%T%:z)" "$P_TAG" "$JOURNAL_KIND" "$1" "${G_LABEL[$1 - 1]}" \
    "$2" "$3" "${G_CMD[$1 - 1]}" "${4:--}" "${5:+	reprise : $5}" >>"$STATE/gestures.log"
}
journaled() {
  awk -F'\t' -v tag="$P_TAG" -v gesture="$JOURNAL_KIND $1" '$2 == tag && $3 == gesture && ($5 == "fait" || $5 == "déjà fait") { found = 1 }
    END { exit !found }' "$STATE/gestures.log" 2>/dev/null
}
show_gesture() { printf '%s : %d. [%s] %s : %s%s\n' "$1" $(($2 + 1)) "${G_WHERE[$2]}" "${G_LABEL[$2]}" "${G_CMD[$2]}" "${3:-}"; }

# scan_steps: NEXT, the number of the first gesture not done. A gesture found done that the
# journal does not hold as done — its answer lost in a cut — is journaled « déjà fait ».
scan_steps() {
  local i
  MARKET_PUSHED=""
  for ((i = 0; i < ${#G_KEY[@]}; i++)); do
    "$DONE_FN" "$i" || break
    journaled $((i + 1)) && continue
    log_gesture $((i + 1)) "déjà fait" - ""
    show_gesture "déjà fait" "$i"
  done
  NEXT=$((i + 1))
}

# step_end <index>: the last gesture of the step starting there, the first GitHub gesture on.
step_end() {
  local i
  for ((i = $1; i < ${#G_KEY[@]} - 1; i++)); do [[ ${G_WHERE[i]} == GitHub ]] && break; done
  printf '%d' "$i"
}
step_sha() {
  local i
  for ((i = $1; i <= $2; i++)); do printf '%s\n' "${G_CMD[i]}"; done | sha256sum | cut -d' ' -f1
}
done_summary() {
  case $1 in
    0) printf 'fait : aucun geste\n' ;;
    1) printf 'fait : geste 1\n' ;;
    *) printf 'fait : gestes 1 à %d\n' "$1" ;;
  esac
}

# announce <first index> <last index> <id> <command to type>: prints the step and writes the
# announcement that consent-capture answers and gesture-guard consumes.
announce() {
  local first=$1 last=$2 i github=0
  for ((i = first; i <= last; i++)); do [[ ${G_WHERE[i]} == GitHub ]] && github=$((github + 1)); done
  printf 'prochaine étape — gestes %d à %d, dont %d vers GitHub :\n' $((first + 1)) $((last + 1)) "$github"
  for ((i = first; i <= last; i++)); do printf '  %d. [%s] %s : %s\n' $((i + 1)) "${G_WHERE[i]}" "${G_LABEL[i]}" "${G_CMD[i]}"; done
  printf '%s\t%s\t%s\t%s\n' "$(date +%s%N)" "$3" "$(step_sha "$first" "$last")" "$4" >"$STATE/pending" \
    || die "échec : annonce non écrite ($STATE/pending)."
  printf 'commande : %s\n' "$4"
  printf 'question : %s\n' "$(consent_question "$3")"
  printf 'accord : seul « Oui », choisi dans cette question ou tapé, lance cette étape ; toute autre réponse la retire.\n'
  [[ $PWD == "$P_DIR" || $PWD == "$P_DIR"/* ]] \
    || printf "session : l'accord ne se capte que dans une session Claude Code ouverte dans %s.\n" "$P_DIR"
}

# consent_for <id> <sha>: the date of the announcement when the last answer recorded for this step
# is a « oui » to these very commands, not used yet; nothing otherwise.
consent_for() {
  local date
  date=$(awk -F'\t' -v id="$1" -v sha="$2" '$3 == id { last = ($2 == "accord" && $5 == sha) ? $4 : "" } END { print last }' \
    "$STATE/consents.log" 2>/dev/null)
  [[ -n $date ]] || return 0
  awk -F'\t' -v used="accord $date" '$8 == used { found = 1 } END { exit !found }' "$STATE/gestures.log" 2>/dev/null && return 0
  printf '%s' "$date"
}

# step_report <index of the gesture that stopped> <resume command>
step_report() {
  done_summary "$1"
  printf 'reste : gestes %d à %d\n' $(($1 + 1)) "${#G_KEY[@]}"
  printf 'reprise : %s\n' "$2"
  printf "la reprise annonce de nouveau l'étape du geste %d ; aucun geste fait n'est refait.\n" $(($1 + 1))
}

# run_step <first index> <last index> <consent> <resume command>: runs the gestures of a step; a
# gesture found done is not run again. On a refusal or a failure, exits 1 after the report.
run_step() {
  local first=$1 last=$2 consent=$3 resume=$4 i n reason out rc
  for ((i = first; i <= last; i++)); do
    n=$((i + 1))
    if ((i > first)) && "$DONE_FN" "$i"; then
      log_gesture "$n" "déjà fait" - "$consent"
      show_gesture "déjà fait" "$i"
      continue
    fi
    reason=$("$READY_FN" "$i")
    if [[ -n $reason ]]; then
      log_gesture "$n" refusé - "$consent" "$resume"
      printf 'refusé : %d. [%s] %s : %s\n' "$n" "${G_WHERE[i]}" "${G_LABEL[i]}" "$reason"
      step_report "$i" "$resume"
      exit 1
    fi
    out=$(cd "$P_DIR" && bash -c "${G_CMD[i]}" 2>&1)
    rc=$?
    if ((rc != 0)); then
      log_gesture "$n" échoué "$rc" "$consent" "$resume"
      show_gesture échoué "$i" " → exit $rc"
      grep . <<<"$out" | tail -n 3 | sed 's/^/  /'
      step_report "$i" "$resume"
      exit 1
    fi
    log_gesture "$n" fait 0 "$consent"
    show_gesture fait "$i" " → exit 0"
    [[ ${G_WHERE[i]} != GitHub ]] || grep . <<<"$out" | tail -n 1 | sed 's/^/  /'
  done
}

cmd_publish() {
  local dir=${1:-} run="" bump="" usage="usage : pp.sh publish DOSSIER [--bump patch|minor|major] [--run N]"
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --run) run=${2:-}; shift 2 ;;
      --bump) bump=${2:-}; shift 2 ;;
      *) die "$usage" ;;
    esac
  done
  [[ -n $dir && $run =~ ^[0-9]*$ ]] || die "$usage"
  need jq
  need git
  need gh
  [[ -f $dir/.claude-plugin/plugin.json ]] || die "refusé : $dir n'est pas un plugin du modèle (.claude-plugin/plugin.json absent)."
  dir=$(cd "$dir" && pwd -P)
  [[ $(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) == "$dir" ]] || die "refusé : $dir n'est pas la racine de son dépôt git."
  state_ignored "$dir"
  STATE="$dir/.plugin-plugin" PLAN="$dir/.plugin-plugin/publication.json" JOURNAL_KIND=geste DONE_FN=gesture_done READY_FN=gesture_ready
  if [[ ! -f $PLAN ]]; then
    [[ -z $run ]] || die "refusé : aucune publication en cours dans $dir ; l'annoncer d'abord (pp.sh publish $dir)."
    local tmp output rc
    tmp=$(mktemp)
    output=$( (cmd_release "$dir" --plan-out "$tmp" ${bump:+--bump "$bump"}) 2>&1)
    rc=$?
    if ((rc != 0)); then
      rm -f "$tmp"
      printf '%s\n' "$output"
      exit "$rc"
    fi
    { mkdir -p "$STATE" && mv "$tmp" "$PLAN"; } || die "échec : plan de publication non écrit ($PLAN)."
    grep -E '^(version|descriptions|coût en contexte|alerte) : ' <<<"$output"
    if [[ $(jq -r '.mode' "$PLAN") == alignement ]]; then
      printf 'répétition : verte (marketplace modifiée validée) ; plan figé dans .plugin-plugin/publication.json\n'
    else
      printf 'répétition : verte sur une copie jetable (validation stricte, suite, étiquette) ; plan figé dans .plugin-plugin/publication.json\n'
    fi
  elif [[ -n $bump ]]; then
    die "refusé : une publication est en cours ($PLAN) ; --bump ne vaut que pour son annonce."
  fi
  load_plan "$PLAN"
  [[ $P_DIR == "$dir" ]] || die "refusé : le plan $PLAN vise $P_DIR, pas $dir."
  # An alignment has its own announcements and journal: the tag is that of a past publication.
  local kind=publish
  if [[ $P_MODE == alignement ]]; then
    kind=align JOURNAL_KIND=alignement
    printf 'alignement : %s %s (étiquette %s, publiée) ; ni version, ni CHANGELOG, ni étiquette\n' "$P_NAME" "$P_VERSION" "$P_TAG"
  else
    printf 'publication : %s %s (étiquette %s)\n' "$P_NAME" "$P_VERSION" "$P_TAG"
  fi
  local typed first last consent
  typed="bash $(shell_word "$PP_ROOT/scripts/pp.sh") publish $(shell_word "$dir")"
  scan_steps
  if [[ -n $run ]]; then
    ((NEXT <= ${#G_KEY[@]})) || die "refusé : la publication est terminée ; rien à lancer."
    ((run >= NEXT)) || die "refusé : le geste $run est fait ; prochain geste : $NEXT."
    ((run == NEXT)) || die "refusé : le geste $run n'est pas le prochain ; prochain geste : $NEXT."
    first=$((NEXT - 1))
    last=$(step_end "$first")
    consent=$(consent_for "$kind $P_TAG $NEXT" "$(step_sha "$first" "$last")")
    [[ -n $consent ]] || die "refusé : aucun « oui » capté pour l'étape du geste $NEXT ; l'annoncer (pp.sh publish $dir), puis attendre la réponse de Soon."
    rm -f "$STATE/pending"
    run_step "$first" "$last" "$consent" "$typed"
    scan_steps
  fi
  if ((NEXT > ${#G_KEY[@]})); then
    rm -f "$STATE/pending" "$PLAN"
    if [[ $P_MODE == alignement ]]; then
      printf 'alignement terminé : %s %s, %d gestes faits\n' "$P_NAME" "$P_VERSION" "${#G_KEY[@]}"
      print_align_install "$([[ " ${G_KEY[*]} " == *" pr "* ]] && echo 1 || echo 0)"
    else
      printf 'publication terminée : %s %s, %d gestes faits\n' "$P_NAME" "$P_VERSION" "${#G_KEY[@]}"
      print_install "$P_LISTED" "$P_NAME"
    fi
    return 0
  fi
  done_summary $((NEXT - 1))
  first=$((NEXT - 1))
  announce "$first" "$(step_end "$first")" "$kind $P_TAG $NEXT" "$typed --run $NEXT"
}

# Mount a published plugin as a submodule of a host repository, pinned on its last tag: four local
# gestures, one step, announced and run on a « oui » like a step of a publication. The host is
# committed, never pushed.
cmd_mount() {
  local dir=${1:-} host="" path="" path_given=0 run=0 usage="usage : pp.sh mount DOSSIER --host DÉPÔT-HÔTE [--path CHEMIN] [--run]"
  shift || true
  while [[ $# -gt 0 ]]; do
    case $1 in
      --host) host=${2:-}; shift 2 ;;
      --path) path=${2:-}; path_given=1; shift 2 ;;
      --run) run=1; shift ;;
      *) die "$usage" ;;
    esac
  done
  [[ -n $dir && -n $host ]] || die "$usage"
  need jq
  need git
  [[ -f $dir/.claude-plugin/plugin.json ]] || die "refusé : $dir n'est pas un plugin du modèle (.claude-plugin/plugin.json absent)."
  dir=$(cd "$dir" && pwd -P)
  local name last version tag
  name=$(jq -r '.name // empty' "$dir/.claude-plugin/plugin.json" 2>/dev/null)
  [[ -n $name ]] || die "refusé : nom illisible dans .claude-plugin/plugin.json."
  last=$(last_release "$dir" "$name")
  [[ -n $last ]] || die "refusé : $name n'a aucune étiquette de publication ; le publier d'abord (pp.sh publish $dir)."
  version=${last%%$'\t'*} tag=${last#*$'\t'}
  M_URL="https://github.com/$OWNER/$name.git"
  [[ -n $(git ls-remote "$M_URL" "refs/tags/$tag" 2>/dev/null) ]] || die "refusé : l'étiquette $tag est absente de $M_URL ; finir la publication d'abord."
  [[ -d $host ]] || die "refusé : le dépôt hôte $host n'existe pas."
  M_HOST=$(cd "$host" && pwd -P)
  [[ $(git -C "$M_HOST" rev-parse --show-toplevel 2>/dev/null) == "$M_HOST" ]] || die "refusé : $M_HOST n'est pas la racine d'un dépôt git."
  M_PATH=${path:-$name}
  [[ $M_PATH != /* && /$M_PATH/ != */../* ]] || die "refusé : chemin « $M_PATH » : un chemin relatif, dans le dépôt hôte, est attendu."
  M_SHA=$(git -C "$dir" rev-parse "refs/tags/$tag^{commit}")
  if [[ -e $M_HOST/$M_PATH && $(git -C "$M_HOST" config -f .gitmodules --get "submodule.$M_PATH.url" 2>/dev/null) != "$M_URL" ]]; then
    die "refusé : $M_HOST/$M_PATH existe déjà, et n'est pas un sous-module de $M_URL."
  fi
  state_ignored "$dir"
  STATE="$dir/.plugin-plugin" P_DIR=$dir P_TAG=$tag JOURNAL_KIND="montage $M_HOST/$M_PATH" DONE_FN=mount_done READY_FN=mount_ready
  mkdir -p "$STATE"
  local h p
  h=$(shell_word "$M_HOST") p=$(shell_word "$M_PATH")
  G_KEY=() G_WHERE=() G_LABEL=() G_CMD=()
  add_gesture submodule local "sous-module" "git -C $h submodule add $M_URL $p"
  add_gesture pin local "épinglage" "git -C $(shell_word "$M_HOST/$M_PATH") checkout -q refs/tags/$tag"
  add_gesture stage local "index de l'hôte" "git -C $h add $p"
  add_gesture host-commit local "commit de l'hôte" "git -C $h commit -m $(shell_word "chore: monter $name $version en sous-module, épinglé sur $tag") -- .gitmodules $p"
  local id="mount $tag $M_HOST/$M_PATH" typed first last=$((${#G_KEY[@]} - 1)) consent
  typed="bash $(shell_word "$PP_ROOT/scripts/pp.sh") mount $(shell_word "$dir") --host $h"
  ((path_given)) && typed+=" --path $p"
  printf 'montage : %s %s (étiquette %s) dans %s/%s\n' "$name" "$version" "$tag" "$M_HOST" "$M_PATH"
  scan_steps
  ((NEXT <= ${#G_KEY[@]})) || die "refusé : $name est déjà monté dans $M_HOST/$M_PATH, sur $tag."
  first=$((NEXT - 1))
  if ((run)); then
    consent=$(consent_for "$id" "$(step_sha "$first" "$last")")
    [[ -n $consent ]] || die "refusé : aucun « oui » capté pour le montage ; l'annoncer (pp.sh mount sans --run), puis attendre la réponse de Soon."
    rm -f "$STATE/pending"
    run_step "$first" "$last" "$consent" "$typed"
    printf "montage terminé : %s épinglé sur %s dans %s/%s ; le dépôt hôte est commité, pas poussé.\n" "$name" "$tag" "$M_HOST" "$M_PATH"
    return 0
  fi
  done_summary "$first"
  announce "$first" "$last" "$id" "$typed --run"
}

cmd_status() {
  [[ $# == 1 && -f $1 ]] || die "usage : pp.sh status DOCUMENT"
  local status
  status=$(doc_status "$1")
  [[ -n $status ]] || die "aucun statut dans $1"
  printf '%s\n' "$status"
}

case ${1:-} in
  reaudit) shift; cmd_reaudit "$@" ;;
  snapshot) shift; cmd_snapshot "$@" ;;
  diff-snapshots) shift; cmd_diff_snapshots "$@" ;;
  init-state) shift; cmd_init_state "$@" ;;
  check-name) shift; cmd_check_name "$@" ;;
  check) shift; cmd_check "$@" ;;
  inventory) shift; cmd_inventory "$@" ;;
  check-triggers) shift; cmd_check_triggers "$@" ;;
  cost) shift; cmd_cost "$@" ;;
  economy) shift; cmd_economy "$@" ;;
  delegate) shift; cmd_delegate "$@" ;;
  approve) shift; cmd_approve "$@" ;;
  fiche-init) shift; cmd_fiche_init "$@" ;;
  fiche-add) shift; cmd_fiche_add "$@" ;;
  fiche-check) shift; cmd_fiche_check "$@" ;;
  status) shift; cmd_status "$@" ;;
  create) shift; cmd_create "$@" ;;
  rebuild) shift; cmd_rebuild "$@" ;;
  checkpoint) shift; cmd_checkpoint "$@" ;;
  resume) shift; cmd_resume "$@" ;;
  check-skill) shift; cmd_check_skill "$@" ;;
  check-agent) shift; cmd_check_agent "$@" ;;
  check-evals) shift; cmd_check_evals "$@" ;;
  eval-plan) shift; cmd_eval_plan "$@" ;;
  eval-run) shift; cmd_eval_run "$@" ;;
  eval-verdict) shift; cmd_eval_verdict "$@" ;;
  add-hook) shift; cmd_add_hook "$@" ;;
  add-agent) shift; cmd_add_agent "$@" ;;
  add-mcp) shift; cmd_add_mcp "$@" ;;
  add-script) shift; cmd_add_script "$@" ;;
  out-of-scope) shift; cmd_out_of_scope "$@" ;;
  release) shift; cmd_release "$@" ;;
  release-write) shift; cmd_release_write "$@" ;;
  marketplace-entry) shift; cmd_marketplace_entry "$@" ;;
  publish) shift; cmd_publish "$@" ;;
  mount) shift; cmd_mount "$@" ;;
  *) die "usage : pp.sh reaudit | snapshot | diff-snapshots | init-state | check-name | check | inventory | check-triggers | cost | economy | delegate | approve | fiche-init | fiche-add | fiche-check | status | create | rebuild | checkpoint | resume | check-skill | check-agent | check-evals | eval-plan | eval-run | eval-verdict | add-hook | add-agent | add-mcp | add-script | out-of-scope | release | release-write | marketplace-entry | publish | mount" ;;
esac
