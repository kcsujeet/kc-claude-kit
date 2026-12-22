#!/usr/bin/env bash
# PreToolUse guard for Bash: blocks GitHub review writes that lack the
# approval token.
#
# A write is `gh pr comment`, `gh pr review`, `gh issue comment`, or a
# `gh api` call on a PR's or issue's comments or reviews that uses a write
# method (-X/--method POST, PATCH, PUT or DELETE, or any -f/-F/--field/
# --raw-field/--input without an explicit GET). Such a command passes only
# when it contains the literal KC_REVIEW_POST_APPROVED=1, which the
# kc-reviewer:comment-on-pr skill adds after the user's explicit post signal.
#
# A comment or a reply (`gh pr comment`, a `gh api` post on a pull request's comments) needs neither the
# token nor the shown text when the signed-in GitHub user (`gh api user`) wrote that pull request; every
# other check below still runs. When either name can't be read, the rule above holds.
#
# With the token present, each body the command posts must also be text the user was shown
# before their latest message (the post signal): the guard reads the transcript (the payload's
# `transcript_path`) and denies a body that appears in no assistant text before that message. So
# the posted text is the text the user approved: a draft shown only after the question, or one
# with a placeholder (`<full SHA>`), is caught here. Bodies are read from -f/-F/--field/
# --raw-field body=..., --body/-b, and --input JSON (top-level body, comments[].body). A body it
# can't read reliably (a file argument, a shell substitution other than a quoted heredoc, an
# unbalanced quote, an unreadable --input file) is skipped, and no transcript means no check:
# the guard never blocks what it can't read. Needs jq for the transcript; without jq the shown
# check is skipped and only the token is enforced.
#
# With the token present, inline review comments must also come from build-comment-payloads.sh,
# which runs the draft checks (format, a reproduced issue, a capture of any screen a comment is
# about): a review posted with --input whose comments array is not empty needs the builder's
# `<file>.checked` stamp, holding the file's SHA-256, so a payload written or edited by hand
# is denied; and a new inline comment through the single-comment endpoint
# (`pulls/<n>/comments` without an id) is denied, since the builder never makes one.
#
# With the token present, a review write (a comment, a review, an approval) is also denied while
# the review's QA receipt fails check-walk-receipt.sh. The review is the `$KC_REVIEW_DIR` folder,
# or else the saved `${TMPDIR:-/tmp}/kc-review-*` folder (gather-review.sh, last day) with the
# newest meta.env whose `URL=` is this repo (the command's -R, URL or api path, else the origin
# remote) and whose `PR=<n>` is the pull request the command names, wherever its flags sit or in
# a URL or api path; a command that names none takes the newest folder of the repo. It holds
# review.diff, changed-files.txt and walk-receipt.tsv: select-topics.sh is run on the first two, and
# each `qa-item:` it prints needs a line in the receipt. No review folder, or no qa-item
# (QA=not-required), means no check. QA is the default where the change has something to try, and
# skipping it is the person's call: when a message the person typed (kc-process's user_approved) holds
# "skip QA" or "post without QA", the post passes and the guard records `skipped<TAB>person: <their
# words>` in the receipt, which check-walk-receipt.sh accepts. A skipped line with no such typed words
# (written by the agent) is refused.
#
# With the token present, a body that gives a review verdict (a `### Review:` heading or a
# `Verdict: PASSED|FAILED` line) is also run through check-review-report.sh (the report leads with
# the does-it-work section and labels style findings) and, when the saved review has a verdicts/
# folder, check-report-findings.sh (every confirmed finding is in it or on a Dropped: line); a body
# that asks whether to run QA or try the change in the app is denied too, since QA is required.
#
# With the token present, an approval (`gh pr review --approve`, or a reviews api write with event
# APPROVE) is also compared with the head the review covered: the pull request's current head
# (`gh pr view --json headRefOid`) against HEAD_SHA in the review folder's meta.env. When they
# differ and any file the pull request changes differs between the two commits, the approval is
# denied, naming the files: the new commits were not reviewed, unless the move was a rebase:
# `git range-diff` of the reviewed commits (merge-base with origin/<the pull request's base
# branch> up to the reviewed head) against the current ones then shows every one unchanged (only "="
# pairs), and the approval goes through with a one-line note. A commit changed, added or dropped
# is named in the denial; a base branch or commit this clone lacks keeps the denial and says to
# fetch. When they differ only by commits
# that touch none of the pull request's files (the default branch merged in), the approval goes
# through with a one-line systemMessage saying so. A head, file list or commit it can't read means
# no check.
#
# Output: the PreToolUse deny JSON on a blocked write, nothing otherwise (or the one-line note).
# Always exits 0. Hook schema: https://code.claude.com/docs/en/hooks
#
# KC_GUARD_NO_JQ=1 forces the sed fallback (used by the tests).

set -u

# shellcheck source=lib/hook-payload.sh
. "$(dirname "$0")/lib/hook-payload.sh"
# shellcheck source=lib/file-sha256.sh
. "$(dirname "$0")/lib/file-sha256.sh"
# shellcheck source=lib/review-dir.sh
. "$(dirname "$0")/lib/review-dir.sh"
# shellcheck source=lib/kit-path.sh
. "$(dirname "$0")/lib/kit-path.sh"

