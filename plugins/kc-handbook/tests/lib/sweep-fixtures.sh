# shellcheck shell=bash
# Writes the sweep fixtures, kept as one script per topic in tests/sweeps/<topic>.sh, into folders:
#   kc_write_sweep_fixtures <tests dir> <dest>  ->  <dest>/<topic>/<fixture>/{input.diff,expected.txt,repo/,untracked.txt}
# A topic script calls `fixture <name>` to start a fixture, then `write_file [-n|-e] <path>` per file,
# reading the file from a heredoc (-n: the file has no newline at its end; -e: the file is empty).
# `copy_fixture <name>` starts the current fixture from every file of an earlier one of the same topic,
# so a case that differs by one file writes only that file.

kc_write_sweep_fixtures() {
  local tests_dir=$1 dest=$2 topic_file
  for topic_file in "$tests_dir"/sweeps/*.sh; do
    [ -f "$topic_file" ] || continue
    kc_fixture_topic_dir="$dest/$(basename "$topic_file" .sh)"
    # shellcheck source=/dev/null
    . "$topic_file"
  done
}

fixture() {
  kc_fixture_dir="$kc_fixture_topic_dir/$1"
  mkdir -p "$kc_fixture_dir"
}

write_file() {
  local mode=keep target
  case $1 in
    -n) mode=no-newline; shift ;;
    -e) mode=empty; shift ;;
  esac
  target="$kc_fixture_dir/$1"
  mkdir -p "$(dirname "$target")"
  case $mode in
    empty) : > "$target" ;;
    no-newline) printf '%s' "$(cat)" > "$target" ;;
    *) cat > "$target" ;;
  esac
}

copy_fixture() {
  cp -R "$kc_fixture_topic_dir/$1/." "$kc_fixture_dir/"
}
