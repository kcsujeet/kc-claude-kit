#!/usr/bin/env bash
# Tests scripts/lib/repl-write-targets.sh: the files a REPL script may write, never the keys and paths quoted inside a
# longer string it writes. A script the reader gives up on has every quoted path listed, so the cases about reading
# end in a write whose content quotes one more path: they fail when the reader gives up.
# shellcheck disable=SC2016 # the unexpanded $NAME in single quotes is the input under test
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../scripts/lib/repl-write-targets.sh
. "$(dirname "$tests_dir")/scripts/lib/repl-write-targets.sh"
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

# expect_targets <case> <paths, joined by a space> <script>
expect_targets() { expect_eq "$1" "$2" "$(get_repl_write_targets "$3" | paste -sd ' ' -)"; }
readonly WRITE_QUOTING_A_PATH="await write('app/a.ts', \"import x from './lib/b.ts'\")"

expect_targets "a REPL write( names its path" "src/a.ts" "await write('src/a.ts', 'x')"
expect_targets "a REPL edit( names its path" "docs/g.md" 'await edit("docs/g.md", "a", "b")'
expect_targets "a REPL read names no write target" "" "await file('src/a.ts').text()"
expect_targets "a quoted version number is not a write target" "notes.md" "await write('notes.md', 'v1.5 and 2.0')"
expect_targets "a quoted number alone is not a write target" "" "await write(path, '1.5')"
expect_targets "a REPL fs writeFile names its path" "/tmp/x.json" "fs.writeFile('/tmp/x.json', data)"
expect_targets "a REPL fs appendFile names its path" "/tmp/x.json" "fs.appendFile('/tmp/x.json', data)"
expect_targets "Bun.write names its path" "app/a.ts" "await Bun.write('app/a.ts', t)"
expect_targets "a write to a stream names no write target" "" "process.stdout.write('app/a.ts')"
expect_targets "a function whose name ends in _write names no write target" "" "re_write('app/a.ts')"
expect_targets "a file named twice is listed once" "app/a.ts" "await write('app/a.ts', 'x'); await edit('app/a.ts', 'x', 'y')"
expect_targets "a space before the bracket" "app/a.ts" "await write ('app/a.ts', t)"

# Text inside a longer string is content.
expect_targets "a path quoted in the content" "app/a.ts" "$WRITE_QUOTING_A_PATH"
expect_targets "a key quoted in a template" "app/a.ts" $'const body = `load(getFields("orders.lineItems"))`\nawait write("app/a.ts", body)'
expect_targets "an escaped quote does not end a string" "app/a.ts" "await write('app/a.ts', 'it\\'s \"lib/b.ts\"')"
expect_targets "a quote of another kind in a template" "app/a.ts" 'await write("app/a.ts", `it is "lib/b.ts" and $5`)'

# What holds a quote and opens no string.
expect_targets "a line comment" "app/a.ts" $'// don\'t\n'"$WRITE_QUOTING_A_PATH"
expect_targets "a block comment over two lines" "app/a.ts" $'/* it\'s\na * don\'t */ '"$WRITE_QUOTING_A_PATH"
expect_targets "a regular expression after a bracket" "app/a.ts" "t.match(/from '/); $WRITE_QUOTING_A_PATH"
expect_targets "a regular expression after =" "app/a.ts" "const r = /it's/; $WRITE_QUOTING_A_PATH"
expect_targets "a regular expression that starts the script" "app/a.ts" "/it's/.test(t); $WRITE_QUOTING_A_PATH"
for keyword in return typeof 'case' 'in' of 'do' 'else' void delete await yield; do
  expect_targets "a regular expression after $keyword" "app/a.ts" "$keyword /it's/; $WRITE_QUOTING_A_PATH"
done
expect_targets "a regular expression with an escaped /" "app/a.ts" "t.match(/a\\/it's/); $WRITE_QUOTING_A_PATH"
expect_targets "a regular expression with a / in a class" "app/a.ts" "t.match(/[/']/); $WRITE_QUOTING_A_PATH"
expect_targets "a regular expression with a class that closed" "app/a.ts" "t.match(/[a]b/), 'c'; $WRITE_QUOTING_A_PATH"
expect_targets "a / that divides a name" "app/a.ts" "const half = n / 2, s = 'a/b'; $WRITE_QUOTING_A_PATH"
expect_targets "a / that divides an index" "app/a.ts" "const half = sizes[0] / 2, s = 'a/b'; $WRITE_QUOTING_A_PATH"
expect_targets "a / that divides a property named like a keyword" "app/a.ts" "const half = m.in / 2; $WRITE_QUOTING_A_PATH // x"
expect_targets "a / that divides a name with an accent" "app/a.ts" "const half = é / 2; $WRITE_QUOTING_A_PATH // x"
expect_targets "a / that divides a bracket, before a comment" "app/a.ts" "const half = (n) / 2 // 'x' it is"$'\n'"$WRITE_QUOTING_A_PATH"
expect_targets "a / after a bracket with no quote before the next" "app/a.ts" "if (t) /a+/.test('b/c'); $WRITE_QUOTING_A_PATH"
expect_targets "a / that divides a string" "app/a.ts" "const half = '4' / 2, s = 'a/b'; $WRITE_QUOTING_A_PATH"
expect_targets "a / with no partner on its line" "app/a.ts" $'const half = [ / 2\n'"$WRITE_QUOTING_A_PATH // a / b"