readonly APPROVAL_TOKEN='KC_REVIEW_POST_APPROVED=1'

readonly REVIEW_ENDPOINT='(pulls|issues)/([0-9]+/(comments|reviews)|comments/[0-9]+)'
readonly WRITE_METHOD='(-X|--method)[[:space:]=]*["'"'"']?(POST|PATCH|PUT|DELETE)'
readonly GET_METHOD='(-X|--method)[[:space:]=]*["'"'"']?GET([^[:alpha:]]|$)'
readonly FIELD_FLAG='(^|[[:space:]])(-f|-F|--field|--raw-field|--input)([[:space:]=]|[^[:space:]-]|$)'

is_review_write_segment() {
  local segment="$1"
  if printf '%s' "$segment" | grep -Eq "${GH_COMMAND_START}(pr[[:space:]]+(comment|review)|issue[[:space:]]+comment)([[:space:]]|$)"; then
    return 0
  fi
  if ! printf '%s' "$segment" | grep -Eq "${GH_COMMAND_START}api([[:space:]]|$)"; then
    return 1
  fi
  if ! printf '%s' "$segment" | grep -Eq "$REVIEW_ENDPOINT"; then
    return 1
  fi
  if printf '%s' "$segment" | grep -Eiq "$WRITE_METHOD"; then
    return 0
  fi
  if printf '%s' "$segment" | grep -Eiq "$GET_METHOD"; then
    return 1
  fi
  printf '%s' "$segment" | grep -Eq "$FIELD_FLAG"
}

contains_review_write() {
  local segment
  while IFS= read -r segment; do
    if is_review_write_segment "$segment"; then
      return 0
    fi
  done <<EOF
$(split_segments "$1")
EOF
  return 1
}

# Prints the command as tokens, each ended by an RS byte (0x1e), the way a shell would split it:
# quotes and backslashes resolved, and an unquoted newline, ; & or | printed as a token holding
# one GS byte (0x1d). An unbalanced quote prints a token holding one US byte (0x1f) last.
tokenize() {
  CMD="$1" awk 'BEGIN {
    s = ENVIRON["CMD"]; n = length(s); q = 0; tok = ""; has = 0
    for (i = 1; i <= n; i++) {
      c = substr(s, i, 1)
      if (q == 1) { if (c == "\047") q = 0; else tok = tok c; continue }
      if (q == 2) {
        if (c == "\"") q = 0
        else if (c == "\\" && index("\"\\$`", substr(s, i + 1, 1))) { i++; tok = tok substr(s, i, 1) }
        else tok = tok c
        continue
      }
      if (c == "\047") { q = 1; has = 1 }
      else if (c == "\"") { q = 2; has = 1 }
      else if (c == "\\") { i++; if (substr(s, i, 1) != "\n") { tok = tok substr(s, i, 1); has = 1 } }
      else if (c == " " || c == "\t") { if (has) printf "%s\036", tok; tok = ""; has = 0 }
      else if (c == "\n" || c == ";" || c == "&" || c == "|") {
        if (has) printf "%s\036", tok; tok = ""; has = 0; printf "\035\036"
      }
      else { tok = tok c; has = 1 }
    }
    if (q != 0) { printf "\037\036"; exit }
    if (has) printf "%s\036", tok
  }'
}

# A body written as "$(cat <<'EOF' ... EOF)" is the text between the delimiters; anything else
# starting with $( or a backtick is a substitution whose result can't be known here.
unwrap_heredoc() {
  local value=$1 first delimiter
  # shellcheck disable=SC2016 # literal $( patterns
  case "$value" in
    '$(cat <<'*) ;;
    '$('* | '`'*) return 1 ;;
    *) printf '%s' "$value"; return 0 ;;
  esac
  first=${value%%$'\n'*}
  delimiter=$(printf '%s' "$first" | sed -nE "s/^\\\$\\(cat <<-?[\"']?([A-Za-z_][A-Za-z0-9_]*)[\"']?.*/\\1/p")
  [ -n "$delimiter" ] || return 1
  printf '%s\n' "${value#*$'\n'}" | DELIM="$delimiter" awk '
    { stripped = $0; sub(/^[ \t]+/, "", stripped) }
    stripped == ENVIRON["DELIM"] || stripped == ENVIRON["DELIM"] ")" { exit }
    { lines[++n] = $0 }
    END { for (i = 1; i <= n; i++) printf "%s%s", lines[i], (i < n ? "\n" : "") }'
}

