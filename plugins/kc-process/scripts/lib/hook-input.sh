# shellcheck shell=bash
# shellcheck disable=SC2034 # the globals set here are read by the guards that source this file
# Reads a Bash hook's payload (PreToolUse or PostToolUse) and the command it carries, for the
# kit's hooks. Sourced, never executed.
#
# KC_GUARD_NO_JQ=1 forces the sed fallback (used by the tests).

# shellcheck source=kit-path.sh
. "$(dirname "${BASH_SOURCE[0]}")/kit-path.sh"
# shellcheck source=git-changes.sh
. "$(dirname "${BASH_SOURCE[0]}")/git-changes.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-reviewer)/scripts/lib/hook-payload.sh"

# A PR's merge endpoint; a GET on it only asks whether the PR is merged.
readonly PR_MERGE_ENDPOINT='pulls/[0-9]+/merge([^/[:alnum:]]|$)'

# True when the segment merges a PR: `gh pr merge` (not `--disable-auto`, which only cancels a
# queued one), or a `gh api` PUT to a PR's merge endpoint. Read by remind-look-back.sh and
# update-after-merge.sh.
is_merge_segment() {
  local segment=$1
  if printf '%s' "$segment" | grep -Eq "${GH_COMMAND_START}pr[[:space:]]+merge([[:space:]]|$)"; then
    printf '%s' "$segment" | grep -Eq -- '--disable-auto([[:space:]]|$)' && return 1
    return 0
  fi
  printf '%s' "$segment" | grep -Eq "${GH_COMMAND_START}api([[:space:]]|$)" || return 1
  printf '%s' "$segment" | grep -Eq "$PR_MERGE_ENDPOINT" || return 1
  printf '%s' "$segment" | grep -Eq -- "(-X|--method)[[:space:]=]*[\"']?PUT"
}

# What the look-back reminders end with, so a merge, an approval, what the person says and what a
# command's output shows all carry it. No quotes or backslashes: it goes into JSON as it is.
# shellcheck disable=SC2034 # read by the scripts that source this file
readonly LOOK_BACK_TRACKING='The look-back stays on the visible task list until feedback-ledger.sh check passes. A look-back run at an earlier hand-off (such as when the pull request went to review) does not cover feedback that arrived after it. Delete the files this session made only to hand on, without asking.'

# The words after `gh` in a segment, quotes dropped; empty when it runs no gh.
gh_words() {
  printf '%s' "$1" \
    | tr -d "\"'" \
    | sed -nE 's/^(.*[^[:alnum:]_.-])?gh[[:space:]]+(.*)$/\2/p'
}

# The words after `git` when the segment starts with it (after any VAR=value
# prefixes), quotes dropped; empty otherwise.
git_words() {
  printf '%s' "$1" \
    | tr -d "\"'" \
    | sed -nE 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*git[[:space:]]+(.*)$/\2/p'
}

