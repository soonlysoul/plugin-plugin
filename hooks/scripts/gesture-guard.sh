#!/usr/bin/env bash
# gesture-guard — PreToolUse hook for Bash, Edit, Write and AskUserQuestion.
# In a managed plugin repository (a .plugin-plugin/ at or above it) or a clone of the marketplace
# soon, a GitHub gesture — git push, a gh command that writes (by gh api graphql, a mutation),
# claude plugin tag --push, a step run by pp.sh --run — goes through only when it is the command
# announced in .plugin-plugin/pending of the session's project, and consents.log holds the « oui »
# consent-capture captured for that announcement; the announcement is then consumed, so the command
# passes once. Destructive gestures are refused even so: deleting a repository, a forced push,
# rewriting history, a push on main of the marketplace, a merge. The announcement and the journal of
# consents are never written by a tool. The consent is read from disk: the guard depends on no other
# hook.
# Its context: the session's folder, or one the command goes to (cd, git -C, the path of claude
# plugin tag), when it is such a repository; and, wherever the session is, a write to the journal
# of consents, a step of pp.sh run with --run, a gh command naming the marketplace on GitHub.
# In a managed plugin repository, it also refuses an AskUserQuestion call whose answers Claude
# filled in itself: only Soon answers — the interactive dialog still shows, but another host may
# keep that answer without showing anything, and consent-capture would read it as Soon's.
# Only what runs is judged: the command is lexed into the simple commands the shell would run
# (lex). A quoted text, a comment, the body of a heredoc or a herestring nobody's shell reads, and
# what Edit and Write write are data; $(…), `…`, <(…), bash -c, sh -c and eval are judged in turn.
# Installed for the account, it sees every Bash call and every write of every session: outside its
# context it is inert, even without jq or on an unreadable input. Not proof against a determined
# bypass (a script that pushes), it stops the gesture typed by mistake.
# Fail-closed in its context: exit 2 blocks with the reason on stderr, on its rule as on an internal
# error (jq missing, unreadable input); hooks.json sets "onFailure": "block".

IFS= read -r -d '' input || true
# 1. Context, with bash builtins only: outside it, even on an error, the call goes through.
# Fast path: nothing that could be a gesture, touch the journal of consents or answer a question.
GESTURE_WORDS='push|gh[[:space:]]|pp\.sh|\.plugin-plugin/|filter-(branch|repo)|plugin[[:space:]]+tag|"answers"'
[[ $input =~ $GESTURE_WORDS ]] || exit 0
# shellcheck source=../../scripts/lib/consent.sh
source "${BASH_SOURCE[0]%/*}/../../scripts/lib/consent.sh" 2>/dev/null || exit 0
JOURNAL='\.plugin-plugin/(pending|consents\.log)'
# The commands that write the files they are given; sed only with -i, and only its files.
JOURNAL_WRITERS=" tee rm mv cp touch truncate dd ln install chmod "
JOURNAL_REASON="l'annonce (.plugin-plugin/pending) ne s'écrit que par pp.sh, le journal des accords (.plugin-plugin/consents.log) que par le hook consent-capture ; jamais par un outil."