# Prints each body a command would post, one per RS-terminated (0x1e) record.
extract_bodies() {
  local -a tokens=()
  local segment_has_write token next value file
  while IFS= read -r -d $'\036' token; do
    tokens+=("$token")
  done <<EOF
$(tokenize "$1")
EOF
  tokens+=($'\035')
  local -a segment=()
  local i
  for ((i = 0; i < ${#tokens[@]}; i++)); do
    token=${tokens[$i]}
    if [ "$token" = $'\037' ]; then
      return 0
    fi
    if [ "$token" != $'\035' ]; then
      segment+=("$token")
      continue
    fi
    segment_has_write=0
    if [ "${#segment[@]}" -gt 0 ] && is_review_write_segment "${segment[*]}"; then
      segment_has_write=1
    fi
    if [ "$segment_has_write" = 1 ]; then
      local j=0 count=${#segment[@]}
      while [ "$j" -lt "$count" ]; do
        token=${segment[$j]}
        next=""
        [ $((j + 1)) -lt "$count" ] && next=${segment[$((j + 1))]}
        value=""
        file=""
        case "$token" in
          -f | --raw-field) case "$next" in body=*) value=${next#body=} ;; esac; j=$((j + 1)) ;;
          -F | --field) case "$next" in body=@*) ;; body=*) value=${next#body=} ;; esac; j=$((j + 1)) ;;
          -fbody=*) value=${token#-fbody=} ;;
          -Fbody=@*) ;;
          -Fbody=*) value=${token#-Fbody=} ;;
          --raw-field=body=*) value=${token#--raw-field=body=} ;;
          --field=body=@*) ;;
          --field=body=*) value=${token#--field=body=} ;;
          --body | -b) value=$next; j=$((j + 1)) ;;
          --body=*) value=${token#--body=} ;;
          --input) file=$next; j=$((j + 1)) ;;
          --input=*) file=${token#--input=} ;;
        esac
        if [ -n "$value" ] && value=$(unwrap_heredoc "$value"); then
          printf '%s\036' "$value"
        fi
        if [ -n "$file" ] && [ "$file" != - ] && [ -f "$file" ] && command -v jq >/dev/null 2>&1; then
          jq -j '[.body?, (.comments[]?.body?)] | .[] | select(type == "string" and . != "") | ., "\u001e"' "$file" 2>/dev/null
        fi
        j=$((j + 1))
      done
    fi
    segment=()
  done
}

# Text as the user would match it by eye: no blockquote markers, whitespace collapsed, no
# surrounding backticks or quotes.
normalize_text() {
  sed -E 's/^[[:space:]]*(>[[:space:]]?)+//' \
    | tr '[:space:]' ' ' | tr -s ' ' \
    | sed -E 's/^ //; s/ $//; s/^[`"'"'"']+//; s/[`"'"'"']+$//'
}

# Prints the normalized text of every assistant message before the user's latest typed message.
shown_text() {
  jq -rs -L "$(dirname "$0")/lib" 'include "typed-message";
    (map(is_typed_message) | rindex(true)) as $last
    | (if $last == null then [] else .[:$last] end)
    | .[] | select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text' \
    "$1" 2>/dev/null | normalize_text
}

# Prints the deny JSON when a body is missing from what the user was shown; nothing when all were
# shown or the check can't run.
unshown_body_verdict() {
  local command=$1 transcript=$2 shown body normalized reason
  [ -n "$transcript" ] && [ -r "$transcript" ] && command -v jq >/dev/null 2>&1 || return 0
  shown=$(shown_text "$transcript")
  while IFS= read -r -d $'\036' body; do
    normalized=$(printf '%s' "$body" | normalize_text)
    [ -n "$normalized" ] || continue
    case "$shown" in
      *"$normalized"*) ;;
      *)
        reason="Blocked by the kc-reviewer plugin: the text this command posts was not shown to the user before their latest message. Not shown verbatim: \"$(printf '%s' "$normalized" | cut -c1-80)\". Show the full final draft in a message (real commit SHAs, no placeholders, exactly the text that will be posted), then ask, and post only after the user's next answer. Do not retry this command, and do not paste the draft and ask in the same message."
        printf '%s' "$reason" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
        return 0
        ;;
    esac
  done <<EOF
$(extract_bodies "$command")
EOF
}

# Prints the deny JSON when a token-carrying write posts inline review comments the payload
# builder did not check; nothing otherwise.
unchecked_comments_verdict() {
  local command=$1 segment review_payload_file reason=""
  while IFS= read -r segment; do
    is_review_write_segment "$segment" || continue
    if printf '%s' "$segment" | grep -Eq 'pulls/[0-9]+/comments([^/0-9]|$)'; then
      reason="this posts a new inline comment through the single-comment endpoint, which skips build-comment-payloads.sh and its checks (and shows on the PR as a review of its own)."
      break
    fi
    printf '%s' "$segment" | grep -Eq 'pulls/[0-9]+/reviews([^/0-9]|$)' || continue
    if printf '%s' "$segment" | grep -Eq "(^|[[:space:]])(-f|-F|--field|--raw-field)[[:space:]=]*[\"']?comments\\["; then
      reason="this sends inline review comments as fields, which skips build-comment-payloads.sh and its checks."
      break
    fi
    review_payload_file=$(printf '%s' "$segment" | sed -nE "s/.*--input[[:space:]=]+[\"']?([^[:space:]\"']+).*/\\1/p")
    # No --input and no comment fields: a review with only a top-level body.
    [ -n "$review_payload_file" ] || continue
    command -v jq >/dev/null 2>&1 || continue
    [ "$(jq '(.comments // []) | length' "$review_payload_file" 2>/dev/null)" = 0 ] && continue
    if [ ! -f "$review_payload_file.checked" ] || [ "$(cat "$review_payload_file.checked")" != "$(print_file_sha256 "$review_payload_file")" ]; then
      reason="the review payload $review_payload_file was not built, or was changed after it was built, by build-comment-payloads.sh, so its drafts never passed the checks (a reproduced issue, a capture of any screen a comment is about)."
      break
    fi
  done <<EOF
$(split_segments "$command")
EOF
  [ -n "$reason" ] || return 0
  printf 'Blocked by the kc-reviewer plugin: %s Write the drafts to a drafts file, run build-comment-payloads.sh, fix what it lists, show the drafts and its command to the user, and post only that command after their post signal.' "$reason" \
    | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
}