# parse_git_command <dir> <word>...: reads the words after `git` the way git does, skipping -C <path>
# and -c <key=value>. Sets GIT_DIR to the directory the command runs in and GIT_ARGS to the
# subcommand and its words (empty when there is none).
parse_git_command() {
  GIT_DIR=$1
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -C)
        case "${2:-}" in
          "") ;;
          /*) GIT_DIR=$2 ;;
          *) GIT_DIR="$GIT_DIR/$2" ;;
        esac
        shift ;;
      -c) shift ;;
      -*) ;;
      *) break ;;
    esac
    shift
  done
  # shellcheck disable=SC2034 # read by the scripts that source this file
  GIT_ARGS=("$@")
}

# without_commit_message <segment>: the segment with the quoted text of a `git commit` message
# (-m, -am, --message) emptied, so what a message says (`git push`, `gh pr create`) is not read as a
# command. Any other segment is unchanged.
without_commit_message() {
  local segment=$1
  if printf '%s' "$segment" | grep -Eq '(^|[^[:alnum:]_.-])git[[:space:]]+(.*[[:space:]])?commit([[:space:]]|$)'; then
    printf '%s' "$segment" | sed -E -e 's/(-[A-Za-z]*m|--message)([[:space:]]+|=)"([^"\\]|\\.)*"/\1 ""/g' -e "s/(-[A-Za-z]*m|--message)([[:space:]]+|=)'[^']*'/\\1 ''/g"
  else
    printf '%s' "$segment"
  fi
}

# drop_mentioned_text <segment>: the segment with its quoted text emptied when its command only prints or searches
# text: "gh pr merge" inside it is a word, not a merge. A quoted command substitution runs, so text holding one is kept.
# shellcheck disable=SC2016 # looks for the characters themselves
drop_mentioned_text() {
  if [[ $1 =~ $PRINT_OR_SEARCH_SEGMENT && $1 != *'$('* && $1 != *'`'* ]]; then
    printf '%s' "$1" | sed -E -e 's/"([^"\\]|\\.)*"/""/g' -e "s/'[^']*'/''/g"
  else
    printf '%s' "$1"
  fi
}
readonly PRINT_OR_SEARCH_SEGMENT='^[[:space:]]*(echo|printf|grep|egrep|fgrep|rg)[[:space:]]'

# awk functions that read shell text a line at a time, the quotes carried from one line to the next.
# get_unquoted_line(line): the line as code: a comment is dropped, and so is quoted text, down to "" when it holds a
# space or an operator. A command substitution inside double quotes is code, and is kept. After the last line
# is_unfinished() is true when a quote or a substitution never closed, so nothing read from the text can be relied on.
# shellcheck disable=SC2016 # awk, not shell
readonly UNQUOTE_AWK='
  function get_unquoted_line(line,   code, position, character, pair, line_length) {
    line_length = length(line)
    for (position = 1; position <= line_length; position++) {
      character = substr(line, position, 1); pair = substr(line, position, 2)
      if (arithmetic_depth > 0) {
        if (character == "(") arithmetic_depth++
        if (character == ")") arithmetic_depth--
        code = code (character == "<" ? " " : character)
      } else if (quote == "") {
        if (character == "\\") { code = code pair; position++ }
        else if (pair == "((" || substr(line, position, 3) == "$((") { arithmetic_depth = 2; position += (pair == "((" ? 1 : 2); code = code "((" }
        else if (pair == "$(") { open_substitution(); code = code pair; position++ }
        else if (character == "(") { open_parens++; code = code character }
        else if (character == ")") { code = code character; if (open_parens > 0) open_parens--; else if (level > 0) close_substitution() }
        else if (character == "\"" || character == "\047") { quote = character; quoted_text = ""; has_escapes = (character == "\"" || substr(line, position - 1, 1) == "$") }
        else if (character == "#" && (position == 1 || substr(line, position - 1, 1) ~ /[ \t;&|(]/)) break
        else code = code character
      } else if (character == "\\" && has_escapes) { quoted_text = quoted_text pair; position++ }
      else if (quote == "\"" && pair == "$(" && substr(line, position, 3) != "$((") { open_substitution(); code = code pair; position++ }
      else if (character == quote) { code = code get_quoted_code(); quote = "" }
      else quoted_text = quoted_text character
    }
    if (quote != "") quoted_text = quoted_text "\n"
    return code
  }
  function get_quoted_code() {
    if (quote == "\"" && quoted_text ~ /`/) return quoted_text
    return (quoted_text ~ /[ \t\n;&|<>()]/) ? "\"\"" : quoted_text
  }
  function open_substitution() { level++; outer_quote[level] = quote; outer_parens[level] = open_parens; quote = ""; open_parens = 0 }
  function close_substitution() { quote = outer_quote[level]; open_parens = outer_parens[level]; quoted_text = ""; has_escapes = 1; level-- }
  function is_unfinished() { return quote != "" || level > 0 || arithmetic_depth > 0 }'

# Commands that read, move or print text, or talk to git and GitHub: text handed to one of them is never run.
readonly NEVER_RUN_TEXT=' [ cat cd cp cut date diff done echo egrep esac false fgrep fi for gh git grep head jq ls mkdir mv printf pwd rg rm sed sleep sort tail tee test touch tr true uniq wc '

# can_text_run <command without its heredoc bodies>: succeeds when text the command prints or writes may then run: it is piped or written
# somewhere, and the command that takes it, or a later one, is none of NEVER_RUN_TEXT (a shell, an interpreter, a
# script by its path). The list names what is safe, so a command nobody thought of counts as one that runs text.
can_text_run() {
  printf '%s\n' "$1" | awk -v safe="$NEVER_RUN_TEXT" "$UNQUOTE_AWK"'
    { code_line = get_unquoted_line($0); code = code code_line (sub(/\\$/, "", code) ? " " : (quote == "" ? ";" : " ")) }
    END {
      if (is_unfinished()) exit 0
      gsub(/[0-9]*>&[0-9-]+|(&|[0-9]*)>>?[ \t]*\/dev\/null/, " ", code)
      gsub(/[$][(]/, "(", code)
      segment_count = split(code, segments, /[;&|()`]/)
      rest = code
      for (i = 1; i <= segment_count; i++) {
        segment = segments[i]
        sub(/^[ \t]+/, "", segment)
        while (sub(/^([A-Za-z_][A-Za-z0-9_]*=[^ \t]*|!|[{]|if|then|else|elif|while|until|do|time)([ \t]+|$)/, "", segment)) { }
        if (!has_text && (segment ~ /^(echo|printf|grep|egrep|fgrep|rg)[ \t]/ || segment ~ /<</)) { has_text = 1; is_sent = (rest ~ /[|>]|<</) }
        if (segment ~ /^rg[ \t].*--pre([ \t=]|$)/) exit 0
        word = segment; sub(/[ \t].*$/, "", word); sub(/^(\/usr|\/usr\/local|\/opt\/homebrew)?\/bin\//, "", word)
        if (has_text && is_sent && word != "" && word != "}" && index(safe, " " word " ") == 0) exit 0
        rest = substr(rest, length(segments[i]) + 2) # past the one-character separator
      }
      exit 1
    }'
}

# Prints <command> without its heredoc bodies; the line that opens each heredoc stays. A body goes only once its
# terminator line has come, and a "<<" that opens nothing (inside quotes, after "#", in arithmetic) is not read as one
# (get_unquoted_line). A heredoc fed to a shell is kept, since that body runs. A here-string (<<<) is not a heredoc. Of
# two heredocs opened on one line only the first body goes, which can add a reminder, never cost one. As bash(1), "Here
# Documents", has it: the delimiter is the word after quote removal, the body ends at a line holding only it, and "<<-"
# strips leading tabs from the body and from that line.
drop_heredoc_bodies() {
  printf '%s\n' "$1" | awk "$UNQUOTE_AWK"'
    function print_held(   i) { for (i = 1; i <= held_count; i++) print held[i]; held_count = 0 }
    terminator != "" {
      line = $0
      # Without jq the tabs in the payload arrive still escaped, as a backslash and a t.
      if (strips_tabs) sub(/^(\t|\\t)+/, "", line)
      if (line == terminator) { held_count = 0; terminator = "" }
      else held[++held_count] = $0
      next
    }
    {
      print
      code = get_unquoted_line($0)
      if (code ~ /(^|[^[:alnum:]_.-])(bash|sh|zsh|dash|ksh|source|eval|ssh)([[:space:]].*)?<</) next
      if (match(code, /(^|[^<])<<-?[ \t]*\\*[^ \t;&|<>()"\047\\]+/)) {
        terminator = substr(code, RSTART, RLENGTH)
        strips_tabs = (terminator ~ /<<-/)
        sub(/^.*<<-?[ \t]*/, "", terminator)
        gsub(/\\/, "", terminator)
      }
    }
    END { print_held() }'
}

