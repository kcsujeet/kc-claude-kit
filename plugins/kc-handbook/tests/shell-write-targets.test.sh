#!/usr/bin/env bash
# Tests scripts/lib/shell-write-targets.sh: the files a shell command writes (redirects, tee, sed -i,
# perl -i, cp/mv destinations), not quoted text or read-only commands; the folder a leading `cd` moves
# to; and a path resolved from that folder or the home folder.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../scripts/lib/shell-write-targets.sh
. "$(dirname "$tests_dir")/scripts/lib/shell-write-targets.sh"
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ "$#" -eq 0 ] || printf '%s\n' "$@" | sed 's/^/     /'; failures=$((failures + 1)); }
expect_eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected: $2" "got:      $3"; fi; }
targets() { get_shell_write_targets "$1" | paste -sd ' ' -; }

expect_eq "a redirect writes its target" "out.txt" "$(targets 'echo hi > out.txt')"
expect_eq "an append with no space writes its target" "log.txt" "$(targets 'echo hi >>log.txt')"
expect_eq "a numbered redirect writes its target" "err.txt" "$(targets 'make 2> err.txt')"
expect_eq "tee writes each file, not its options" "a.md b.md" "$(targets 'cat x | tee -a a.md b.md')"
# sed and perl list every word from the in-place flag on: a guard holds more than the file, never less.
expect_eq "sed -i writes its file" "-i s/a/b/ notes.md" "$(targets 'sed -i s/a/b/ notes.md')"
expect_eq "sed without -i writes nothing" "" "$(targets 'sed s/a/b/ notes.md')"
expect_eq "perl -pi writes its file" "-pi -e s/a/b/ notes.md" "$(targets 'perl -pi -e s/a/b/ notes.md')"
expect_eq "cp writes only its destination" "dest/" "$(targets 'cp a.md b.md dest/')"
expect_eq "mv writes its destination, and a redirect after it its own target" "new.md /dev/null" "$(targets 'mv old.md new.md 2> /dev/null')"
expect_eq "quoted text holding > is not a target" "" "$(targets 'echo "a > b"')"
expect_eq "each segment is read" "one.txt two.txt" "$(targets 'echo 1 > one.txt && echo 2 > two.txt')"
expect_eq "a variable before the command is skipped" "x.md" "$(targets 'LANG=C sed -i s/a/b/ x.md' | awk '{print $NF}')"
expect_eq "a read-only command writes nothing" "" "$(targets 'grep -n foo bar.md')"

expect_eq "a leading cd sets the folder" "/repo/sub" "$(get_shell_command_dir 'cd /repo/sub && echo x > y' /work)"
expect_eq "a quoted cd target loses its quotes" "/repo" "$(get_shell_command_dir "cd '/repo' && ls" /work)"
expect_eq "cd ~ is the home folder" "$HOME/kit" "$(get_shell_command_dir 'cd ~/kit && ls' /work)"
expect_eq "no cd keeps the session folder" "/work" "$(get_shell_command_dir 'echo x > y' /work)"

expect_eq "an absolute path stays" "/a/b.md" "$(resolve_shell_path /a/b.md /work)"
expect_eq "a relative path starts from the folder" "/work/b.md" "$(resolve_shell_path b.md /work)"
# shellcheck disable=SC2088 # the literal ~/ is the input under test
expect_eq "~/ starts from the home folder" "$HOME/b.md" "$(resolve_shell_path '~/b.md' /work)"

# get_repl_write_targets: the quoted paths a REPL script writes with write( and edit( (shared by the edit guards).
get_repl_targets() { get_repl_write_targets "$1" | paste -sd ' ' -; }
expect_eq "a REPL write( names its path" "src/a.ts" "$(get_repl_targets "await write('src/a.ts', 'x')")"
expect_eq "a REPL edit( names its path" "docs/g.md" "$(get_repl_targets 'await edit("docs/g.md", "a", "b")')"
expect_eq "a REPL read names no write target" "" "$(get_repl_targets "await file('src/a.ts').text()")"
expect_eq "a quoted version number is not a write target" "notes.md" "$(get_repl_targets "await write('notes.md', 'v1.5 and 2.0')")"
expect_eq "a quoted number alone is not a write target" "" "$(get_repl_targets "await write(path, '1.5')")"
expect_eq "a REPL fs writeFile names its path" "/tmp/x.json" "$(get_repl_targets "fs.writeFile('/tmp/x.json', data)")"

total=$(grep -cE '^expect_eq ' "$0")
echo "$((total - failures)) passed, $failures failed"
[ "$failures" -eq 0 ]