# Prints "<owner/repo>|<number>" for the first review write in the command: the number after the
# subcommand wherever its flags sit, or in a pull or issue URL or an api path; the repository from
# -R/--repo, the URL or the api path. A part the command does not name is empty.
read_review_target() {
  local -a tokens=() segment=()
  local token word previous="" expecting="" repo="" number="" in_subcommand=false
  local url_pattern='github\.com/([^/]+/[^/]+)/(pull|issues)/([0-9]+)'
  local api_pattern='repos/([^/]+/[^/]+)/(pulls|issues)/([0-9]+)'
  while IFS= read -r -d $'\036' token; do
    tokens+=("$token")
  done <<EOF
$(tokenize "$1")
EOF
  tokens+=($'\035')
  for token in "${tokens[@]}"; do
    if [ "$token" != $'\035' ]; then
      segment+=("$token")
      continue
    fi
    if [ "${#segment[@]}" -gt 0 ] && is_review_write_segment "${segment[*]}"; then
      for word in "${segment[@]}"; do
        if [ -n "$expecting" ]; then
          if [ "$expecting" = repo ] && [ -z "$repo" ]; then repo=$word; fi
          expecting=""
        elif [[ $word =~ $url_pattern || $word =~ $api_pattern ]]; then
          [ -n "$repo" ] || repo=${BASH_REMATCH[1]}
          [ -n "$number" ] || number=${BASH_REMATCH[3]}
        else
          case "$word" in
            -R | --repo) expecting=repo ;;
            --repo=*) [ -n "$repo" ] || repo=${word#--repo=} ;;
            -R?*) [ -n "$repo" ] || repo=${word#-R} ;;
            -b | --body | -F | --body-file | -f | --field | --raw-field | -H | --header | -X | --method | --input | -t | --title | --jq | -q | --template) expecting=skip ;;
            -*) ;;
            review | comment) case "$previous" in pr | issue) in_subcommand=true ;; esac ;;
            *[!0-9]* | '') ;;
            *) if [ "$in_subcommand" = true ] && [ -z "$number" ]; then number=$word; fi ;;
          esac
        fi
        previous=$word
      done
      break
    fi
    segment=()
  done
  case "$repo" in *'{'*) repo="" ;; esac
  printf '%s|%s' "$repo" "$number"
}

# The owner/repo of this checkout's origin remote on github.com; nothing for any other remote.
read_remote_repo() {
  git remote get-url origin 2>/dev/null | sed -nE 's#^.*github\.com[:/]([^/]+/[^/]+)$#\1#p' | sed 's#\.git$##'
}


