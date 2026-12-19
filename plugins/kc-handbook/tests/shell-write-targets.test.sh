#!/usr/bin/env bash
# Tests scripts/lib/shell-write-targets.sh: the files a shell command writes (redirects, tee, sed -i,
# perl -i, cp/mv destinations), not quoted text or read-only commands; the folder a leading `cd` moves
# to; and a path resolved from that folder or the home folder.
# shellcheck disable=SC2016 # the unexpanded $NAME in single quotes is the input under test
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
# A command substitution, a subshell or backticks hold a command of their own: the bracket ends it, never joins a word.
expect_eq "a stream copy closing a substitution writes nothing" "" "$(targets 'r=$(bash t.sh 2>&1); echo "$r"')"
expect_eq "a stream copy closing backticks writes nothing" "" "$(targets 'v=`bash t.sh 2>&1`')"
expect_eq "a stream copy closing a subshell writes nothing" "" "$(targets '(make >&2)')"
expect_eq "a redirect inside a substitution writes its target, without the bracket" "app/x.rb" "$(targets 'x=$(cat a > app/x.rb)')"
expect_eq "tee inside a substitution writes its file" "out.txt" "$(targets 'x=$(tee out.txt < a)')"
expect_eq "tee reading a file writes only its own files" "a.md" "$(targets 'tee a.md <in.txt')"
expect_eq "a numbered input redirect writes nothing" "" "$(targets 'tee 0< in.txt')"
expect_eq "a redirect after a substitution keeps the outer command" "out.txt" "$(targets 'echo $(date) > out.txt')"
expect_eq "a redirect after backticks keeps the outer command" "out.txt" "$(targets 'echo `date` > out.txt')"
expect_eq "a redirect after a quoted substitution keeps the outer command" "q.txt" "$(targets 'echo "$(date)" > q.txt')"
expect_eq "a redirect after a subshell writes its target" "log.txt" "$(targets '(cd a && make) > log.txt')"
expect_eq "cp keeps its destination after a substitution" "dest/" "$(targets 'cp $(cat list) dest/')"
expect_eq "mv keeps its destination after backticks" "dest/" "$(targets 'mv `ls` dest/')"
expect_eq "an escaped bracket in a sed script is no subshell" "notes.md" "$(targets 'sed -i s/\(a\)/b/ notes.md')"
expect_eq "a redirect into a substitution is a value the text does not give" '$__substitution__' "$(targets 'echo hi > $(cat f)')"
expect_eq "a here-string from a substitution keeps the inner write" "a b" "$(targets 'tee a <<< $(tee b)')"
expect_eq "a write inside a process substitution is found" "x.gz" "$(targets 'tee >(gzip > x.gz) < in.txt')"
expect_eq "a dangling input redirect ends with its command" "b.md" "$(targets 'cat < ; tee b.md')"
expect_eq "a bracket with no partner in a quoted name stays" "a)b.md" "$(targets 'tee "a)b.md"')"
expect_eq "a read-write redirect writes its file" "out.txt" "$(targets 'cat <>out.txt')"
expect_eq "a numbered read-write redirect writes its file" "out.txt" "$(targets 'exec 3<> out.txt')"
expect_eq "a redirect before the command name writes its target" "log.txt" "$(targets 'exec 3> log.txt')"
expect_eq "cp skips an input redirect" "b" "$(targets 'cp a b < in.txt')"
expect_eq "mv skips an attached input redirect" "b" "$(targets 'mv a b <in.txt')"
expect_eq "sed -i skips an input redirect" "f.md" "$(targets 'sed -i s/a/b/ f.md < in.txt')"
expect_eq "sed -i skips an attached input redirect" "f.md" "$(targets 'sed -i s/a/b/ f.md <in.txt')"
expect_eq "a bracket inside quotes splits nothing" "out.txt" "$(targets 'echo "a) b" > out.txt')"
expect_eq "tee writes each file, not its options" "a.md b.md" "$(targets 'cat x | tee -a a.md b.md')"
# sed and perl: only the files, never a flag or the script, so a guard does not read those as project files.
expect_eq "sed -i writes its file" "notes.md" "$(targets 'sed -i s/a/b/ notes.md')"
expect_eq "sed without -i writes nothing" "" "$(targets 'sed s/a/b/ notes.md')"
expect_eq "perl -pi writes its file" "notes.md" "$(targets 'perl -pi -e s/a/b/ notes.md')"
expect_eq "sed -i with an empty suffix writes only its file" "/tmp/x.md" "$(targets "sed -i '' 's/a b/c d/' /tmp/x.md")"
expect_eq "sed -i with a double-quoted empty suffix too" "/tmp/x.md" "$(targets 'sed -i "" "s/a/b/" /tmp/x.md')"
expect_eq "sed -i with -e scripts writes every file after them" "a.rb b.rb" "$(targets "sed -i '' -e 's/a/b/' -ne 's/c/d/' a.rb b.rb")"
expect_eq "sed with the in-place flag last still writes its file" "a.rb" "$(targets "sed -E 's/a/b/' a.rb --in-place")"
expect_eq "sed -i with a suffix and a script file" "a.rb err.txt" "$(targets 'sed -i.bak -f fix.sed a.rb 2> err.txt')"
expect_eq "sed -i beside a redirect lists both" "a.rb err.txt" "$(targets 'sed -i.bak s/a/b/ a.rb ; make > err.txt')"
expect_eq "a redirect to a stream is not a file" "" "$(targets 'echo hi >&2')"
expect_eq "cp writes only its destination" "dest/" "$(targets 'cp a.md b.md dest/')"
expect_eq "mv writes its destination, and a redirect after it its own target" "new.md /dev/null" "$(targets 'mv old.md new.md 2> /dev/null')"
expect_eq "quoted text holding > is not a target" "" "$(targets 'echo "a > b"')"
expect_eq "a write between two quoted words is read" "b.txt" "$(targets 'D="x" && cp a.txt "b.txt"')"
expect_eq "an apostrophe with no partner hides nothing after it" "out.txt" "$(targets $'echo don\'t > out.txt')"
expect_eq "an escaped quote does not end the text" "a.rb" "$(targets 'echo "a \" > b" > a.rb')"
expect_eq "a heredoc body is not a command" "/tmp/n.md" "$(targets $'cat > /tmp/n.md <<\'EOF\'\na > b.ts\nEOF')"
expect_eq "a << in quoted text opens no heredoc" "a.rb" "$(targets $'echo "a << b"\necho x > a.rb\nb')"
expect_eq "a << in arithmetic opens none" "a.rb" "$(targets $'echo $((1<<N))\necho x > a.rb\nN')"
expect_eq "a << in a comment opens none" "a.rb" "$(targets $'# see <<EOF\necho x > a.rb\nEOF')"
expect_eq "a heredoc fed to a shell runs" "a.rb" "$(targets $'bash <<EOF\necho x > a.rb\nEOF')"
expect_eq "a heredoc closed by a word with a hyphen" "/tmp/n a.rb" "$(targets $'cat <<A-B > /tmp/n\ntext\nA-B\necho x > a.rb')"
expect_eq "sed -i with a redirect before its files lists each once" "a.rb log.txt" "$(targets "sed -i s/a/b/ > log.txt a.rb")"
expect_eq "sed -i with --expression and its value" "a.rb" "$(targets "sed -i --expression s/a/b/ a.rb")"
expect_eq "sed -i with --expression=" "a.rb" "$(targets "sed -i --expression=s/a/b/ a.rb")"
expect_eq "quoted text over two lines is not a command" "/tmp/n.md" "$(targets $'echo "one\ntwo > c.ts" > /tmp/n.md')"
expect_eq "each segment is read" "one.txt two.txt" "$(targets 'echo 1 > one.txt && echo 2 > two.txt')"
expect_eq "a variable before the command is skipped" "x.md" "$(targets 'LANG=C sed -i s/a/b/ x.md' | awk '{print $NF}')"
expect_eq "a read-only command writes nothing" "" "$(targets 'grep -n foo bar.md')"

