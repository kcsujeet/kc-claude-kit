#!/usr/bin/env bash
# Tests scripts/lib/qa-surface.sh and the receipt check's use of it: each changed file gets one QA
# surface, and the QA receipt takes only that surface's evidence (verification-topic §V11).
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
scripts_dir="$(dirname "$tests_dir")/scripts"

# The surface the shared classifier gives a path, run in its own shell so a missing lib fails the
# expectation instead of the whole file.
kc_get_qa_surface() {
  bash -c '. "$1/lib/qa-surface.sh" && kc_get_qa_surface "$2" "$3"' _ "$scripts_dir" "$1" "$2" 2>/dev/null || echo missing
}

repo=$work_dir/repo
mkdir -p "$repo/.claude"

expect_eq "a page component is browser" browser "$(kc_get_qa_surface src/ui/Cart.tsx "$repo")"
expect_eq "a controller is api" api "$(kc_get_qa_surface app/controllers/orders_controller.rb "$repo")"
expect_eq "an api route under pages is api, not browser" api "$(kc_get_qa_surface pages/api/orders.ts "$repo")"
expect_eq "a shell script is terminal" terminal "$(kc_get_qa_surface scripts/sync.sh "$repo")"
expect_eq "a scheduled job is terminal" terminal "$(kc_get_qa_surface app/jobs/nightly_report.rb "$repo")"
expect_eq "a library module is unit" unit "$(kc_get_qa_surface lib/pricing.rb "$repo")"
expect_eq "a mailer is email" email "$(kc_get_qa_surface app/mailers/order_mailer.rb "$repo")"
expect_eq "a mail template is email, not browser" email "$(kc_get_qa_surface app/views/order_mailer/shipped.html.erb "$repo")"
expect_eq "a migration is migration" migration "$(kc_get_qa_surface db/migrate/20260101_add_notes.rb "$repo")"
expect_eq "an iOS file is mobile" mobile "$(kc_get_qa_surface ios/Checkout/CartView.swift "$repo")"

printf '# overrides\nlib/exporter/* terminal\n' > "$repo/.claude/qa-surfaces.txt"
expect_eq "the repo override wins" terminal "$(kc_get_qa_surface lib/exporter/csv.rb "$repo")"
expect_eq "a path the override does not match keeps the default" unit "$(kc_get_qa_surface lib/pricing.rb "$repo")"

# A surface the repo declares: the person's answer, saved once.
# The :3:, :4:, :5: and :7: below are this file's line numbers: lib/old/* fax is line 3, surface scanner photo is line 5.
printf 'surface printer capture\nlib/labels/* printer\nlib/old/* fax\nsurface broken\nsurface scanner photo\nqa printer bin/print-label <file>\nqa printer\nwalk printer bin/print-label <file>\nwalk printer\n' > "$repo/.claude/qa-surfaces.txt"
expect_eq "a path sent to a declared surface takes it" printer "$(kc_get_qa_surface lib/labels/zpl.rb "$repo")"
expect_eq "a path sent to an unknown surface keeps the default" unit "$(kc_get_qa_surface lib/old/fax.rb "$repo")"
config_problems=$(bash -c '. "$1/lib/qa-surface.sh" && kc_get_qa_config_problems "$2"' _ "$scripts_dir" "$repo")
expect_contains "an unknown surface is reported, not skipped" "qa-surfaces.txt:3: fax is no known surface" "$config_problems"
expect_contains "a declaration with no evidence kind is reported" "qa-surfaces.txt:4: write surface <name>" "$config_problems"
expect_contains "a declaration with an unknown evidence kind is reported" "qa-surfaces.txt:5: photo is no evidence kind" "$config_problems"
expect_contains "a test line with no command is reported" "qa-surfaces.txt:7: write qa <surface> <command>" "$config_problems"
expect_eq "a qa line with a command is no problem" "" "$(printf '%s\n' "$config_problems" | grep ':6:' || true)"
expect_eq "the older walk keyword with a command is no problem" "" "$(printf '%s\n' "$config_problems" | grep ':8:' || true)"
expect_contains "the older walk keyword with no command is reported" "qa-surfaces.txt:9: write qa <surface> <command>" "$config_problems"