# Prints the saved review folder this command's write is about: $KC_REVIEW_DIR, else the newest
# folder for the repo and pull request the command names; nothing if none.
find_command_review_dir() {
  local target target_repo target_number
  if [ -n "${KC_REVIEW_DIR:-}" ]; then
    printf '%s' "$KC_REVIEW_DIR"
    return 0
  fi
  target=$(read_review_target "$1")
  target_repo=${target%%|*}
  target_number=${target#*|}
  [ -n "$target_repo" ] || target_repo=$(read_remote_repo)
  find_review_dir "$target_repo" "$target_number"
}

# True when the command approves a pull request: `gh pr review --approve` (or -a), or a reviews
# api write whose event is APPROVE, given as a field or in the --input file.
is_approval_command() {
  local segment payload_file payload_event
  while IFS= read -r segment; do
    is_review_write_segment "$segment" || continue
    if printf '%s' "$segment" | grep -Eq "${GH_COMMAND_START}pr[[:space:]]+review([[:space:]]|$)"; then
      printf '%s' "$segment" | grep -Eq '(^|[[:space:]])(--approve|-a)([[:space:]]|$)' && return 0
      continue
    fi
    printf '%s' "$segment" | grep -Eq 'pulls/[0-9]+/reviews([^/0-9]|$)' || continue
    printf '%s' "$segment" | grep -Eq "event[=:][[:space:]\"']*APPROVE" && return 0
    payload_file=$(printf '%s' "$segment" | sed -nE "s/.*--input[[:space:]=]+[\"']?([^[:space:]\"']+).*/\\1/p")
    [ -f "$payload_file" ] || continue
    command -v jq >/dev/null 2>&1 || continue
    payload_event=$(jq -r '.event // empty' "$payload_file" 2>/dev/null)
    [ "$payload_event" = APPROVE ] && return 0
  done <<EOF
$(split_segments "$1")
EOF
  return 1
}

# Compares the reviewed commits with the current ones by `git range-diff`, both ranges taken from
# the merge-base with origin/<base> (the pull request's base branch). Prints "same" when every
# pair is "=", "changed: <marker, short sha and subject of each commit that differs>" when a
# commit changed, was added or dropped, and "unknown" when the base, a commit or range-diff is
# unavailable here.
# Usage: compare_reviewed_commits <base branch> <reviewed> <current>
compare_reviewed_commits() {
  local base_ref="origin/$1" reviewed=$2 current=$3 reviewed_base current_base pairs
  local short_sha_chars=7
  local has_base_name=false has_base_commit=false
  [ -n "$1" ] && has_base_name=true
  git rev-parse --verify -q "$base_ref^{commit}" >/dev/null 2>&1 && has_base_commit=true
  if ! "$has_base_name" || ! "$has_base_commit"; then
    echo unknown
    return 0
  fi
  reviewed_base=$(git merge-base "$base_ref" "$reviewed" 2>/dev/null) || { echo unknown; return 0; }
  current_base=$(git merge-base "$base_ref" "$current" 2>/dev/null) || { echo unknown; return 0; }
  pairs=$(git range-diff --no-color "$reviewed_base..$reviewed" "$current_base..$current" 2>/dev/null) || { echo unknown; return 0; }
  printf '%s\n' "$pairs" | awk -v n="$short_sha_chars" '
    match($0, /^ *[0-9-]+: +[0-9a-f-]+ [=!<>] +[0-9-]+: +[0-9a-f-]+ /) {
      split($0, f, " ")
      if (f[3] == "=") { same++; next }
      sha = (f[2] == "-") ? f[5] : f[2]
      differ = differ f[3] " " substr(sha, 1, n) " " substr($0, RLENGTH + 1) "; "
    }
    END { if (differ != "") print "changed: " differ; else if (same) print "same"; else print "unknown" }'
}

# For an approval of a pull request whose head moved since the review covered it: prints the deny
# JSON when a file the pull request changes differs between the two heads, or the one-line note
# when only commits touching none of its files came in; nothing when the heads match or can't be
# read.
get_moved_head_verdict() {
  local command=$1 review_dir target repo number reviewed current_head pr_files changed_files block_reason short_reviewed short_current changed_text base_branch commits_state
  local -a gh_target=() paths=()
  local file
  # The message is shown as a hook message, so the file list is cut to a short length.
  local short_sha_chars=7 max_changed_chars=400
  is_approval_command "$command" || return 0
  review_dir=$(find_command_review_dir "$command")
  has_review_files "$review_dir" || return 0
  reviewed=$(sed -n 's/^HEAD_SHA=//p' "$review_dir/meta.env" 2>/dev/null | head -n 1)
  [ -n "$reviewed" ] || return 0
  target=$(read_review_target "$command")
  repo=${target%%|*}
  number=${target#*|}
  [ -n "$number" ] && gh_target+=("$number")
  [ -n "$repo" ] && gh_target+=(-R "$repo")
  current_head=$(gh pr view ${gh_target[@]+"${gh_target[@]}"} --json headRefOid --jq .headRefOid 2>/dev/null) || return 0
  [ -n "$current_head" ] && [ "$current_head" != "$reviewed" ] || return 0
  pr_files=$(gh pr view ${gh_target[@]+"${gh_target[@]}"} --json files --jq '.files[].path' 2>/dev/null) || return 0
  [ -n "$pr_files" ] || return 0
  git cat-file -e "$reviewed^{commit}" 2>/dev/null && git cat-file -e "$current_head^{commit}" 2>/dev/null || return 0
  while IFS= read -r file; do paths+=("$file"); done <<EOF
$pr_files
EOF
  changed_files=$(git diff --name-only "$reviewed" "$current_head" -- "${paths[@]}" 2>/dev/null) || return 0
  short_reviewed=$(printf '%s' "$reviewed" | cut -c1-"$short_sha_chars")
  short_current=$(printf '%s' "$current_head" | cut -c1-"$short_sha_chars")
  if [ -z "$changed_files" ]; then
    printf 'the pull request head moved from %s to %s since the review, by commits that touch none of its files (a merge of the default branch), so the approval stands.' "$short_reviewed" "$short_current"
    return 0
  fi
  base_branch=$(gh pr view ${gh_target[@]+"${gh_target[@]}"} --json baseRefName --jq .baseRefName 2>/dev/null) || base_branch=
  commits_state=$(compare_reviewed_commits "$base_branch" "$reviewed" "$current_head")
  if [ "$commits_state" = same ]; then
    printf 'the pull request head moved from %s to %s since the review by a rebase: git range-diff shows every reviewed commit unchanged, so the approval stands.' "$short_reviewed" "$short_current"
    return 0
  fi
  changed_text=$(printf '%s' "$changed_files" | tr '\n' ' ' | sed 's/["\\]//g' | cut -c1-"$max_changed_chars")
  block_reason="Blocked by the kc-reviewer plugin: the pull request head is $short_current but the review covered $short_reviewed, and these files of the pull request changed in between: $changed_text. Review the new commits first (gather the review again, then test and grade them), then approve the head you reviewed."
  case "$commits_state" in
    changed:*) block_reason="$block_reason Commits that differ from the reviewed ones (range-diff: < dropped, > added, ! changed): $(printf '%s' "${commits_state#changed: }" | sed 's/["\\]//g' | cut -c1-"$max_changed_chars")" ;;
    *) block_reason="$block_reason If the head only moved by a rebase, fetch the pull request's base branch and head so git range-diff can compare the reviewed commits, then try again." ;;
  esac
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}' "$block_reason"
}

