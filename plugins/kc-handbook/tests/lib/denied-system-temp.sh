# shellcheck shell=bash
# A mktemp that, like a sandboxed reviewer's shell, is denied the system temp folder: only a call
# given a template path inside a writable folder works. Sourced by test runners, never executed.
# Usage: PATH="$(kc_make_denied_temp_bin <dir>):$PATH" bash <script> ...
kc_make_denied_temp_bin() {
  local bin_dir=$1/denied-temp-bin
  mkdir -p "$bin_dir"
  cat > "$bin_dir/mktemp" <<'SH'
#!/bin/sh
for arg in "$@"; do case "$arg" in */*) exec /usr/bin/mktemp "$@" ;; esac; done
echo "mktemp: mkdtemp failed: Operation not permitted" >&2
exit 1
SH
  chmod +x "$bin_dir/mktemp"
  echo "$bin_dir"
}