# Variables: filled from the command's own text when it leaves no doubt, else left as written, which a guard holds.
expect_eq "a variable the command sets is filled in" "/tmp/x.md" "$(targets 'F=/tmp/x.md; echo x > "$F"')"
expect_eq "set with export and &&, in braces, in a longer path" "/tmp/d/b.txt" "$(targets 'export D="/tmp/d" && cp a.txt "${D}/b.txt"')"
expect_eq "set on its own line" "/tmp/x.md" "$(targets $'F=/tmp/x.md\nsed -i s/a/b/ "$F"')"
expect_eq "a variable holding a project path gives that path" "app/a.rb" "$(targets 'F=app/a.rb; echo x > $F')"
expect_eq "the home folder is filled in" "$HOME/notes.md" "$(targets 'echo x > "$HOME/notes.md"')"
expect_eq "a variable nobody set stays as written" '$F' "$(targets 'echo x > "$F"')"
expect_eq "one set twice stays as written" '$F' "$(targets 'F=app/a.rb; [ -f y ] && F=/tmp/x; echo x > $F')"
expect_eq "a loop variable stays as written" '$F' "$(targets 'F=/tmp/x; for F in app/a.rb; do echo x > $F; done')"
expect_eq "one read from input stays as written" '$F' "$(targets 'F=/tmp/x; read -r F; echo x > $F')"
expect_eq "one set for a single command stays as written" '$F' "$(targets 'F=/tmp/x make > $F')"
expect_eq "one built by a command stays as written" '$F' "$(targets 'F=$(mktemp); echo x > $F')"
expect_eq "an assignment in a heredoc body gives nothing" 'a.txt $F' "$(targets $'cat > a.txt <<EOF\nF=/tmp/x\nEOF\necho x > $F')"
expect_eq "an assignment in quoted text gives nothing" '$F' "$(targets 'echo "; F=/tmp/x ;" ; echo x > $F')"
expect_eq "HOME set in the command is not the environment's" '$HOME/a' "$(targets 'cd x; read HOME; echo x > $HOME/a')"
# A stream copy is no file; a file glued to it is.
expect_eq "a stream copy glued to a redirect lists the redirect's file" "src/a.ts" "$(targets 'echo x >&2>src/a.ts')"
expect_eq "a copy to a closed stream is no file" "" "$(targets 'echo x >&-')"
expect_eq "a copy and close is no file" "" "$(targets 'echo x >&2-')"
expect_eq ">& with a file name is a file" "out.txt" "$(targets 'echo x >&out.txt')"
# Quotes in a comment or after a backslash open no span.
expect_eq "an apostrophe in a comment hides nothing after it" "app/a.rb" "$(targets $'# don\'t lose it\necho x > app/a.rb\necho \'done\'')"
expect_eq "an escaped apostrophe hides nothing after it" "a.rb" "$(targets $'echo it\\\'s > a.rb\necho \'a b\'')"
# A heredoc body that runs is read.
expect_eq "a heredoc piped to a shell is read" "a.rb" "$(targets $'cat <<EOF | bash\necho x > a.rb\nEOF')"
expect_eq "an unquoted heredoc with a substitution is read" "a.rb" "$(targets $'cat <<EOF\n$(echo x > a.rb )\nEOF')"
expect_eq "a heredoc piped to grep is not read" "" "$(targets $'cat <<EOF | grep x\necho x > a.rb\nEOF')"
expect_eq "a body after another command's shell is not read" "/tmp/n.md" "$(targets $'bash build.sh && cat > /tmp/n.md <<\'EOF\'\necho x > a.rb\nEOF')"
expect_eq "a quoted delimiter with a space closes its body" "/tmp/n.md" "$(targets $'cat > /tmp/n.md <<"END OF"\necho x > a.rb\nEND OF')"
# More variables: eval, a condition before the assignment, and values the guard cannot fill.
expect_eq "eval leaves a variable as written" '$F' "$(targets $'F=/tmp/a; eval "F=src/a.ts; :"; echo x > $F')"
expect_eq "an assignment after a condition stays as written" '$OUT' "$(targets '[ -z $OUT ] && OUT=/tmp/x; echo x > $OUT')"
expect_eq "an assignment after cd is filled in" "/tmp/a.md" "$(targets 'cd x && F=/tmp/a.md; echo x > $F')"
expect_eq "a glob value stays as written" '$F' "$(targets 'F=/tmp/*.md; echo x > $F')"
expect_eq "a quoted value with a space stays as written" '$F' "$(targets 'F="/tmp/a b"; echo x > "$F"')"
expect_eq "awk -F beside an assignment is no mention" "/tmp/a.md" "$(targets 'F=/tmp/a.md; awk -F , y; echo x > $F')"
# sed: a suffix word, an attached redirect, a script file, and a script glued to its flag.
expect_eq "sed -i with a separate suffix lists only its file" "/tmp/x.md" "$(targets "sed -i .bak 's/a/b/' /tmp/x.md")"
expect_eq "sed -i with an attached redirect lists its target too" "a.rb /dev/null" "$(targets 'sed -i s/a/b/ a.rb 2>/dev/null')"
expect_eq "sed -i with a redirect glued to its target" "a.rb log.txt" "$(targets 'sed -i s/a/b/ >log.txt a.rb')"
expect_eq "sed -i --file and its value" "a.rb" "$(targets 'sed -i --file fix.sed a.rb')"
expect_eq "sed -i --file=" "a.rb" "$(targets 'sed -i --file=fix.sed a.rb')"
expect_eq "sed -i -es/a/b/" "a.rb" "$(targets 'sed -i -es/a/b/ a.rb')"
expect_eq "a repeated path is listed once" "a.rb" "$(targets 'echo 1 > a.rb; echo 2 >> a.rb')"
# More heredoc forms.
expect_eq "a heredoc piped to a path to a shell is read" "a.rb" "$(targets $'cat <<EOF | /bin/bash\necho x > a.rb\nEOF')"
expect_eq "a backslash-quoted delimiter is quoted" "/tmp/n.md" "$(targets $'cat > /tmp/n.md <<\\EOF\n$(echo x > a.rb )\nEOF')"
expect_eq "a single-quoted delimiter with a space closes its body" "/tmp/n.md" "$(targets $'cat > /tmp/n.md <<\'END OF\'\necho x > a.rb\nEND OF')"
expect_eq "one body is kept and the next dropped" "/tmp/n.md" "$(targets $'cat <<EOF\n$(date)\nEOF\ncat > /tmp/n.md <<EOF\necho x > a.rb\nEOF')"
expect_eq "a # in a word hides no quote" "" "$(targets 'echo a#b "x > y.rb"')"
expect_eq "a heredoc to a shell with a redirect is read" "a.rb" "$(targets $'bash 2>&1 <<EOF\necho x > a.rb\nEOF')"
expect_eq "a heredoc to the dot command is read" "a.rb" "$(targets $'. /dev/stdin <<EOF\necho x > a.rb\nEOF')"
expect_eq "a heredoc piped to sudo -u root bash is read" "a.rb" "$(targets $'cat <<EOF | sudo -u root bash\necho x > a.rb\nEOF')"
expect_eq "a heredoc piped with |& to a shell is read" "a.rb" "$(targets $'cat <<EOF |& bash\necho x > a.rb\nEOF')"
# Variables are filled only after plain assignments, cd and export.
expect_eq "a test earlier in the list leaves a variable as written" '$F' "$(targets '[ -f x ] && F=/tmp/a.md; echo x > $F')"
expect_eq "a command before && leaves it as written" '$F' "$(targets 'grep -q x f && F=/tmp/a.md; echo x > $F')"
expect_eq "a failing command before && leaves PWD as written" '$PWD/a.ts' "$(targets 'false && PWD=/tmp/x; echo x > $PWD/a.ts')"
expect_eq "source after the assignment leaves it as written" '$F' "$(targets 'F=/tmp/a; source /tmp/s; echo x > $F')"
expect_eq "the dot command after the assignment too" '$F' "$(targets 'F=/tmp/a; . /tmp/s; echo x > $F')"
expect_eq "a finished earlier test leaves it as written" '$F' "$(targets '[ -f x ] && echo ok; F=/tmp/a.md; echo x > $F')"
expect_eq "an if block before the assignment leaves it as written" '$F' "$(targets $'if true; then\nF=/tmp/a.md\nfi\necho x > $F')"
expect_eq "an unfinished || before the assignment too" '$F' "$(targets $'false ||\nF=/tmp/a.md; echo x > $F')"
expect_eq "a word holding eval is not eval" "/tmp/a.md" "$(targets 'F=/tmp/a.md; ./medieval x; echo x > $F')"
expect_eq "a stream copy of any number names no file" "" "$(targets 'echo x >&10 >&10-')"
expect_eq "a glued numbered redirect lists its file" "app/a.ts" "$(targets 'echo x 2>app/a.ts')"
expect_eq "a glued &> redirect lists its file" "app/a.ts" "$(targets 'echo x &>app/a.ts')"
expect_eq "2>&1 lists nothing" "" "$(targets 'make 2>&1')"
expect_eq "sed -i beside a glued &> redirect lists both" "a.rb log" "$(targets 'sed -i s/a/b/ a.rb &>log')"
expect_eq "sed -i on a dotfile lists it" ".env" "$(targets 'sed -i s/a/b/ .env')"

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