# Prints the deny JSON when the saved review has qa-items without a full receipt line; nothing
# otherwise, and nothing when no review folder or no select-topics.sh can be found.
# Prints the first message the person typed that holds a skip phrase (user_approved's messages: typed on this
# branch, never the agent's text or a relayed message), cut to one short line; nothing when there is none.
get_typed_skip_words() {
  local transcript=$1 process_root
  [ -n "$transcript" ] && [ -r "$transcript" ] || return 0
  process_root=$(kit_plugin_root kc-process 2>/dev/null) || return 0
  (
    # shellcheck source=/dev/null
    . "$process_root/scripts/lib/hook-input.sh" 2>/dev/null || exit 0
    # The new words count as a whole message; the older ones as a part of one, as they always did.
    { get_whole_typed_messages "$transcript" 'skip QA'; get_whole_typed_messages "$transcript" 'post without QA'; get_typed_texts "$transcript" . | grep -iF -e 'skip walk' -e 'post without walk'; } | head -n 1
  ) | tr '\t\r' '  ' | cut -c1-200
}

get_missing_qa_verdict() {
  local scripts_dir review_dir selected uses_file problems reason problem_text skip_words receipt
  # The reason is shown as a hook message, so the problem list is cut to a short length.
  local max_problem_chars=600
  scripts_dir=$(dirname "$0")
  review_dir=$(find_command_review_dir "$1")
  has_review_files "$review_dir" || return 0
  selected=$(mktemp)
  if ! bash "$scripts_dir/select-topics.sh" "$review_dir/review.diff" "$review_dir/changed-files.txt" . > "$selected" 2>/dev/null; then
    rm -f "$selected"
    return 0
  fi
  receipt=$review_dir/walk-receipt.tsv
  # A review with nothing to test has nothing to skip.
  grep -q '^qa-item: ' "$selected" || { rm -f "$selected"; return 0; }
  skip_words=$(get_typed_skip_words "${2:-}")
  if [ -r "$receipt" ] && awk -F'\t' '$1 == "skipped" { found = 1 } END { exit !found }' "$receipt"; then
    rm -f "$selected"
    [ -z "$skip_words" ] || return 0
    print_deny_reason "Blocked by the kc-reviewer plugin: the QA receipt in $review_dir has a skipped line, but the person has not typed skip QA or post without QA. Skipping QA is the person's call, so only their typed words skip it. Remove the line and test each item, or ask the person."
    return 0
  fi
  uses_file=$review_dir/uses.txt
  [ -r "$uses_file" ] || uses_file=""
  problems=$(bash "$scripts_dir/check-walk-receipt.sh" "$selected" "$receipt" "$uses_file" 2>&1) && { rm -f "$selected"; return 0; }
  rm -f "$selected"
  if [ -n "$skip_words" ]; then
    printf 'skipped\tperson: %s\n' "$skip_words" >> "$receipt"
    return 0
  fi
  problem_text=$(printf '%s' "$problems" | tr '\n' ' ' | sed 's/["\\]//g' | cut -c1-"$max_problem_chars")
  reason="Blocked by the kc-reviewer plugin: this review changed behaviour it has no QA receipt for, so it cannot be posted or approved yet. QA is the default where the change has something to try, and skipping it is the person's call: if they want to skip it, they type skip QA or post without QA. Otherwise test each item on its QA surface (browser, API, terminal, unit) and write one line per item to $review_dir/walk-receipt.tsv (path, what was seen, evidence of that surface: browser a screenshot or recording, api a curl request and its saved response, terminal or unit a run transcript, exit 0: run.txt). $problem_text"
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}' "$reason"
}

# True when the text on stdin gives a review verdict, in kc-reviewer:code-review's report shapes.
is_review_verdict() {
  grep -Eq '^#{2,4} Review:|Verdict:[^A-Za-z]*(PASSED|FAILED)'
}