# json_string <name> <key>: <name> set to the string value of "<key>" in the input, its escapes
# decoded, by bash alone; false when the input gives it no string. A quote inside a JSON string is
# always escaped: "<key>" followed by a colon can only be a key.
json_string() {
  local re="\"$2\"[[:space:]]*:[[:space:]]*\"((\\\\[\"\\\\/bfnrtu]|[^\"\\\\])*)\"" value
  [[ $input =~ $re ]] || return 1
  value=${BASH_REMATCH[1]//\\\"/\"}
  value=${value//\\\//\/}
  printf -v "$1" '%b' "$value"
}

# resolve <dir> <base>: <dir> made absolute against <base>.
resolve() {
  local dir=${1/#\~/$HOME}
  [[ $dir == /* ]] || dir="$2/$dir"
  (cd "$dir" 2>/dev/null && pwd -P) || printf '%s' "$dir"
}
# marketplace <dir>: true inside a clone of the marketplace soon — the nearest folder at or above
# <dir> that holds .git, as git finds it, has a .claude-plugin/marketplace.json named soon.
marketplace() {
  local dir=$1 text
  [[ $dir == /* ]] || return 1
  while [[ ! -e $dir/.git ]]; do
    [[ -n $dir ]] || return 1
    dir=${dir%/*}
  done
  IFS= read -r -d '' text 2>/dev/null <"$dir/.claude-plugin/marketplace.json"
  [[ $text =~ \"name\"[[:space:]]*:[[:space:]]*\"soon\" ]]
}
in_context() { managed_project "$1" >/dev/null || marketplace "$1"; }

note_gesture() { gesture=${gesture:-$1}; }
note_destructive() { destructive=${destructive:-$1}; }

# git_push <dir> <args...>: a push from <dir>, and what makes it destructive.
git_push() {
  local dir=$1 arg remote="" dest branch
  local -a refspecs=()
  shift
  note_gesture "git push"
  for arg in "$@"; do
    case $arg in
      --force* | --mirror | --delete | --prune) note_destructive "push forcé ou suppression de référence ($arg)" ;;
      --*) ;;
      -*[fd]*) note_destructive "push forcé ou suppression de référence ($arg)" ;;
      -*) ;;
      +* | :*) note_destructive "push forcé ou suppression de référence ($arg)" ;;
      *) if [[ -z $remote ]]; then remote=$arg; else refspecs+=("$arg"); fi ;;
    esac
  done
  in_context "$dir" && context=1
  # The branch is read by git: in the decision only.
  [[ $stage == decision ]] && marketplace "$dir" || return 0
  branch=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null)
  ((${#refspecs[@]})) || refspecs=("$branch")
  for arg in "${refspecs[@]}"; do
    dest=${arg##*:}
    [[ $dest == HEAD ]] && dest=$branch
    [[ $dest == main || $dest == refs/heads/main ]] \
      && note_destructive "push sur main de la marketplace soon : elle ne change que par une branche et une PR, jamais sur main"
  done
}

# query_file <file> <dir>: the text of a request file, <file> relative to <dir>; fails on stdin
# and on a file that cannot be read.
query_file() {
  local file=${1#[\"\']}
  [[ -n $file && $file != - ]] || return 1
  [[ $file == /* ]] || file="$2/$file"
  [[ -f $file && -r $file ]] && cat -- "$file" 2>/dev/null
}

# graphql_mutation <dir> <option> <value>...: true when the request of a gh api graphql call may
# be a mutation — the keyword anywhere in its text, or a request that cannot be read: stdin, a
# missing file, a value built by the shell, no query at all. Its other fields do not count.
graphql_mutation() {
  local dir=$1 option value text found=0
  shift
  while (($# > 1)); do
    option=$1 value=$2
    shift 2
    if [[ $option == --input ]]; then
      text=$(query_file "${value/#\~/$HOME}" "$dir") || return 0
    elif [[ $value != query=* ]]; then
      continue
    elif [[ $option == -F || $option == --field ]] && [[ $value == query=@* ]]; then
      text=$(query_file "${value#query=@}" "$dir") || return 0
    else
      # Inline: the split above cuts its text at the first parenthesis, so the keyword is looked
      # for in the whole command.
      value=${value#query=}
      value=${value#[\"\']}
      [[ -n $value && $value != [\$\`]* ]] || return 0
      text=$command
    fi
    found=1
    [[ $text == *mutation* ]] && return 0
  done
  ((!found))
}

# command_at <words...>: CMD_AT, the index of the word that runs — after assignments, wrappers
# and reserved words —, or the count of words when none does.
command_at() {
  local -a a=("$@")
  CMD_AT=0
  while ((CMD_AT < ${#a[@]})); do
    case ${a[CMD_AT]} in
      [A-Za-z_]*=*) ;;
      env | command | exec | sudo | time | nohup | nice | builtin) ;;
      '{' | '}' | '!' | if | then | elif | else | fi | do | done | while | until | '[[' | ']]') ;;
      *) return 0 ;;
    esac
    CMD_AT=$((CMD_AT + 1))
  done
}

# lex <text>: appends to CMDS the simple commands the shell would run from <text>, each one's
# words joined by \x1f, and to CMD_REDIRS the targets of its redirections. Only what runs counts:
# a quoted word is one word, a comment is skipped, the body of a heredoc and a herestring are data
# unless a shell reads them; the text of $(…), `…`, <(…) and >(…) — in a double-quoted word or an
# unquoted heredoc too —, the script of bash -c, sh -c or zsh -c and the words of eval are lexed
# in their turn. Builtins only: it runs in the context stage.
LEX_DEPTH=0
lex() {
  local rest=$1 w="" have=0 m c redirect=0 here=0 line_shell=0
  local -a words=() redirs=() pend=()
  ((LEX_DEPTH < 8)) || return 0
  LEX_DEPTH=$((LEX_DEPTH + 1))
  while [[ -n $rest ]]; do
    # A plain run, at once; the first character is tested first: a regex that fails on a long text
    # would scan all of it.
    c=${rest:0:1}
    if [[ $c != [[:space:]\'\"\\\$\`\;\&\|\<\>\(\)] ]] && [[ $rest =~ ^[^[:space:]\'\"\\\$\`\;\&\|\<\>\(\)]+ ]]; then
      m=${BASH_REMATCH[0]}
      if ((!have)) && [[ $m == '#'* ]]; then
        if [[ $rest == *$'\n'* ]]; then rest=$'\n'${rest#*$'\n'}; else rest=""; fi
        continue
      fi
      w+=$m have=1 rest=${rest:${#m}}
      continue
    fi
    case $c in
      $'\n') lex_word; lex_end; rest=${rest:1}; lex_heredocs ;;
      ' ' | $'\t' | $'\r') lex_word; rest=${rest:1} ;;
      \\)
        [[ ${rest:1:1} == $'\n' ]] || { w+=${rest:1:1}; have=1; }
        rest=${rest:2}
        ;;
      \')
        rest=${rest:1}
        if [[ $rest == *\'* ]]; then w+=${rest%%\'*}; rest=${rest#*\'}; else w+=$rest; rest=""; fi
        have=1
        ;;
      \") rest=${rest:1}; lex_quoted 1; have=1 ;;
      \$)
        case ${rest:1:1} in
          \()
            if [[ ${rest:2:1} == \( ]]; then rest=${rest:3}; lex_inner; [[ $rest == \)* ]] && rest=${rest:1}
            else rest=${rest:2}; lex_inner; lex "$INNER"
            fi
            w+=SUBSTITUTION have=1
            ;;
          \')
            rest=${rest:2}
            if [[ $rest =~ ^(([^\'\\]|\\.)*)\' ]]; then w+=${BASH_REMATCH[1]}; rest=${rest:$((${#BASH_REMATCH[0]}))}; else w+=$rest; rest=""; fi
            have=1
            ;;
          *) w+=\$ have=1 rest=${rest:1} ;;
        esac
        ;;
      \`)
        rest=${rest:1}
        if [[ $rest =~ ^(([^\`\\]|\\.)*)\` ]]; then lex "${BASH_REMATCH[1]}"; rest=${rest:$((${#BASH_REMATCH[0]}))}; else lex "$rest"; rest=""; fi
        w+=SUBSTITUTION have=1
        ;;
      \; | \|) lex_word; lex_end; rest=${rest:1} ;;
      \&)
        if [[ ${rest:1:1} == \> ]]; then lex_word; rest=${rest:1}; lex_redirect
        else lex_word; lex_end; rest=${rest:1}; fi
        ;;
      \( | \)) lex_word; lex_end; rest=${rest:1} ;;
      \< | \>)
        if [[ ${rest:1:1} == \( ]]; then
          lex_word; rest=${rest:2}; lex_inner; lex "$INNER"
        elif [[ $rest == '<<<'* ]]; then
          lex_word; rest=${rest:3}; here=1
        elif [[ $rest == '<<'* ]]; then
          lex_word; rest=${rest:2}; lex_heredoc_start
        else
          # A word of digits before it is a file descriptor, not an argument.
          [[ $w =~ ^[0-9]+$ ]] && w="" have=0
          lex_word; lex_redirect
        fi
        ;;
      *) w+=$c have=1 rest=${rest:1} ;;
    esac
  done
  lex_word
  lex_end
  LEX_DEPTH=$((LEX_DEPTH - 1))
}

# lex_word: the word read so far ends — a redirection's target, a herestring, or an argument.
lex_word() {
  ((have)) || return 0
  if ((redirect)); then redirs+=("$w") redirect=0
  elif ((here)); then
    here=0
    command_at ${words[@]+"${words[@]}"}
    [[ ${words[CMD_AT]-} =~ ^(.*/)?(bash|sh|zsh|dash)$ ]] && lex "$w"
  else words+=("$w")
  fi
  w="" have=0
}

# lex_redirect: from <, >, >>, >|, &> or 2>, up to its target; a duplication (>&2) has none.
lex_redirect() {
  [[ $rest =~ ^[\<\>]+[\|]? ]] && rest=${rest:${#BASH_REMATCH[0]}}
  if [[ $rest =~ ^\&[0-9-]+ ]]; then rest=${rest:${#BASH_REMATCH[0]}}; return 0; fi
  redirect=1
}

# lex_end: the simple command read so far ends; one that runs a script runs it in its turn.
lex_end() {
  local k IFS=$'\x1f'
  lex_word
  ((${#words[@]} || ${#redirs[@]})) || return 0
  CMDS+=("${words[*]-}")
  CMD_REDIRS+=("${redirs[*]-}")
  IFS=$' \t\n'
  command_at ${words[@]+"${words[@]}"}
  k=$CMD_AT
  if [[ ${words[k]-} =~ ^(.*/)?(bash|sh|zsh|dash)$ ]]; then
    if [[ ${words[k + 1]-} =~ ^-[a-z]*c[a-z]*$ ]]; then lex "${words[k + 2]-}"
    else line_shell=1
    fi
  elif [[ ${words[k]-} =~ ^(eval|source|\.)$ ]]; then
    [[ ${words[k]} == eval ]] && lex "${words[*]:k+1}"
    [[ ${words[k]} != eval ]] && line_shell=1
  fi
  words=() redirs=()
}

# lex_quoted <stop>: a double-quoted text, up to its closing quote when <stop> is 1, else to the
# end: escapes, and substitutions lexed; nothing else runs.
lex_quoted() {
  local stop=$1
  while [[ -n $rest ]]; do
    if [[ ${rest:0:1} != [\"\\\$\`] ]] && [[ $rest =~ ^[^\"\\\$\`]+ ]]; then w+=${BASH_REMATCH[0]}; rest=${rest:${#BASH_REMATCH[0]}}; continue; fi
    case ${rest:0:1} in
      \") if ((stop)); then rest=${rest:1}; return 0; fi; w+=\"; rest=${rest:1} ;;
      \\) w+=${rest:1:1}; rest=${rest:2} ;;
      \$)
        if [[ ${rest:1:2} == '((' ]]; then rest=${rest:3}; lex_inner; [[ $rest == \)* ]] && rest=${rest:1}
        elif [[ ${rest:1:1} == \( ]]; then rest=${rest:2}; lex_inner; lex "$INNER"
        else w+=\$; rest=${rest:1}
        fi
        ;;
      \`)
        rest=${rest:1}
        if [[ $rest =~ ^(([^\`\\]|\\.)*)\` ]]; then lex "${BASH_REMATCH[1]}"; rest=${rest:$((${#BASH_REMATCH[0]}))}; else lex "$rest"; rest=""; fi
        ;;
    esac
  done
}

# lex_inner: INNER, the text up to the parenthesis that closes the one just read, quotes and
# nesting followed; rest goes on after it.
lex_inner() {
  local depth=1 ch i=0 n=${#rest}
  while ((i < n)); do
    ch=${rest:i:1}
    case $ch in
      \() depth=$((depth + 1)) ;;
      \)) depth=$((depth - 1)); ((depth)) || break ;;
      \\) i=$((i + 1)) ;;
      \') while ((++i < n)) && [[ ${rest:i:1} != \' ]]; do :; done ;;
      \") while ((++i < n)) && [[ ${rest:i:1} != \" ]]; do [[ ${rest:i:1} == \\ ]] && i=$((i + 1)); done ;;
    esac
    i=$((i + 1))
  done
  INNER=${rest:0:i}
  rest=${rest:i+1}
}

# lex_heredoc_start: after <<, its delimiter; the body is read at the end of the line.
lex_heredoc_start() {
  local strip=0 delim="" quoted=0
  [[ $rest == -* ]] && { strip=1; rest=${rest:1}; }
  [[ $rest =~ ^[[:blank:]]* ]] && rest=${rest:${#BASH_REMATCH[0]}}
  while [[ -n $rest && $rest =~ ^([^[:space:]\;\&\|\<\>\(\)]) ]]; do
    case ${rest:0:1} in
      \' | \") quoted=1; c=${rest:0:1}; rest=${rest:1}; delim+=${rest%%"$c"*}; rest=${rest#*"$c"} ;;
      \\) quoted=1; delim+=${rest:1:1}; rest=${rest:2} ;;
      *) delim+=${rest:0:1}; rest=${rest:1} ;;
    esac
  done
  pend+=("$strip"$'\x1f'"$quoted"$'\x1f'"$delim")
}

# lex_heredocs: the bodies of the heredocs of the line just ended. Data, unless a shell on that
# line reads them; an unquoted one still runs its substitutions.
lex_heredocs() {
  local spec strip quoted delim body r
  for spec in ${pend[@]+"${pend[@]}"}; do
    IFS=$'\x1f' read -r strip quoted delim <<<"$spec"
    r=$'\n'$rest
    if ((strip)); then
      shopt -s extglob
      if [[ $r == *$'\n'*($'\t')"$delim"$'\n'* ]]; then body=${r%%$'\n'*($'\t')"$delim"$'\n'*}; rest=${r#*$'\n'*($'\t')"$delim"$'\n'}
      elif [[ $r == *$'\n'*($'\t')"$delim" ]]; then body=${r%$'\n'*($'\t')"$delim"}; rest=""
      else body=$r rest=""; fi
    elif [[ $r == *$'\n'"$delim"$'\n'* ]]; then body=${r%%$'\n'"$delim"$'\n'*}; rest=${r#*$'\n'"$delim"$'\n'}
    elif [[ $r == *$'\n'"$delim" ]]; then body=${r%$'\n'"$delim"}; rest=""
    else body=$r rest=""
    fi
    body=${body#$'\n'}
    if ((line_shell)); then lex "$body"
    elif ((!quoted)); then
      local saved=$rest w="" have=0
      rest=$body
      lex_quoted 0
      rest=$saved
    fi
  done
  pend=() line_shell=0
}

# journal_written <words> <redirs>: true when the simple command writes the announcement or the
# journal of consents — as the target of a redirection, or as a file a writing command is given.
journal_written() {
  local -a t=() r=()
  local k word arg script=1
  [[ -z $1 ]] || IFS=$'\x1f' read -r -d '' -a t <<<"$1"$'\x1f' || true
  [[ -z $2 ]] || IFS=$'\x1f' read -r -d '' -a r <<<"$2"$'\x1f' || true
  for arg in ${r[@]+"${r[@]}"}; do [[ $arg =~ (^|/)$JOURNAL$ ]] && return 0; done
  command_at ${t[@]+"${t[@]}"}
  word=${t[CMD_AT]-}
  word=${word##*/}
  if [[ $JOURNAL_WRITERS == *" $word "* ]]; then
    for arg in "${t[@]:CMD_AT+1}"; do [[ $arg =~ $JOURNAL ]] && return 0; done
  elif [[ $word == sed && " ${t[*]:CMD_AT+1} " =~ \ (-i|--in-place|-[a-zA-Z]*i)[^\ ]*\  ]]; then
    for ((k = CMD_AT + 1; k < ${#t[@]}; k++)); do
      case ${t[k]} in
        -e | -f | --expression | --file) script=0; k=$((k + 1)) ;;
        -*) ;;
        *) if ((script)); then script=0; elif [[ ${t[k]} =~ $JOURNAL ]]; then return 0; fi ;;
      esac
    done
  fi
  return 1
}

# segment <dir> <tokens...>: one simple command, run from <dir>. Sets CURDIR after a cd.
segment() {
  local dir=$1 word i
  shift
  local -a t=("$@")
  # The command word is what runs; a shell given a script has had it lexed already.
  command_at "$@"
  i=$CMD_AT
  ((i < ${#t[@]})) || return 0
  [[ ${t[i]} =~ ^(.*/)?(bash|sh|zsh|dash)$ && ${t[i + 1]:-} =~ ^-[a-z]*c[a-z]*$ ]] && return 0
  word=${t[i]##*/}
  case $word in
    cd)
      CURDIR=$(resolve "${t[i + 1]:-$HOME}" "$dir")
      ;;
    git)
      local j=$((i + 1)) target=$dir
      while ((j < ${#t[@]})); do
        case ${t[j]} in
          -C) target=$(resolve "${t[j + 1]:-.}" "$target"); j=$((j + 2)) ;;
          -c) j=$((j + 2)) ;;
          -*) j=$((j + 1)) ;;
          *) break ;;
        esac
      done
      case ${t[j]:-} in
        push) git_push "$target" "${t[@]:j+1}" ;;
        filter-branch | filter-repo)
          note_destructive "réécriture d'historique (git ${t[j]})"
          in_context "$target" && context=1
          ;;
      esac
      ;;
    gh)
      local group=${t[i + 1]:-} action=${t[i + 2]:-} arg method=GET fields=0 endpoint=""
      [[ " ${t[*]} " == *soonlysoul/claude-plugins* ]] && context=1
      in_context "$dir" && context=1
      # A request file is read by cat: what the command does, in the decision only.
      [[ $stage == decision ]] || return 0
      case "$group $action" in
        "repo delete") note_destructive "suppression de dépôt (gh repo delete)" ;;
        "pr merge") note_destructive "fusion (gh pr merge) : la PR de la marketplace se fusionne par Soon" ;;
      esac
      if [[ $group == api ]]; then
        local -a sources=()
        for ((j = i + 2; j < ${#t[@]}; j++)); do
          arg=${t[j]}
          case $arg in
            -X | --method) method=${t[j + 1]:-}; j=$((j + 1)) ;;
            -X* | --method=*) method=${arg#-X}; method=${method#--method=} ;;
            -f | -F | --field | --raw-field | --input) fields=1; sources+=("$arg" "${t[j + 1]:-}"); j=$((j + 1)) ;;
            --field=* | --raw-field=* | --input=*) fields=1; sources+=("${arg%%=*}" "${arg#*=}") ;;
            -f* | -F*) fields=1; sources+=("${arg:0:2}" "${arg:2}") ;;
            -*) ;;
            *) [[ -n $endpoint ]] || endpoint=$arg ;;
          esac
        done
        method=${method^^}
        [[ $method == DELETE ]] && note_destructive "suppression par gh api (-X DELETE $endpoint)"
        [[ $endpoint == */merge && $method != GET ]] && note_destructive "fusion par gh api ($endpoint)"
        # GraphQL always goes by POST, a read too: there, only a mutation is a gesture.
        if [[ $endpoint == graphql ]]; then
          graphql_mutation "$dir" ${sources[@]+"${sources[@]}"} && note_gesture "gh api POST graphql (mutation)"
        elif [[ $method != GET || $fields == 1 ]]; then
          note_gesture "gh api $method $endpoint"
        fi
      elif [[ $group =~ ^(repo|pr|issue|release|secret|variable|label|workflow|gist|ruleset|project)$ \
        && $action =~ ^(create|delete|edit|rename|archive|unarchive|fork|sync|merge|close|reopen|comment|review|ready|upload|set|run|transfer|lock|unlock|pin|unpin|develop)$ ]]; then
        note_gesture "gh $group $action"
      fi
      ;;
    claude)
      if [[ " ${t[*]:i+1} " == *" plugin tag "* && " ${t[*]} " == *" --push "* ]]; then
        note_gesture "claude plugin tag --push"
        local last=${t[${#t[@]} - 1]}
        [[ $last == -* ]] && last=.
        in_context "$(resolve "$last" "$dir")" && context=1
      fi
      ;;
    *)
      # A step of pp.sh run with --run: always ours, always in context.
      if [[ $word == pp.sh || ( $word =~ ^(bash|sh)$ && ${t[i + 1]:-} == *pp.sh ) ]] && [[ " ${t[*]} " == *" --run "* ]]; then
        note_gesture "étape de pp.sh (--run)"
        context=1
      fi
      ;;
  esac
}

# walk: the command, run from cwd, lexed into the simple commands that run (lex); sets gesture,
# destructive, context — the gesture reaches the context —, context_cwd — the session is in it —
# and journal_write — a command writes the journal. Both stages walk it the same way.
walk() {
  # Bytes, not characters: every character the lexer looks for is ASCII, and in a UTF-8 locale each
  # substring would be counted from the start.
  local k LC_ALL=C
  local -a words
  gesture="" destructive="" context=0 journal_write=0
  CURDIR=$(resolve "${cwd:-.}" /)
  in_context "$CURDIR" && context_cwd=1 || context_cwd=0
  # The decision walks the command the context stage lexed: lexed once.
  if [[ ${LEXED-} != "$command" || -z ${LEXED+set} ]]; then
    CMDS=() CMD_REDIRS=() LEX_DEPTH=0
    lex "$command"
    LEXED=$command
  fi
  for k in "${!CMDS[@]}"; do
    journal_written "${CMDS[k]}" "${CMD_REDIRS[k]}" && journal_write=1
    [[ -n ${CMDS[k]} ]] || continue
    IFS=$'\x1f' read -r -d '' -a words <<<"${CMDS[k]}"$'\x1f' || true
    ((${#words[@]})) || continue
    segment "$CURDIR" "${words[@]}"
  done
}

stage=context
json_string tool tool_name || exit 0
case $tool in
  Edit | Write | MultiEdit | NotebookEdit)
    json_string file file_path || json_string file notebook_path || exit 0
    [[ $file =~ /$JOURNAL$ ]] || exit 0
    ;;
  Bash)
    # An unreadable cwd is no context; the command may still name one.
    json_string cwd cwd && [[ $cwd == /* ]] || cwd=""
    json_string command command || command=""
    walk
    ((journal_write)) || ((context_cwd)) || ((context)) || exit 0
    ;;
  AskUserQuestion)
    # A non-empty "answers" object in the call, in a managed project. A quote inside a JSON string
    # is always escaped: "answers" followed by a colon can only be a key.
    [[ $input =~ \"answers\"[[:space:]]*:[[:space:]]*\{[[:space:]]*\" ]] || exit 0
    json_string cwd cwd && [[ $cwd == /* ]] || exit 0
    managed_project "$cwd" >/dev/null || exit 0
    ;;
  *) exit 0 ;;
esac

# 2. Decision, in the context: from here on, an internal error blocks.
stage=decision
block() { printf 'gesture-guard : %s\n' "$1" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || block "jq absent : ce geste ne peut pas être vérifié ; bloqué par prudence."
tool=$(jq -r '.tool_name // empty | strings' <<<"$input" 2>/dev/null) || block "entrée illisible ; bloquée par prudence."
cwd=$(jq -r '.cwd // empty | strings' <<<"$input")

case $tool in
  Edit | Write | MultiEdit | NotebookEdit)
    file=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty | strings' <<<"$input")
    [[ $file =~ /$JOURNAL$ ]] && block "$file : $JOURNAL_REASON"
    exit 0
    ;;
  AskUserQuestion)
    filled=$(jq -r '.tool_input.answers | if type == "object" then length else 0 end' <<<"$input" 2>/dev/null) \
      || block "entrée illisible ; bloquée par prudence."
    ((filled == 0)) \
      || block "AskUserQuestion : Claude a rempli la réponse (answers) ; seul Soon répond à une question, dans sa boîte de dialogue. La poser de nouveau, sans answers."
    exit 0
    ;;
  Bash) ;;
  *) exit 0 ;;
esac
command=$(jq -r '.tool_input.command // empty | strings' <<<"$input")
walk
((journal_write)) && block "$JOURNAL_REASON"
((context_cwd)) || ((context)) || exit 0
[[ -n $gesture || -n $destructive ]] || exit 0
[[ -z $destructive ]] || block "geste destructif refusé : $destructive. plugin-plugin ne supprime aucun dépôt, ne force aucun push, ne réécrit aucun historique publié, ne retire aucun plugin et ne fusionne rien."

trimmed=$(sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' <<<"$command")
project=$(managed_project "$cwd") \
  || block "geste GitHub sans accord ($gesture) : aucun geste annoncé dans cette session, ouverte hors d'un projet géré. Mener la publication depuis une session ouverte dans le dépôt du plugin."
pending="$project/.plugin-plugin/pending"
[[ -f $pending ]] && read_pending "$pending" \
  || block "geste GitHub sans accord ($gesture) : aucun geste annoncé. Annoncer l'étape par pp.sh publish (ou pp.sh mount), puis attendre un « oui » tapé par Soon."
[[ $trimmed == "$PENDING_COMMAND" ]] \
  || block "geste GitHub sans accord ($gesture) : la commande annoncée est « $PENDING_COMMAND » ; seule celle-là passe, telle quelle."
consented "$project" \
  || block "geste GitHub sans accord ($gesture) : aucun « oui » capté depuis l'annonce « $PENDING_ID ». Attendre la réponse de Soon ; toute autre réponse vaut refus."
rm -f "$pending" || block "l'annonce n'a pas pu être consommée ($pending) ; bloqué par prudence."
exit 0
