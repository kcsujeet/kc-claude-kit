# What a person typed, in a Claude Code transcript entry: the text blocks of a user message that
# aren't a hook note, a command echo or a skill's preamble. Read with `include "typed-message";`
# and `jq -L <this folder>` (https://jqlang.org/manual/#modules), by feedback-ledger.sh and
# check-reply-sources.sh, so both agree on where the person's messages are.

# How a notice or another session's message opens: not typed, yet it starts a turn.
def turn_note_start:
  "<task-notification>|<cross-session-message|Another Claude session sent a message|\\[Cross-session delivery notice\\]|\\[SYSTEM NOTIFICATION";

def is_not_typed:
  test("^(\(turn_note_start)|<system-reminder>|<local-command|<command-name>|<command-message>|<agent-message|Caveat: |Base directory for this skill: |Tool loaded\\.$)");

# The entry's text blocks, as strings.
def message_texts:
  if (.message.content | type) == "string" then [.message.content]
  else [.message.content[]? | select(.type == "text") | .text] end;

# The texts the person typed: a user entry's text blocks that aren't machine notes.
def typed_texts:
  message_texts[] | select(is_not_typed | not);

# True for an entry that is a message the person typed: not a tool result (whose entry can carry
# text beside it), a summary, a machine note or a subagent's prompt (isSidechain: another agent wrote it).
def is_typed_message:
  .type == "user" and (.isMeta | not) and (.isCompactSummary | not) and (.isSidechain | not)
  and ([.message.content[]? | select(.type == "tool_result")] | length) == 0
  and ([typed_texts] | length) > 0;

# When the entry was written, in seconds; 0 when it has no readable time.
def get_entry_time:
  (.timestamp // "") | sub("\\.[0-9]+Z$"; "Z") | try fromdateiso8601 catch 0;

# The entries of the current turn: those after the person's last typed message, or all of them
# when there is none. Called on the whole transcript, read as one array (`jq -s`).
def turn_entries:
  .[((map(is_typed_message) | rindex(true) // -1) + 1):];

# True for an entry that starts a turn: a typed message, a background task's notice or another session's message.
def is_prompt:
  is_typed_message or (.type == "user" and (.isCompactSummary | not) and (.isSidechain | not)
    and ([message_texts[] | select(test("^(\(turn_note_start))"))] | length) > 0);

# The entries since the last prompt of any kind, or all of them. Called on the whole transcript, as turn_entries.
def prompt_entries:
  .[((map(is_prompt) | rindex(true) // -1) + 1):];

# The path, command, code or pattern a tool call was given, newlines as " ; ".
def get_tool_call_target:
  (.input.file_path // .input.path // .input.command // .input.code // .input.pattern // "") | tostring | gsub("\n"; " ; ");

# A tool call of an assistant entry as one line: the tool's name, a tab, then its target. Empty for any
# other entry. Read by check-reply-sources.sh.
def get_tool_call_lines:
  select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | .name + "\t" + get_tool_call_target;