# True when the text on stdin asks whether to test, QA or try the change in the running app: the
# review requires that QA, so it is never offered as a choice.
is_qa_offer() {
  grep -Eo '[^.!?]*\?' | grep -Eiq '(^|[^[:alnum:]])qa([^[:alnum:]]|$)|(^|[^[:alnum:]])(try(ing)?|test(ing)?|run(ning)?|check(ing)?|open(ing)?|see(ing)?|verify(ing)?)([^[:alnum:]].*)?[^[:alnum:]](the (running )?app|in the browser|the browser|locally|dev server|in a browser|on staging)([^[:alnum:]]|$)'
}

# Prints the deny JSON when a body the command posts gives a review verdict whose report leaves out
# what kc-reviewer:code-review's Step 4 requires (check-review-report.sh, and check-report-findings.sh when
# the saved review has a verdicts/ folder), or asks whether to test the app; nothing otherwise.
get_report_verdict() {
  local command=$1 scripts_dir review_dir body problems="" reason
  local max_problem_chars=900
  scripts_dir=$(dirname "$0")
  review_dir=$(find_command_review_dir "$command")
  while IFS= read -r -d $'\036' body; do
    if printf '%s' "$body" | is_qa_offer; then
      problems="$problems The body asks whether to test or try the change in the running app; the review requires that QA, so it is done and never offered as a choice."
    fi
    printf '%s' "$body" | is_review_verdict || continue
    problems="$problems $(printf '%s' "$body" | bash "$scripts_dir/check-review-report.sh" - 2>&1 | tr '\n' ' ')"
    if has_review_files "$review_dir" && [ -d "$review_dir/verdicts" ]; then
      problems="$problems $(printf '%s' "$body" | bash "$scripts_dir/check-report-findings.sh" "$review_dir/verdicts" - 2>&1 | tr '\n' ' ')"
    fi
  done <<EOF
$(extract_bodies "$command")
EOF
  problems=$(printf '%s' "$problems" | sed 's/["\\]//g; s/^ *//' | cut -c1-"$max_problem_chars")
  [ -n "$problems" ] || return 0
  reason="Blocked by the kc-reviewer plugin: this review body is not ready to post (kc-reviewer:code-review §G6, §G7). A verdict report leads with a \"Does it work / what can it break\" section (before and after numbers or not measured, and a Uses: line), marks naming and clarity findings (non-blocking), and names every finding a topic confirmed or lists it on a Dropped: line. Fix the body, show it again, then post. $problems"
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}' "$reason"
}

# Prints the deny JSON when a body the command posts carries an emoji or a stock softener ("if
# that's okay", "hope this helps"): kc-reviewer:comment-on-pr's tone rules, which prose alone did not hold.
get_tone_verdict() {
  local command=$1 found reason
  command -v perl >/dev/null 2>&1 || return 0
  found=$(extract_bodies "$command" | perl -CSD -0777 -ne '
    my (@found, %seen);
    for my $body (split /\x{1e}/) {
      # A verdict report marks severity with emoji by design (kc-reviewer:code-review).
      next if $body =~ /^#{2,4} Review:|Verdict:[^A-Za-z]*(?:PASSED|FAILED)/m;
      push @found, "an emoji" if $body =~ /[\x{1F300}-\x{1FAFF}\x{2600}-\x{27BF}\x{2B50}\x{2705}]/;
      push @found, "a stock softener (\x{201c}$1\x{201d})"
        if $body =~ /\b((?:if|hope) (?:that|this)(?:\x27s|\x{2019}s| is) (?:okay|ok|alright|fine)|hope (?:this|that) helps)\b/i;
    }
    print join("; ", grep { !$seen{$_}++ } @found);
  ' 2>/dev/null)
  [ -n "$found" ] || return 0
  found=$(printf '%s' "$found" | sed 's/["\\]//g')
  reason="Blocked by the kc-reviewer plugin: a body this posts carries $found (kc-reviewer:comment-on-pr §PC13). Give the reason plainly and stop: no emoji, no softener close, whatever a repo's own example shows. Rewrite it, show the user the new text, then post."
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}' "$reason"
}

# Prints "<owner/repo>|<number>" for one command's tokens when they are a comment or a reply on a numbered
# pull request: `gh pr comment`, or a `gh api` post on its comments or replies. Fails for anything else. An
# owner and repo left to gh are empty.
read_comment_target() {
  local word expecting="" repo="" number="" endpoints=0
  local url_pattern='^https://github\.com/([^/]+/[^/]+)/pull/([0-9]+)$'
  local api_pattern='^/?repos/([^/]+/[^/]+)/(pulls|issues)/([0-9]+)/comments(/[0-9]+/replies)?$'
  while [ "$#" -gt 0 ] && [[ $1 =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do shift; done
  [ "${1:-}" = gh ] || return 1
  case "${2:-} ${3:-}" in
    'pr comment')
      shift 3
      for word in "$@"; do
        if [ -n "$expecting" ]; then
          [ "$expecting" != repo ] || repo=$word
          expecting=""
        elif [[ $word =~ $url_pattern ]]; then
          repo=${BASH_REMATCH[1]} number=${BASH_REMATCH[2]}
        else
          case "$word" in
            -R | --repo) expecting=repo ;;
            --repo=*) repo=${word#--repo=} ;;
            -b | --body | -F | --body-file) expecting=text ;;
            --body=* | --body-file=*) ;;
            '' | *[!0-9]*) return 1 ;;
            *) number=$word ;;
          esac
        fi
      done
      ;;
    'api '*)
      shift 2
      for word in "$@"; do
        [[ $word =~ $api_pattern ]] || continue
        repo=${BASH_REMATCH[1]} number=${BASH_REMATCH[3]}
        endpoints=$((endpoints + 1))
      done
      [ "$endpoints" -eq 1 ] || return 1
      ;;
    *) return 1 ;;
  esac
  case "$repo" in *'{'*) repo="" ;; esac
  [ -n "$number" ] || return 1
  printf '%s|%s' "$repo" "$number"
}

