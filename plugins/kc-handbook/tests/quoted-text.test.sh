#!/usr/bin/env bash
# Tests scripts/lib/quoted-text.sh: what of a shell command is marked as text (quoted spans, heredoc bodies, an empty
# quoted word) and what stays as written.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../scripts/lib/quoted-text.sh
. "$(dirname "$tests_dir")/scripts/lib/quoted-text.sh"
failures=0

expect_marked() {
  local actual
  actual=$(mark_quoted_text "$2")
  if [ "$actual" = "$3" ]; then echo "ok   $1"; else printf 'FAIL %s\n     expected: %s\n     got:      %s\n' "$1" "$3" "$actual"; failures=$((failures + 1)); fi
}

expect_marked "a quoted span with a space is text" 'echo "a b" c' 'echo __quoted__ c'
expect_marked "one with a redirect is text" "echo 'a>b'" 'echo __quoted__'
expect_marked "a quoted word stays" 'cat "a.txt"' 'cat "a.txt"'
expect_marked "text between two quoted words stays" 'D="x" && cp a "b"' 'D="x" && cp a "b"'
expect_marked "an escaped quote does not end the span" 'echo "a \" b" c' 'echo __quoted__ c'
expect_marked "a span over two lines is text" $'echo "a\nb" c' 'echo __quoted__ c'
expect_marked "an empty quoted word is named" "sed -i '' x" 'sed -i __empty__ x'
expect_marked "an empty pair inside a word stays" "a''b" "a''b"
expect_marked "an empty pair that starts or ends a word stays" "''a b''" "''a b''"
expect_marked "an empty quoted word that opens the command is named" "'' x" '__empty__ x'
expect_marked "a quote with no partner stays" "echo don't > x" "echo don't > x"
expect_marked "a heredoc body goes, the command after it stays" $'cat <<\'EOF\'\na > b\nEOF\nls' $'cat <<\'EOF\'\nls'

expect_marked "a # inside a word is no comment" $'cat a#b <<EOF\nrm a\nEOF\nls' $'cat a#b <<EOF\nls'
expect_marked "a comment's << opens no heredoc" $'ls # <<EOF\nrm a\nEOF' $'ls # <<EOF\nrm a\nEOF'
expect_marked "a heredoc that never ends keeps its lines" $'cat <<EOF\nrm a\nrm b' $'cat <<EOF\nrm a\nrm b'
expect_marked "a << after a quoted substitution opens one" $'cat "$(ls)" <<EOF\nrm a\nEOF\nls' $'cat "$(ls)" <<EOF\nls'
expect_marked "a << inside double-bracket arithmetic opens none" $'((x = 1<<N))\nrm a\nN' $'((x = 1<<N))\nrm a\nN'
expect_marked "a << inside quotes opens none" $'echo "a << b"\nrm a\nb' $'echo __quoted__\nrm a\nb'
# A quote in a comment or after a backslash opens no span.
expect_marked "an apostrophe in a comment opens no span" $'# don\'t lose it\necho x > app/a.rb\necho \'done\'' $'# don\'t lose it\necho x > app/a.rb\necho \'done\''
expect_marked "an escaped apostrophe opens no span" $'echo it\\\'s > a.rb\necho \'a b\'' $'echo it\\\'s > a.rb\necho __quoted__'
# A heredoc body that runs stays: its own command is a shell, it is piped to one, or it holds a substitution.
expect_marked "a heredoc fed to a shell keeps its body" $'bash <<EOF\ncat a\nEOF' $'bash <<EOF\ncat a\nEOF'
expect_marked "a heredoc piped to a shell keeps its body" $'cat <<EOF | bash\ncat a\nEOF' $'cat <<EOF | bash\ncat a\nEOF'
expect_marked "a heredoc piped to sudo bash keeps its body" $'cat <<EOF | sudo bash\ncat a\nEOF' $'cat <<EOF | sudo bash\ncat a\nEOF'
expect_marked "a heredoc piped to grep loses its body" $'cat <<EOF | grep x\ncat a\nEOF' $'cat <<EOF | grep x'
expect_marked "a heredoc piped to tee loses its body" $'cat <<EOF | tee x\ncat a\nEOF' $'cat <<EOF | tee x'
expect_marked "an unquoted heredoc holding a substitution keeps its body" $'cat <<EOF\n$(cat a)\nEOF' $'cat <<EOF\n$(cat a)'
expect_marked "an unquoted heredoc holding a backtick keeps its body" $'cat <<EOF\n`cat a`\nEOF' $'cat <<EOF\n`cat a`'
expect_marked "a quoted heredoc holding a substitution loses its body" $'cat <<\'EOF\'\n$(cat a)\nEOF' $'cat <<\'EOF\''
expect_marked "a shell earlier in the line is another command" $'bash build.sh && cat > n.md <<\'EOF\'\ncat a\nEOF' $'bash build.sh && cat > n.md <<\'EOF\''
expect_marked "a quoted delimiter with a space closes its body" $'cat <<"END OF"\ncat a\nEND OF\nls' $'cat <<__quoted__\nls'
# A body is dropped only when its own command and every command it is piped to is a plain text reader or writer.
expect_marked "a heredoc to a shell with a redirect keeps its body" $'bash 2>&1 <<EOF\ncat a\nEOF' $'bash 2>&1 <<EOF\ncat a\nEOF'
expect_marked "a heredoc to the dot command keeps its body" $'. /dev/stdin <<EOF\ncat a\nEOF' $'. /dev/stdin <<EOF\ncat a\nEOF'
expect_marked "a heredoc piped to sudo -u root bash keeps its body" $'cat <<EOF | sudo -u root bash\ncat a\nEOF' $'cat <<EOF | sudo -u root bash\ncat a\nEOF'
expect_marked "a heredoc piped to command -p bash keeps its body" $'cat <<EOF | command -p bash\ncat a\nEOF' $'cat <<EOF | command -p bash\ncat a\nEOF'
expect_marked "a heredoc piped to xargs keeps its body" $'cat <<EOF | xargs -I{} sh -c {}\ncat a\nEOF' $'cat <<EOF | xargs -I{} sh -c {}\ncat a\nEOF'
expect_marked "a heredoc piped with |& to a shell keeps its body" $'cat <<EOF |& bash\ncat a\nEOF' $'cat <<EOF |& bash\ncat a\nEOF'
expect_marked "a heredoc piped to a path to a shell keeps its body" $'cat <<EOF | /bin/bash\ncat a\nEOF' $'cat <<EOF | /bin/bash\ncat a\nEOF'
expect_marked "a heredoc to a command not on the list keeps its body" $'git commit -F - <<EOF\ncat a\nEOF' $'git commit -F - <<EOF\ncat a\nEOF'
expect_marked "a heredoc to cat inside a substitution loses its body" $'gh x --body $(cat <<\'EOF\'\ncat a\nEOF\n)' $'gh x --body $(cat <<\'EOF\'\n)'
expect_marked "a heredoc to a path to cat loses its body" $'/bin/cat > n.md <<EOF\ncat a\nEOF' $'/bin/cat > n.md <<EOF'
[ "$failures" -eq 0 ] && echo "all passed"
