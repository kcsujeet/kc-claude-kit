# shellcheck shell=bash
# A scratch folder for a review script. Sourced, never executed.
#
# kc_review_work_dir <near-file|->: prints a new folder, made by kc-handbook's kc_make_work_dir,
# which falls back to the folder of <near-file> when a sandboxed shell is denied the system temp
# folder; on an install whose kc-handbook has no such function, by mktemp -d.
_kc_work_dir_lib=$(dirname "${BASH_SOURCE[0]}")
# shellcheck source=kit-path.sh
. "$_kc_work_dir_lib/kit-path.sh"

kc_review_work_dir() {
  local handbook_root
  handbook_root=$(kit_plugin_root kc-handbook || true)
  if [ -f "$handbook_root/scripts/lib/diff-lines.sh" ]; then
    # shellcheck source=/dev/null
    . "$handbook_root/scripts/lib/diff-lines.sh"
  fi
  if declare -F kc_make_work_dir >/dev/null; then
    kc_make_work_dir "$1"
  else
    mktemp -d
  fi
}