# An answer counts once committed: an untracked or edited file would re-route QA unseen.
git_repo=$work_dir/git-repo
mkdir -p "$git_repo/.claude"
git -C "$git_repo" init -q
printf 'surface printer capture\n' > "$git_repo/.claude/qa-surfaces.txt"
get_config_problems() { bash -c '. "$1/lib/qa-surface.sh" && kc_get_qa_config_problems "$2"' _ "$scripts_dir" "$git_repo"; }
expect_contains "an untracked qa-surfaces.txt is reported" "not committed" "$(get_config_problems)"
git -C "$git_repo" add .claude/qa-surfaces.txt
git -C "$git_repo" -c user.name=t -c user.email=t@example.test commit -q -m answers
expect_eq "a committed qa-surfaces.txt is not reported" "" "$(get_config_problems)"
printf 'lib/* printer\n' >> "$git_repo/.claude/qa-surfaces.txt"
expect_contains "an uncommitted edit to it is reported" "not committed" "$(get_config_problems)"
# select-topics.sh hands the declarations, the problems and a change to the file to the receipt check.
printf -- '--- a/lib/labels/zpl.rb\n+++ b/lib/labels/zpl.rb\n@@ -0,0 +1 @@\n+x = 1\n' > "$work_dir/labels.diff"
printf 'lib/labels/zpl.rb\n.claude/qa-surfaces.txt\n' > "$work_dir/labels-files.txt"
select_lines=$(bash "$scripts_dir/select-topics.sh" "$work_dir/labels.diff" "$work_dir/labels-files.txt" "$repo" 2>/dev/null || true)
expect_contains "select-topics names the item's declared surface" "qa-item: lib/labels/zpl.rb surface: printer" "$select_lines"
expect_contains "select-topics passes the declaration on" "qa-surface: printer capture" "$select_lines"
expect_contains "select-topics passes the QA command on" "qa-command: printer bin/print-label <file>" "$select_lines"
expect_eq "select-topics reads the older walk keyword too: two commands for the printer" 2 "$(printf '%s\n' "$select_lines" | grep -c '^qa-command: printer bin/print-label')"
expect_contains "select-topics passes a broken line on" "qa-config: .claude/qa-surfaces.txt:3: fax is no known surface" "$select_lines"
expect_contains "select-topics flags a change to how changes are tested" "qa-config-changed: .claude/qa-surfaces.txt" "$select_lines"
rm "$repo/.claude/qa-surfaces.txt"

# The receipt check: a terminal item takes a run transcript and refuses a screenshot.
select_output=$work_dir/select.txt
receipt=$work_dir/walk-receipt.tsv
printf 'TOPICS=naming\nQA=required\nqa: x\nqa-item: scripts/sync.sh surface: terminal\n' > "$select_output"
printf 'synced 3 orders\n' > "$work_dir/run.txt"
printf 'png' > "$work_dir/shot.png"
run_check() {
  local output status=0
  output=$(bash "$scripts_dir/check-walk-receipt.sh" "$select_output" "$receipt") || status=$?
  if [ "$status" -eq 0 ]; then echo clean; else printf '%s\n' "$output"; fi
}
printf 'env\tscripts/sync.sh --dry-run\texit 0: run.txt\nscripts/sync.sh\tdry run listed 3 orders\texit 0: run.txt\tstates: dry run; --help\n' > "$receipt"
expect_eq "§V11: a terminal item with a run transcript passes" clean "$(run_check)"
printf 'env\tscripts/sync.sh --dry-run\texit 0: run.txt\nscripts/sync.sh\tdry run listed 3 orders\tshot.png\tstates: dry run; --help\n' > "$receipt"
expect_contains "§V11: a terminal item with a screenshot fails and names its surface" "scripts/sync.sh is a terminal surface" "$(run_check)"