# drop_written_text <command>: the command without its heredoc bodies (text it writes or sends is not what it runs), or
# unchanged when a body holds a command substitution, which runs as the text is written.
drop_written_text() {
  local command_without_bodies
  command_without_bodies=$(drop_heredoc_bodies "$1")
  if [ "$(count_substitutions "$command_without_bodies")" = "$(count_substitutions "$1")" ]; then printf '%s' "$command_without_bodies"; else printf '%s' "$1"; fi
}
count_substitutions() { printf '%s' "$1" | grep -Eo '[$][(]|`' | wc -l | tr -d ' '; }

# walk_segments <command> <dir> <callback>: calls <callback> <segment> <dir> for each shell segment of
# the command, following any "cd" before it (the directory the segment runs in), with a commit
# message's text emptied (without_commit_message), and without text it only prints, searches for
# (drop_mentioned_text) or writes (drop_written_text), unless that text may run (can_text_run). Stops and fails as
# soon as the callback fails; succeeds when every segment passed.
walk_segments() {
  local command=$1 dir=$2 callback=$3 segment target has_idle_text=false command_without_bodies=$1
  # Every Bash call comes through here in each guard, so a process starts only for a segment that needs one.
  if [[ $command == *'<<'* || $command =~ (^|[^[:alnum:]_])(echo|printf|grep|egrep|fgrep|rg)[[:space:]] ]]; then
    [[ $command != *'<<'* ]] || command_without_bodies=$(drop_written_text "$command")
    if ! can_text_run "$command_without_bodies"; then has_idle_text=true; command=$command_without_bodies; fi
  fi
  while IFS= read -r segment; do
    if [[ $segment =~ ^[[:space:]]*cd[[:space:]]+([^[:space:]]+)[[:space:]]*$ ]]; then
      target=${BASH_REMATCH[1]//[\"\']/}
      case "$target" in
        "~"*) target="$HOME${target#"~"}" ;;
        /*) ;;
        *) target="$dir/$target" ;;
      esac
      dir=$target
      continue
    fi
    ! $has_idle_text || segment=$(drop_mentioned_text "$segment")
    [[ $segment != *commit* ]] || segment=$(without_commit_message "$segment")
    "$callback" "$segment" "$dir" || return 1
  done <<EOF
$(split_segments "$command")
EOF
}

# get_guard_denial <guard script> <command> <dir> [<transcript>]: why the guard would refuse the command, or nothing.
get_guard_denial() {
  jq -nc --arg command "$2" --arg cwd "$3" --arg transcript "${4:-}" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, transcript_path: $transcript, tool_input: {command: $command}}' \
    | bash "$(dirname "${BASH_SOURCE[0]}")/../$1" 2>/dev/null \
    | jq -r '.hookSpecificOutput | select(.permissionDecision == "deny") | .permissionDecisionReason' 2>/dev/null
}

# print_pretooluse_deny <reason>: the PreToolUse deny JSON for a reason in plain text.
print_pretooluse_deny() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' \
    "$(printf '%s' "$1" | LC_ALL=C tr -d '\000-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"
}

# is_commit_staging_all <word>...: true when the words after `git commit` add every tracked change to the
# commit (-a, --all, or -a inside a cluster such as -am; -u<mode> is the untracked-files option, not -a).
is_commit_staging_all() {
  local word
  for word in "$@"; do
    case "$word" in
      --all) return 0 ;;
      --* | -u*) ;;
      -*a*) return 0 ;;
    esac
  done
  return 1
}

# The default branch of the repository in $1 as a ref that exists, or nothing.
get_default_branch_ref() {
  local dir=$1 remote_default candidate
  remote_default=$(git -C "$dir" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null) || remote_default=""
  for candidate in $remote_default origin/main origin/master main master; do
    git -C "$dir" rev-parse -q --verify "$candidate^{commit}" >/dev/null 2>&1 && { printf '%s' "$candidate"; return; }
  done
}

# True when the repository in $1 is concluding a merge (MERGE_HEAD) of a commit the default branch
# already has: its staged diff carries the default branch's own changes, not this branch's.
is_default_branch_merge() {
  local dir=$1 merge_head default_branch_ref
  merge_head=$(git -C "$dir" rev-parse -q --verify MERGE_HEAD 2>/dev/null) || return 1
  default_branch_ref=$(get_default_branch_ref "$dir")
  # With no default branch the ref is empty and merge-base fails, so nothing is skipped.
  git -C "$dir" merge-base --is-ancestor "$merge_head" "$default_branch_ref" 2>/dev/null
}

# State a command's earlier segments leave for the guard of a later one. A guard runs before the whole
# command, so it sees the index, HEAD and the working tree as they are now, not as the command's own
# `git add`, `git commit` or other steps leave them. note_chain_segment records those steps for the
# guards; get_commit_diff replays the staging.
CHAIN_STAGING=()
CHAIN_PENDING_COMMAND=false
CHAIN_RAN_COMMAND_BEFORE_STAGING=false
CHAIN_MOVED_HEAD=false
readonly UNJUDGEABLE_COMMIT_REASON='this one command runs other commands before it stages or commits, so what it commits cannot be known before it runs. Stage in one command, then commit in the next.'
readonly MOVED_HEAD_REASON='this one command commits, merges, switches branch or otherwise moves HEAD and then publishes, so the guard would judge the branch from before it. Commit in one command, then run this one.'

# note_chain_segment <segment> <dir>: call for each segment, in order, before judging it. Records a
# `git add` in CHAIN_STAGING; a commit, switch or other HEAD move in CHAIN_MOVED_HEAD; and any command
# other than a git subcommand that leaves the index and working tree alone in CHAIN_PENDING_COMMAND,
# which becomes CHAIN_RAN_COMMAND_BEFORE_STAGING when staging follows it. A git subcommand that
# rewrites the index or working tree some other way (rm, checkout, merge --squash, stash pop...) is
# recorded as `add -A` that ran after a command, so a commit after it is unjudgeable.
note_chain_segment() {
  local segment=$1 dir=$2 words_text words=()
  words_text=$(git_words "$segment")
  if [ -n "$words_text" ]; then
    read -ra words <<< "$words_text"
    parse_git_command "$dir" "${words[@]}"
    case "${GIT_ARGS[0]:-}" in
      commit | merge | cherry-pick | rebase | am | pull | revert | reset | checkout | switch) CHAIN_MOVED_HEAD=true ;;
    esac
    case "${GIT_ARGS[0]:-}" in
      add)
        CHAIN_STAGING+=("$GIT_DIR"$'\t'"${GIT_ARGS[*]}")
        if $CHAIN_PENDING_COMMAND; then CHAIN_RAN_COMMAND_BEFORE_STAGING=true; fi
        CHAIN_PENDING_COMMAND=false
        return ;;
      rm | mv | apply | stash | restore | merge | cherry-pick | revert | am | pull | reset | checkout | switch | rebase)
        CHAIN_STAGING+=("$GIT_DIR"$'\t'"add -A")
        CHAIN_RAN_COMMAND_BEFORE_STAGING=true
        return ;;
      commit | status | diff | log | show | rev-parse | fetch | branch | remote | config | ls-files | describe | worktree) return ;;
    esac
  fi
  printf '%s' "$segment" | grep -q '[^[:space:]]' || return 0
  CHAIN_PENDING_COMMAND=true
}

# is_commit_unjudgeable <dir> <word>...: true when the words after `git commit` commit something an
# earlier command of this one command may still change: what it stages (a command ran before the
# staging), or the working tree it reads (-a, or paths).
is_commit_unjudgeable() {
  local dir=$1
  shift
  if $CHAIN_RAN_COMMAND_BEFORE_STAGING; then return 0; fi
  if $CHAIN_PENDING_COMMAND; then
    is_commit_staging_all "$@" || [ -n "$(get_commit_paths "$dir" "$@")" ]
    return
  fi
  return 1
}

# get_commit_paths <dir> <word>...: the paths named on a `git commit` (words after `commit`), which it
# commits as the working tree has them, ignoring the index. Option values are skipped; a word that
# isn't an existing path is not one.
get_commit_paths() {
  local dir=$1 word skip=false after_dashes=false
  shift
  for word in "$@"; do
    if $skip; then skip=false; continue; fi
    if ! $after_dashes; then
      case "$word" in
        --) after_dashes=true; continue ;;
        --message | --file | --author | --date | --reuse-message | --reedit-message | --template | --cleanup | --fixup | --squash) skip=true; continue ;;
        --*) continue ;;
        -*[mFCct]) skip=true; continue ;;
        -*) continue ;;
      esac
    fi
    [ -e "$dir/$word" ] && printf '%s\n' "$word"
  done
}

# get_commit_diff <dir> "<diff options>" <word>...: the diff a `git commit` with these words after
# `commit` would record. The staged diff; with -a/--all, the working tree against HEAD; with paths,
# those paths in the working tree; after a `git add` earlier in the same command, the index (and the
# paths, and -a) with that add replayed on a copy. A repository with no commit yet is diffed against
# the empty tree.
get_commit_diff() {
  local dir=$1 options=$2 base=HEAD commit_path commit_paths=() staging_record staging_record_dir staging_record_words staging_words=() scratch_dir temp_index index_file
  shift 2
  git -C "$dir" rev-parse -q --verify HEAD >/dev/null 2>&1 || base=$(git -C "$dir" hash-object -t tree /dev/null)
  while IFS= read -r commit_path; do commit_paths+=("$commit_path"); done < <(get_commit_paths "$dir" "$@")
  # shellcheck disable=SC2086 # $options is a list of diff options
  if [ "${#CHAIN_STAGING[@]}" -gt 0 ]; then
    scratch_dir=$(mktemp -d)
    temp_index="$scratch_dir/index"
    index_file=$(git -C "$dir" rev-parse --git-path index)
    case "$index_file" in /*) ;; *) index_file="$dir/$index_file" ;; esac
    # -p: a newer copy would hide an edit made in the second the index was written (git compares the two times).
    cp -p "$index_file" "$temp_index" 2>/dev/null || true
    for staging_record in "${CHAIN_STAGING[@]}"; do
      staging_record_dir=${staging_record%%$'\t'*}
      staging_record_words=${staging_record#*$'\t'}
      [ "$staging_record_dir" = "$dir" ] || continue
      read -ra staging_words <<< "$staging_record_words"
      # A replay git rejects is treated as add -A, so the diff errs toward more than the commit will hold.
      GIT_INDEX_FILE=$temp_index git -C "$dir" "${staging_words[@]}" >/dev/null 2>&1 \
        || GIT_INDEX_FILE=$temp_index git -C "$dir" add -A >/dev/null 2>&1
    done
    if is_commit_staging_all "$@"; then GIT_INDEX_FILE=$temp_index git -C "$dir" add -u >/dev/null 2>&1; fi
    if [ "${#commit_paths[@]}" -gt 0 ]; then GIT_INDEX_FILE=$temp_index git -C "$dir" add -- "${commit_paths[@]}" >/dev/null 2>&1; fi
    GIT_INDEX_FILE=$temp_index git -C "$dir" diff --cached $options --no-color --no-ext-diff --no-renames "$base" -- ${commit_paths[@]+"${commit_paths[@]}"}
    rm -rf "$scratch_dir"
  elif [ "${#commit_paths[@]}" -gt 0 ]; then
    git -C "$dir" diff $options --no-color --no-ext-diff --no-renames "$base" -- "${commit_paths[@]}"
  elif is_commit_staging_all "$@"; then
    git -C "$dir" diff $options --no-color --no-ext-diff --no-renames "$base"
  else
    git -C "$dir" diff --cached $options --no-color --no-ext-diff --no-renames "$base"
  fi
}

# branch_start_time <dir>: the time (epoch seconds) the branch began: the creation of the branch or the commit
# time of the oldest commit the repository in <dir> has that the default branch lacks, whichever is
# earlier; nothing when it has no such commit (on the default branch itself, a new branch with no
# commit yet, or no default branch).
branch_start_time() {
  local dir=$1 base first_commit_time created
  base=$(get_default_branch_ref "$dir")
  [ -n "$base" ] || return 0
  first_commit_time=$(git -C "$dir" log --format=%ct "$base..HEAD" 2>/dev/null | sort -n | head -1)
  [ -n "$first_commit_time" ] || return 0
  created=$(get_branch_created_time "$dir")
  # The branch began when it was created, which is before its first commit: a phrase typed in between
  # (just before that first commit) is on the branch.
  if [ -n "$created" ] && [ "$created" -lt "$first_commit_time" ]; then printf '%s' "$created"; else printf '%s' "$first_commit_time"; fi
}

# get_branch_created_time <dir>: the time (epoch seconds) the current branch was created, from its oldest
# reflog entry; nothing on the default branch itself, on a detached HEAD or with no reflog.
get_branch_created_time() {
  local dir=$1 base branch has_default_base=false is_default_branch_name=false is_off_default_branch=false
  base=$(get_default_branch_ref "$dir")
  branch=$(git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null) || return 0
  [ -z "$base" ] || has_default_base=true
  [ "$branch" != "$base" ] && [ "$branch" != "${base#*/}" ] || is_default_branch_name=true
  if $has_default_base && ! $is_default_branch_name; then is_off_default_branch=true; fi
  $is_off_default_branch || return 0
  git -C "$dir" reflog show --date=unix --format='%gd' "refs/heads/$branch" 2>/dev/null | tail -n 1 | sed -nE 's/^.*@\{([0-9]+)\}$/\1/p'
}

