#!/usr/bin/env bash
# Tests scripts/session-start.sh: every session gets the hand-off reminder, and only the kit's
# maintainer (gh's signed-in user owns the repo the copy came from) gets the lessons line. Uses
# the stub gh in lib/ with fixtures/session-start/ and a throwaway Claude config.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
script="$(dirname "$tests_dir")/scripts/session-start.sh"
fixtures="$tests_dir/fixtures/session-start"
require_jq
use_gh_fixtures "$fixtures"

config="$work_dir/config"
mkdir -p "$config/plugins"
cached="$work_dir/cache/shop-kit/kc-process/3.1.0"
mkdir -p "$cached"

# Runs the hook for a plugin copy, with gh answering as the given fixture user.
lines_for() {
  local root=$1 routes=$2
  KC_GH_ROUTES="$fixtures/$routes" CLAUDE_CONFIG_DIR="$config" CLAUDE_PLUGIN_ROOT="$root" \
    bash "$script" | wc -l | tr -d ' '
}

printf '{"shop-kit":{"source":{"source":"git","url":"https://github.com/shop-owner/kit.git"}}}' \
  > "$config/plugins/known_marketplaces.json"
expect_eq "cached copy, maintainer: reminder, checks-first line and lessons line" 3 "$(lines_for "$cached" routes-owner.tsv)"
expect_contains "the lessons line points to step 6 and the look-back skill" \
  "step 6, skill kc-process:kc-look-back" \
  "$(KC_GH_ROUTES="$fixtures/routes-owner.tsv" CLAUDE_CONFIG_DIR="$config" CLAUDE_PLUGIN_ROOT="$cached" bash "$script")"
expect_eq "cached copy, another user: reminder and checks-first line" 2 "$(lines_for "$cached" routes-other.tsv)"
expect_contains "every session is told lessons are checks first" "Lessons are checks first: a lint rule, test, script or hook; prose only when no check can hold it (feedback-ledger.sh check enforces it)" \
  "$(KC_GH_ROUTES="$fixtures/routes-other.tsv" CLAUDE_CONFIG_DIR="$config" CLAUDE_PLUGIN_ROOT="$cached" bash "$script")"
expect_contains "the reminder names self-correct and the hand-off gate" "/kc-process:kc-self-correct; /kc-process:kc-ready-for-human-review gates the first push" \
  "$(KC_GH_ROUTES="$fixtures/routes-other.tsv" CLAUDE_CONFIG_DIR="$config" CLAUDE_PLUGIN_ROOT="$cached" bash "$script")"

printf '{"shop-kit":{"source":{"source":"github","repo":"shop-owner/kit"}}}' \
  > "$config/plugins/known_marketplaces.json"
expect_eq "github-source marketplace, maintainer: lessons line" 3 "$(lines_for "$cached" routes-owner.tsv)"

clone="$work_dir/clone/plugins/kc-process"
mkdir -p "$clone"
git init -q "$work_dir/clone"
git -C "$work_dir/clone" remote add origin git@github.com:shop-owner/kit.git
expect_eq "copy loaded from a clone, maintainer: lessons line" 3 "$(lines_for "$clone" routes-owner.tsv)"
expect_eq "copy loaded from a clone, another user: reminder and checks-first line" 2 "$(lines_for "$clone" routes-other.tsv)"

printf 'unrelated\tnone.txt\n' > "$work_dir/routes-none.tsv"
expect_eq "gh signed out: reminder and checks-first line" 2 \
  "$(KC_GH_ROUTES="$work_dir/routes-none.tsv" CLAUDE_CONFIG_DIR="$config" CLAUDE_PLUGIN_ROOT="$cached" bash "$script" 2>/dev/null | wc -l | tr -d ' ')"

finish