# A declared surface takes the evidence its declaration lists.
printf 'TOPICS=naming\nQA=required\nqa: x\nqa-item: lib/labels/zpl.rb surface: printer\nqa-surface: printer capture\n' > "$select_output"
printf 'env\tbin/print-test\tshot.png\nlib/labels/zpl.rb\tthe label printed with the barcode\tshot.png\tstates: one line; three lines\n' > "$receipt"
expect_eq "a declared surface's test with its evidence passes" clean "$(run_check)"
printf 'env\tbin/print-test\tshot.png\nlib/labels/zpl.rb\tthe label printed\texit 0: run.txt\tstates: one line; three lines\n' > "$receipt"
expect_contains "a declared surface refuses other evidence" "lib/labels/zpl.rb is a printer surface" "$(run_check)"
# An older select-topics output names the declared surface walk-surface: the same evidence is accepted.
printf 'TOPICS=naming\nWALK=required\nwalk: x\nwalk-item: lib/labels/zpl.rb surface: printer\nwalk-surface: printer capture\n' > "$select_output"
printf 'env\tbin/print-test\tshot.png\nlib/labels/zpl.rb\tthe label printed with the barcode\tshot.png\tstates: one line; three lines\n' > "$receipt"
expect_eq "an older walk-surface line declares the surface the item names" clean "$(run_check)"

# A test that could not be done is never a pass: it sends the walker to the person.
printf 'env\tbin/print-test\tshot.png\nlib/labels/zpl.rb\tno printer attached\tblocked: error.txt\tstates: one line; three lines\n' > "$receipt"
expect_contains "blocked with no error file asks for the attempt first" "try QA first" "$(run_check)"
: > "$work_dir/error.txt"
expect_contains "blocked with an empty error file asks for the attempt first" "try QA first" "$(run_check)"
printf 'env\tbin/print-test\tshot.png\nlib/labels/zpl.rb\tno printer attached\tblocked:\tstates: one line; three lines\n' > "$receipt"
expect_contains "blocked with no file named asks for the attempt first" "try QA first" "$(run_check)"
printf 'env\tbin/print-test\tshot.png\nlib/labels/zpl.rb\tno printer attached\tblocked: error.txt\tstates: one line; three lines\n' > "$receipt"
printf 'lp: no printer found\n' > "$work_dir/error.txt"
expect_contains "blocked with the error it hit sends the walker to the person" "show the person that error" "$(run_check)"
printf 'env\tbin/print-test\tblocked: error.txt\nlib/labels/zpl.rb\tthe label printed\tshot.png\tstates: one line; three lines\n' > "$receipt"
expect_contains "an environment that would not start sends the walker to the person too" "env: its QA on the environment surface could not be done" "$(run_check)"

# Each built-in surface takes only its own evidence kinds.
expect_surface_evidence() {
  local label=$1 surface=$2 evidence=$3 expected=$4
  printf 'TOPICS=naming\nQA=required\nqa: x\nqa-item: app/x.rb surface: %s\n' "$surface" > "$select_output"
  printf 'env\tbin/up\t%s\napp/x.rb\tseen it\t%s\tstates: one; two\n' "$evidence" "$evidence" > "$receipt"
  local check_output
  check_output=$(run_check)
  case "$expected" in clean) expect_eq "$label" clean "$check_output" ;; *) expect_contains "$label" "$expected" "$check_output" ;; esac
}
expect_surface_evidence "an email test with a capture passes" email shot.png clean
expect_surface_evidence "an email test with a transcript fails" email "exit 0: run.txt" "is a email surface"
expect_surface_evidence "a mobile test with a capture passes" mobile shot.png clean
expect_surface_evidence "a browser QA pass with a transcript fails" browser "exit 0: run.txt" "is a browser surface"
expect_surface_evidence "a migration test with a transcript passes" migration "exit 0: run.txt" clean
expect_surface_evidence "a migration test with a capture fails" migration shot.png "is a migration surface"

# A qa-surfaces.txt line the classifier could not use fails the receipt check.
printf 'TOPICS=naming\nQA=required\nqa: x\nqa-item: scripts/sync.sh surface: terminal\nqa-config: .claude/qa-surfaces.txt:3: fax is no known surface\n' > "$select_output"
printf 'env\tscripts/sync.sh --dry-run\texit 0: run.txt\nscripts/sync.sh\tdry run listed 3 orders\texit 0: run.txt\tstates: dry run; --help\n' > "$receipt"
expect_contains "a broken qa-surfaces.txt line fails the test" "qa-config: .claude/qa-surfaces.txt:3: fax is no known surface" "$(run_check)"

finish