# user_approved <transcript> <phrase> [<dir>]: succeeds only when a message the person typed in the session
# transcript (a JSONL file) contains <phrase>, case-insensitive, and was typed on this branch (at or after
# branch_start_time), so one phrase covers every later command on the branch and an older one covers nothing.
# With no branch of its own, or a message with no timestamp, only the latest typed message counts. A typed
# message is read as feedback-ledger.sh reads one (kc-reviewer's lib/typed-message.jq); no transcript, no jq
# or no typed message means not approved.
user_approved() {
  get_typed_texts "$1" "${3:-.}" | grep -qiF -- "$2"
}

# count_typed_phrase <transcript> <phrase> [<dir>]: how many lines of the messages user_approved reads contain
# <phrase>, case-insensitive; 0 when none or when the transcript cannot be read. A guard that lets one more
# step through for each typed phrase counts them.
count_typed_phrase() {
  get_typed_texts "$1" "${3:-.}" | grep -ciF -- "$2" || true
}

# get_typed_texts <transcript> [<dir>]: prints the messages user_approved reads, one text per line; nothing when
# the transcript cannot be read. In a worker session another session types into, every message looks typed by the
# person and none is: whoever starts the worker sets CLAUDE_PERSON_TRANSCRIPT to the transcript of the session the
# person uses, and their words are read from there, so a real approval reaches the worker and a relayed one does not.
get_typed_texts() {
  local transcript=${CLAUDE_PERSON_TRANSCRIPT:-$1} dir=${2:-.} since created=""
  [ -n "$transcript" ] && [ -r "$transcript" ] && command -v jq >/dev/null 2>&1 || return 0
  since=$(branch_start_time "$dir")
  [ -n "$since" ] || created=$(get_branch_created_time "$dir")
  jq -rs -L "$(kit_plugin_root kc-reviewer)/scripts/lib" --argjson since "${since:-null}" --argjson created "${created:-null}" 'include "typed-message";
    def latest_typed: (map(is_typed_message) | rindex(true)) as $last | if $last == null then empty else .[$last] | typed_texts end;
    if $since == null and $created == null then latest_typed
    elif $since == null then
      # A new branch with no commit yet: every message typed since it was created, and the latest one.
      (map(is_typed_message) | rindex(true)) as $last
      | to_entries[] | select(.value | is_typed_message) | select(.key == $last or (.value | get_entry_time) >= $created) | .value | typed_texts
    else
      .[] | select(is_typed_message and get_entry_time >= $since) | typed_texts
    end' "$transcript" 2>/dev/null
}