# True when every write in the command is a comment or a reply on a pull request the signed-in GitHub
# user wrote. Anything that can't be read this way is false, so today's rule holds.
# Usage: is_own_pr_comment <command>
is_own_pr_comment() {
  local command=$1 token target repo number me="" author writes=0 moved=false
  local -a segment=()
  # A review, an issue comment, a change to a posted comment, or another host or repository set aside.
  printf '%s' "$command" | grep -Eiq 'pr[[:space:]]+review|issue[[:space:]]+comment|/reviews|(-X|--method)[[:space:]=]*["'"'"']?(PATCH|PUT|DELETE)|GH_REPO|GH_HOST|--hostname' && return 1
  # A command inside another's text runs too: each is lifted out and judged on its own.
  local handbook_root
  handbook_root=$(kit_plugin_root kc-handbook) || return 1
  # shellcheck source=/dev/null
  . "$handbook_root/scripts/lib/shell-write-targets.sh"
  command=$(lift_bracketed_commands "$(drop_heredoc_bodies "$command")")
  while IFS= read -r -d $'\036' token; do
    [ "$token" != $'\037' ] || return 1
    if [ "$token" != $'\035' ]; then
      segment+=("$token")
      continue
    fi
    [ "${#segment[@]}" -gt 0 ] || continue
    case "${segment[0]}" in cd | pushd) moved=true ;; esac
    if is_review_write_segment "${segment[*]}"; then
      target=$(read_comment_target "${segment[@]}") || return 1
      repo=${target%%|*}
      number=${target#*|}
      # After a change of folder, only a named repository says where gh posts.
      [ -n "$repo" ] || [ "$moved" = false ] || return 1
      [ -n "$me" ] || me=$(gh api user --jq .login 2>/dev/null) || return 1
      author=$(gh pr view "$number" ${repo:+-R "$repo"} --json author --jq .author.login 2>/dev/null) || return 1
      [ -n "$me" ] && [ "$author" = "$me" ] || return 1
      writes=$((writes + 1))
    fi
    segment=()
  done <<EOF
$(tokenize "$command")$(printf '\035\036')
EOF
  [ "$writes" -gt 0 ]
}

print_deny() {
  cat <<'EOF'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked by the kc-reviewer plugin: this command writes a PR or issue comment or review to GitHub without the approval token. Do not retry and do not add the token yourself. Show the user the full draft, the head SHA it anchors to and the posting shape, then stop and wait for an explicit, fresh post signal in their latest message. Only after that signal, prefix each write command with KC_REVIEW_POST_APPROVED=1 in the same command (see /kc-reviewer:comment-on-pr)."}}
EOF
}

main() {
  local input command transcript verdict verdict_unshown own=false
  input="$(cat)"
  command="$(extract_field "$input" command)"
  if [ -z "$command" ] || ! contains_review_write "$command"; then
    exit 0
  fi
  ! is_own_pr_comment "$command" || own=true
  case "$own $command" in
    true* | *"$APPROVAL_TOKEN"*) ;;
    *)
      print_deny
      exit 0
      ;;
  esac
  verdict=$(unchecked_comments_verdict "$command")
  if [ -n "$verdict" ]; then
    printf '%s' "$verdict"
    exit 0
  fi
  verdict=$(get_missing_qa_verdict "$command" "$(extract_field "$input" transcript_path)")
  if [ -n "$verdict" ]; then
    printf '%s' "$verdict"
    exit 0
  fi
  verdict=$(get_report_verdict "$command")
  if [ -n "$verdict" ]; then
    printf '%s' "$verdict"
    exit 0
  fi
  verdict=$(get_tone_verdict "$command")
  if [ -n "$verdict" ]; then
    printf '%s' "$verdict"
    exit 0
  fi
  verdict=$(get_moved_head_verdict "$command")
  case "$verdict" in
    '{'*)
      printf '%s' "$verdict"
      exit 0
      ;;
  esac
  transcript="$(extract_field "$input" transcript_path)"
  verdict_unshown=""
  [ "$own" = true ] || verdict_unshown=$(unshown_body_verdict "$command" "$transcript")
  if [ -n "$verdict_unshown" ]; then
    printf '%s' "$verdict_unshown"
  elif [ -n "$verdict" ]; then
    printf '{"systemMessage":"%s"}' "$verdict"
  fi
  exit 0
}
main
