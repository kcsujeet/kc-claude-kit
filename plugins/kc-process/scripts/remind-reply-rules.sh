#!/usr/bin/env bash
# UserPromptSubmit hook: before Claude writes its reply, reminds it of the reply rules the Stop
# hooks note (check-reply-length.sh, check-reply-sources.sh), and names what the last reply
# missed. The reminder runs here, at the start of the turn, because no hook runs before a reply is
# shown, and a Stop hook that blocks makes Claude write the reply again, so the person sees both.
#
# When the prompt is a question, the reminder adds the trigger for "answer the question asked": the
# first sentence answers that question in its own terms, before any other work. A question is a
# prompt that ends with `?` or opens with a question word (do, does and did only before a subject,
# so "do this" stays an instruction). A reply that opens with background and then does the work
# misses it, and "answer first" alone did not stop that.
#
# When the prompt asks to fix or address something reported (asks_fix), it adds the trigger for
# kc-engineer:reproduce-the-issue: reproduce each problem before proposing a cause, and name the evidence on a
# `Reproduced:` line. The person approves the proposal before any build.
#
# When the prompt asks where work stands or what is left (asks_status), it adds one line: read the
# ticket's and pull request's state with a tool before stating it. No line otherwise, so the
# claim is checked before the reply, not corrected after it.
# When the prompt asks for text a person will read (a comment, reply, message, PR description or review
# text), it adds one line: load kc-handbook:write-for-humans before drafting it. No line otherwise.
#
# While the branch has an approved plan, a typed prompt that is no question gets one line: queue new work and
# carry on. The line says what counts now.
#
# Input: the UserPromptSubmit payload on stdin (its session_id and prompt). Output: the reminder,
# which Claude Code adds to the turn as context; the misses file is removed once named. Always
# exits 0. Hook schema: https://code.claude.com/docs/en/hooks
#
# KC_GUARD_NO_JQ=1 forces the sed fallback for the prompt (used by the tests).
set -u

# shellcheck source=lib/hook-input.sh
. "$(dirname "$0")/lib/hook-input.sh"
# shellcheck source=lib/reply-misses.sh
. "$(dirname "$0")/lib/reply-misses.sh"

input="$(cat)"

# True when the prompt asks for text a person will read: a writing verb, then within a few words a comment,
# reply, message, DM, description, note or review text ("draft a reply", "write the PR description").
asks_text() {
  local text
  text=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  printf '%s' "$text" | grep -Eq "(^|[^[:alnum:]])(draft|write|compose|reword|rewrite|post|send|prepare|leave)([^[:alnum:]]+[[:alnum:]'-]+){0,3}[^[:alnum:]]+(comments?|repl(y|ies)|messages?|dms?|descriptions?|review text|notes?)([^[:alnum:]]|$)" && return 0
  printf '%s' "$text" | grep -Eq "(^|[^[:alnum:]])(reply|respond) (to|with)([^[:alnum:]]|$)"
}

echo "Reply rules for this turn: answer first, under $REPLY_MAX_WORDS words of prose (not code or tables), no unasked recap or background. Before answering, stating or proposing anything about what can change, read its source this turn and cite it, not memory. Check an account CLI's access before handing over its command. Plain words: short sentences, no unexplained code names or rule ids."

if is_question "$(extract_field "$input" prompt)"; then
  echo "This prompt is a question: your first sentence answers exactly that question in its own terms (a \"when\" gets a time, a \"why\" the cause, a yes/no question a yes or no), and no tool work or other action starts before it unless answering needs a lookup."
fi

if asks_fix "$(extract_field "$input" prompt)"; then
  echo "This prompt asks to fix reported problems: reproduce each one the way the reporter met it (their entry point, runtime and version, environment, real-shaped data) before proposing a cause, and name the evidence on a Reproduced: line per item, or say Not reproduced: <why> (kc-engineer:reproduce-the-issue)."
fi

if asks_status "$(extract_field "$input" prompt)"; then
  echo "This prompt asks where work stands: read the ticket's and PR's current state with a tool before stating it."
fi

if asks_text "$(extract_field "$input" prompt)"; then
  echo "This prompt asks for text a person will read: load kc-handbook:write-for-humans before drafting it."
fi

command -v jq >/dev/null 2>&1 || exit 0

# True when the person typed the prompt: not the app's own line or a relayed message (kc-reviewer's typed-message.jq).
is_typed_prompt() {
  jq -ne -L "$(kit_plugin_root kc-reviewer)/scripts/lib" --arg prompt "$1" 'include "typed-message"; $prompt | is_not_typed | not' > /dev/null 2>&1
}

# With work under way (the branch's plan is approved) new work waits in the queue, and a question is answered at once.
prompt=$(extract_field "$input" prompt)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
if [ -n "$cwd" ] && is_typed_prompt "$prompt" && ! is_question "$prompt" && git -C "$cwd" symbolic-ref --short -q HEAD > /dev/null 2>&1; then
  if bash "$(dirname "$0")/process-plan.sh" approved --dir "$cwd" --transcript "$(extract_field "$input" transcript_path)" > /dev/null 2>&1; then
    echo "Work is under way: queue new work, say so in one line and carry on; do it after the review. A stop, an approval or an answer to your question counts now."
  fi
fi

session_id=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
misses_file=$(reply_misses_file "$session_id")
[ -s "$misses_file" ] || exit 0

echo "Your last reply broke them. Don't repeat or rewrite it; just keep this one within them:"
sed 's/^/- /' "$misses_file"
rm -f "$misses_file"
exit 0