# A path given to the write another way.
expect_targets "a path in a variable" "app/a.ts" $'const p = \'app/a.ts\'\nawait write(p, t)'
expect_targets "paths a loop writes" "app/a.ts package.json" "for (const p of ['app/a.ts', 'package.json']) await write(p, t)"
expect_targets "a path picked by a condition" "app/a.ts app/b.ts" "await write(x ? 'app/a.ts' : 'app/b.ts', t)"
expect_targets "a path given to a call" "app/a.ts" "await write(resolve('app/a.ts'), t)"
expect_targets "a path that is a property name" "app/a.ts" "await writeFiles(root, { 'app/a.ts': t })"
expect_targets "a script's own write with the path last" "app/a.ts" "const write = (t, p) => fs.writeFile(p, t); await write(t, 'app/a.ts')"
expect_targets "a write reached by a string key" "app/a.ts" "await fs['writeFile']('app/a.ts', t)"
expect_targets "a write inside another write's content" "a.md app/b.ts" "await write('a.md', await Promise.all(['app/b.ts'].map(p => write(p, t))))"
expect_targets "a write inside a template's \${ }" "app/a.ts" 'log(`done ${await write("app/a.ts", { a: { b } })} "lib/b.ts"`)'
expect_targets "a path inside a template's \${ }" "app/a.ts app/b.ts" 'await write(`${x ? "app/a.ts" : "app/b.ts"}`, t)'

# A path joined to something stays unfilled, even when the script seems to set it.
expect_targets "a folder in a template" '${...}/a.ts' 'if (dry) D = "/tmp"; await write(`${D}/a.ts`, t)'
expect_targets "a folder and a name in a template" '${...}/app/${...}.ts' 'await write(`${D}/app/${k}.ts`, t)'
expect_targets "a name joined with +" '${...}a.ts' "const D = '/tmp/'; await write(D + 'a.ts', t)"
expect_targets "a joined path that may be whole" '${...}/a.ts /a.ts' "await write(D + '/a.ts', t)"
expect_targets "a name added with +=" '${...}a.ts' "p += 'a.ts'; await write(p, t)"
expect_targets "a path that is only compared stays whole" "app/a.ts" "if (p == 'app/a.ts') await write(p, t)"

# A script the reader cannot be sure of has every quoted path listed.
readonly EVERY_QUOTED_PATH="app/a.ts ./lib/b.ts"
expect_targets "a template left open" "$EVERY_QUOTED_PATH" "$WRITE_QUOTING_A_PATH; const s = \`open"
expect_targets "a \${ } left open" "$EVERY_QUOTED_PATH" "$WRITE_QUOTING_A_PATH; const s = \`\${open"
expect_targets "a string left open on its line" "$EVERY_QUOTED_PATH" "$WRITE_QUOTING_A_PATH; const s = 'open"$'\nit\'s'
expect_targets "a comment left open" "$EVERY_QUOTED_PATH" "$WRITE_QUOTING_A_PATH /* open"
# A / after these divides or starts a regular expression: one reading would hide the write between two of them.
expect_targets "a / after ++" "$EVERY_QUOTED_PATH" "const half = i++ / 2; $WRITE_QUOTING_A_PATH // x"
expect_targets "a / after --" "$EVERY_QUOTED_PATH" "const half = i-- / 2; $WRITE_QUOTING_A_PATH // x"
expect_targets "a / after )" "$EVERY_QUOTED_PATH" "if (a) /'/.test(s); $WRITE_QUOTING_A_PATH; if (b) /'/.test(s)"
expect_targets "a / after }" "$EVERY_QUOTED_PATH" "{ a } /'/.test(s); $WRITE_QUOTING_A_PATH; { b } /'/.test(s)"
expect_targets "an escaped / after )" "$EVERY_QUOTED_PATH" "if (a) /\\//.test(s); $WRITE_QUOTING_A_PATH"

# The shape guard stops after 10 seconds, and then the write goes unjudged.
expect_read_in_time() {
  SECONDS=0
  expect_targets "$1" "app/a.ts" "$2"
  expect_eq "$1 is read in under 6 seconds" true "$([ "$SECONDS" -lt 6 ] && echo true || echo "$SECONDS seconds")"
}
repeat_text() { awk -v count="$2" -v text="$1" 'BEGIN { for (at = 0; at < count; at++) printf "%s", text }'; }
expect_read_in_time "300 KB of short lines" "$(repeat_text 'const a = "x y"; // it is\n' 12000)"$'\n'"$WRITE_QUOTING_A_PATH"
expect_read_in_time "a string of 1 MB" "await write('app/a.ts', \`$(repeat_text 'some text ' 100000)\`)"
expect_read_in_time "a string of 1 MB with no space" "await write('app/a.ts', '$(repeat_text 'c29tZXRl' 125000)')"

finish