# get_plan_value <step> <dir> <transcript>: prints the step's value from the branch's approved process
# plan (process-plan.sh value), or nothing when there is no plan, it is not approved or the work grew past it.
get_plan_value() {
  bash "$(dirname "${BASH_SOURCE[0]}")/../process-plan.sh" value "$1" --dir "$2" --transcript "$3" 2>/dev/null
}

# read_change_class <dir> <change-class.sh option>...: prints prose_small, code_small or full for the
# change (change-class.sh); full when it cannot be read.
read_change_class() {
  local dir=$1 class
  shift
  class=$(bash "$(dirname "${BASH_SOURCE[0]}")/../change-class.sh" --dir "$dir" "$@" 2>/dev/null | sed -n 's/^CLASS=//p')
  printf '%s' "${class:-full}"
}

# is_small_class <class>: succeeds for a class that needs no review pass receipt: prose_small, or
# code_small (pass-size.sh small with no risk: line). full, and anything unreadable, fails.
is_small_class() {
  case "${1:-}" in
    prose_small | code_small) return 0 ;;
    *) return 1 ;;
  esac
}

# needed_phrases_sentence <dir> <this guard's phrase>: the sentence a block that needs the user's typed
# words ends with: every phrase the remaining steps need (approvals-needed.sh, this guard's first),
# so the user types one message. Prints nothing in check-only mode (KC_CHECK_ONLY=1), where
# approvals-needed.sh runs the guards.
needed_phrases_sentence() {
  local dir=$1 own=$2 phrases
  [ "${KC_CHECK_ONLY:-0}" != 1 ] || return 0
  phrases=$({ printf '%s\n' "$own"; bash "$(dirname "${BASH_SOURCE[0]}")/../approvals-needed.sh" --dir "$dir" 2>/dev/null; } | awk 'NF && !seen[$0]++ { printf "%s\"%s\"", (n++ ? ", " : ""), $0 }')
  printf ' Every phrase the remaining steps (commit, pull request, merge) need, so the user types one message: %s.' "$phrases"
}
